#!/usr/bin/env python3
"""Headless Chromium Flutter 3.50.0 Web smoke test via Playwright.

Supports both local release bundles (`--build-dir`, optionally via `--server-script`)
and live HTTPS URLs (`--url`, e.g., Cloud Run with `--require-coop`).

Verifies on mobile (`360x800`) and desktop (`1280x800`) viewports:
- HTTP 200 & Cross-Origin-Opener-Policy header (`same-origin-allow-popups`)
- Zero same-origin HTTP >= 400 responses, zero `pageerror`, zero console errors
- Zero pre-auth `firestore.googleapis.com` network calls (Preview Mode gating)
- Zero PII leaks in served JS/HTML/JSON assets and rendered ARIA DOM
- Flutter 3.50.0 `<flutter-view>` / `<flt-glass-pane>` non-zero bounding box + canvas/`<flt-scene>`
- ARIA semantics activation via `<flt-semantics-placeholder>` `el.click()` in `page.evaluate`
- Spanish domain markers, zero RenderFlex/Exception banners, zero tech-stack callouts
- Interactive secondary tab click with zero runtime errors
- SPA deep-link HTTP 200 `text/html` fallback
"""

from __future__ import annotations

import argparse
import http.server
import os
import posixpath
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from _e2e_common import (  # noqa: E402
    CheckResult,
    SuiteReport,
    render_markdown,
    utc_now_iso,
    write_reports,
)
from check_privacy import scan_text_for_pii  # noqa: E402

EXACT_MIME_TYPES = {
    ".html": "text/html; charset=utf-8",
    ".htm": "text/html; charset=utf-8",
    ".js": "application/javascript; charset=utf-8",
    ".mjs": "application/javascript; charset=utf-8",
    ".json": "application/json; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".wasm": "application/wasm",
    ".svg": "image/svg+xml",
    ".ttf": "font/ttf",
    ".otf": "font/otf",
    ".woff2": "font/woff2",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".ico": "image/x-icon",
    ".webp": "image/webp",
}

TEXT_ASSET_EXTENSIONS = frozenset({".html", ".htm", ".js", ".mjs", ".json"})
MAX_ASSET_SCAN_BYTES = 20 * 1024 * 1024  # 20 MiB

DOMAIN_MARKERS = (
    "estado",
    "historial",
    "plan",
    "ciclo de vida",
    "costos",
    "kia",
    "rio",
    "km",
    "vista previa",
    "google",
)

FORBIDDEN_ERROR_BANNERS = (
    "RenderFlex overflowed",
    "A RenderFlex",
    "Exception caught by",
    "AssertionError",
)

FORBIDDEN_TECH_CALLOUTS = (
    "built with firestore",
    "built with flutter",
    "powered by cloud run",
)

WEB_PII_RULE_IDS = {
    "PII-EMAIL",
    "PII-VIN-KIA",
    "PII-ENGINE-SERIAL",
    "PII-PARTIDA",
    "PII-SECRET-MATERIAL",
    "PII-UPLOAD-REF",
}
WEB_DOM_PII_RULE_IDS = WEB_PII_RULE_IDS | {"PII-PLATE-PERU"}


def _collect_rendered_texts(page: Any) -> tuple[str, str]:
    """Return (semantics_host_text, combined_semantics_and_body_text)."""
    result = page.evaluate(
        """() => {
            const findDeep = (root, sel) => {
                let found = root.querySelector(sel);
                if (found) return found;
                for (const el of root.querySelectorAll('*')) {
                    if (el.shadowRoot) {
                        found = findDeep(el.shadowRoot, sel);
                        if (found) return found;
                    }
                }
                return null;
            };
            const host = findDeep(document, 'flt-semantics-host');
            const semParts = [];
            if (host) {
                if (host.innerText) semParts.push(host.innerText);
                for (const el of host.querySelectorAll('flt-semantics, [role], [aria-label]')) {
                    const lbl = el.getAttribute('aria-label');
                    if (lbl) semParts.push(lbl);
                    const tc = (el.textContent || '').trim();
                    if (tc) semParts.push(tc);
                }
            }
            const semText = semParts.join('\\n');
            const bodyText = (document.body && document.body.innerText) ? document.body.innerText : '';
            return { semText, bodyText };
        }"""
    )
    if not isinstance(result, dict):
        return "", ""
    sem_text = str(result.get("semText", ""))
    body_text = str(result.get("bodyText", ""))
    combined = "\n".join(part for part in (sem_text.strip(), body_text.strip()) if part)
    return sem_text, combined


def _scan_rendered_dom(
    full_text: str,
    *,
    phase: str,
    errors: list[str],
    pii_leaks: list[str],
    seen_banners: set[str],
    seen_callouts: set[str],
    seen_dom_pii: set[str],
) -> None:
    low_full = full_text.lower()
    for banner in FORBIDDEN_ERROR_BANNERS:
        key = banner.lower()
        if key in low_full and key not in seen_banners:
            seen_banners.add(key)
            errors.append(
                f"Flutter runtime/layout error banner detected ({phase}): '{banner}'"
            )
    for callout in FORBIDDEN_TECH_CALLOUTS:
        if callout in low_full and callout not in seen_callouts:
            seen_callouts.add(callout)
            errors.append(f"Forbidden tech-stack callout detected ({phase}): '{callout}'")
    dom_pii = scan_text_for_pii(
        full_text,
        "rendered_dom/semantics",
        source_type="rendered_dom",
        rule_ids=WEB_DOM_PII_RULE_IDS,
    )
    for f in dom_pii[:5]:
        entry = f"{f.rule_id}@DOM({f.redacted_snippet})"
        if entry not in seen_dom_pii:
            seen_dom_pii.add(entry)
            pii_leaks.append(entry)


class _SpaHttpServerHandle:
    """Ephemeral local HTTP server wrapping either Python ThreadingHTTPServer or Node server.js."""

    def __init__(
        self,
        *,
        base_url: str,
        httpd: http.server.ThreadingHTTPServer | None = None,
        thread: threading.Thread | None = None,
        proc: subprocess.Popen[str] | None = None,
    ) -> None:
        self.base_url = base_url
        self._httpd = httpd
        self._thread = thread
        self._proc = proc

    def close(self) -> None:
        if self._httpd is not None:
            try:
                self._httpd.shutdown()
            except Exception:  # noqa: BLE001
                pass
            try:
                self._httpd.server_close()
            except Exception:  # noqa: BLE001
                pass
            if self._thread is not None:
                self._thread.join(timeout=3.0)
        if self._proc is not None:
            try:
                if self._proc.poll() is None:
                    self._proc.terminate()
                    try:
                        self._proc.wait(timeout=3.0)
                    except subprocess.TimeoutExpired:
                        self._proc.kill()
                        self._proc.wait(timeout=3.0)
            except Exception:  # noqa: BLE001
                pass


def _pick_localhost_url(port: int) -> str:
    """Prefer http://localhost:<port>/ when localhost resolves cleanly to 127.0.0.1."""
    try:
        req = urllib.request.Request(f"http://localhost:{port}/", method="HEAD")
        with urllib.request.urlopen(req, timeout=2.0) as resp:
            if resp.status < 500:
                return f"http://localhost:{port}/"
    except Exception:  # noqa: BLE001
        pass
    return f"http://127.0.0.1:{port}/"


def _start_python_spa_server(build_dir: Path) -> _SpaHttpServerHandle:
    root_dir = build_dir.resolve()
    index_file = root_dir / "index.html"
    if not index_file.is_file():
        raise FileNotFoundError(f"Build directory missing index.html: {root_dir}")

    class SpaHandler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *args: Any, **kwargs: Any) -> None:
            super().__init__(*args, directory=str(root_dir), **kwargs)

        def log_message(self, format: str, *args: Any) -> None:  # noqa: A002
            return

        def guess_type(self, path: str | os.PathLike[str]) -> str:
            ext = Path(str(path)).suffix.lower()
            if ext in EXACT_MIME_TYPES:
                return EXACT_MIME_TYPES[ext]
            return super().guess_type(path)

        def end_headers(self) -> None:
            self.send_header("Cross-Origin-Opener-Policy", "same-origin-allow-popups")
            self.send_header("Cache-Control", "no-store")
            super().end_headers()

        def _rewrite_spa_path(self) -> None:
            parsed = urllib.parse.urlsplit(self.path)
            clean_path = posixpath.normpath(urllib.parse.unquote(parsed.path))
            rel = clean_path.lstrip("/")
            candidate = (root_dir / rel).resolve()
            try:
                candidate.relative_to(root_dir)
            except ValueError:
                return
            if candidate.is_file():
                return
            if candidate.is_dir() and (candidate / "index.html").is_file():
                return
            # Extensionless route -> SPA fallback to /index.html; missing file with extension stays 404
            last_seg = clean_path.rsplit("/", 1)[-1]
            if "." not in last_seg:
                self.path = "/index.html"

        def do_GET(self) -> None:  # noqa: N802
            self._rewrite_spa_path()
            super().do_GET()

        def do_HEAD(self) -> None:  # noqa: N802
            self._rewrite_spa_path()
            super().do_HEAD()

    httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), SpaHandler)
    port = int(httpd.server_address[1])
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    base_url = _pick_localhost_url(port)
    return _SpaHttpServerHandle(base_url=base_url, httpd=httpd, thread=thread)


def _find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def _start_node_server(build_dir: Path, server_script: Path) -> _SpaHttpServerHandle:
    script_path = server_script.resolve()
    if not script_path.is_file():
        raise FileNotFoundError(f"Server script not found: {script_path}")
    port = _find_free_port()
    env = os.environ.copy()
    env["PORT"] = str(port)
    env["PUBLIC_DIR"] = str(build_dir.resolve())
    proc = subprocess.Popen(
        ["node", str(script_path)],
        cwd=str(script_path.parent),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    deadline = time.monotonic() + 10.0
    last_err = ""
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            stderr_out = proc.stderr.read() if proc.stderr else ""
            raise RuntimeError(
                f"Node server exited early (code {proc.returncode}): {stderr_out.strip()}"
            )
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=1.5) as resp:
                if resp.status == 200:
                    base_url = _pick_localhost_url(port)
                    return _SpaHttpServerHandle(base_url=base_url, proc=proc)
        except Exception as exc:  # noqa: BLE001
            last_err = str(exc)
            time.sleep(0.2)

    handle = _SpaHttpServerHandle(base_url=f"http://127.0.0.1:{port}/", proc=proc)
    handle.close()
    raise RuntimeError(f"Node server did not respond HTTP 200 within 10s: {last_err}")


def _parse_viewports(raw: str) -> list[tuple[int, int]]:
    out: list[tuple[int, int]] = []
    for part in raw.split(","):
        item = part.strip().lower()
        if not item:
            continue
        if "x" not in item:
            raise ValueError(f"Invalid viewport '{part}' (expected WxH, e.g. 360x800)")
        w_s, h_s = item.split("x", 1)
        w, h = int(w_s), int(h_s)
        if w <= 0 or h <= 0:
            raise ValueError(f"Viewport dimensions must be positive: '{part}'")
        out.append((w, h))
    if not out:
        raise ValueError("At least one viewport is required.")
    return out


def _is_same_origin(url_a: str, url_b: str) -> bool:
    pa = urllib.parse.urlparse(url_a)
    pb = urllib.parse.urlparse(url_b)
    if pa.scheme != pb.scheme:
        return False
    host_a = (pa.hostname or "").lower()
    host_b = (pb.hostname or "").lower()
    local_hosts = {"localhost", "127.0.0.1"}
    if host_a in local_hosts and host_b in local_hosts:
        return pa.port == pb.port
    return pa.netloc.lower() == pb.netloc.lower()


def _check_spa_deep_link(base_url: str, *, require_coop: bool) -> CheckResult:
    t0 = time.monotonic()
    probe_url = base_url.rstrip("/") + "/e2e-spa-fallback-check"
    errors: list[str] = []
    status_code = 0
    ctype = ""
    coop = ""
    try:
        req = urllib.request.Request(probe_url, headers={"User-Agent": "GarageE2ESmoke/1.0"})
        with urllib.request.urlopen(req, timeout=20.0) as resp:
            status_code = resp.status
            ctype = resp.headers.get("Content-Type", "")
            coop = resp.headers.get("Cross-Origin-Opener-Policy", "")
            if status_code != 200:
                errors.append(f"Expected HTTP 200, got {status_code}")
            if "text/html" not in ctype.lower():
                errors.append(f"Expected text/html Content-Type, got {ctype!r}")
            if require_coop and coop.lower() != "same-origin-allow-popups":
                errors.append(
                    f"Expected COOP 'same-origin-allow-popups', got {coop!r}"
                )
    except urllib.error.HTTPError as exc:
        errors.append(f"HTTP error {exc.code} on SPA deep-link {probe_url}")
    except Exception as exc:  # noqa: BLE001
        errors.append(f"Request failed for {probe_url}: {exc}")

    return CheckResult(
        id="WEB-SPA",
        feature_ids=["F-01", "F-39", "F-41"],
        name="SPA deep-link HTTP 200 fallback",
        status="FAIL" if errors else "PASS",
        duration_ms=int((time.monotonic() - t0) * 1000),
        details=(
            "; ".join(errors)
            if errors
            else f"GET {probe_url} -> HTTP {status_code} ({ctype})"
        ),
    )


def _run_viewport_smoke(
    browser: Any,
    target_url: str,
    width: int,
    height: int,
    *,
    require_coop: bool,
    timeout_ms: int,
) -> tuple[CheckResult, dict[str, Any]]:
    t0 = time.monotonic()
    errors: list[str] = []
    page_errors: list[str] = []
    console_errors: list[str] = []
    firestore_reqs: list[str] = []
    failed_same_origin: list[str] = []
    pii_leaks: list[str] = []
    main_doc_status: int | None = None
    main_doc_coop: str = ""
    scanned_assets = 0

    context = None
    page = None
    try:
        context = browser.new_context(
            viewport={"width": width, "height": height},
            locale="es-PE",
            timezone_id="America/Lima",
        )
        page = context.new_page()

        def on_pageerror(exc: Any) -> None:
            page_errors.append(str(exc)[:200])

        def on_console(msg: Any) -> None:
            if getattr(msg, "type", "") == "error":
                console_errors.append(str(getattr(msg, "text", ""))[:200])

        def on_request(req: Any) -> None:
            rurl = str(getattr(req, "url", ""))
            host = (urllib.parse.urlparse(rurl).hostname or "").lower()
            if host == "firestore.googleapis.com" or "firestore.googleapis.com" in rurl.lower():
                firestore_reqs.append(rurl[:160])

        def on_response(resp: Any) -> None:
            nonlocal main_doc_status, main_doc_coop, scanned_assets
            rurl = str(getattr(resp, "url", ""))
            status = int(getattr(resp, "status", 0))
            headers = getattr(resp, "headers", {}) or {}
            req_obj = getattr(resp, "request", None)
            is_doc = (
                req_obj is not None
                and getattr(req_obj, "resource_type", "") == "document"
                and _is_same_origin(rurl, target_url)
            )
            if is_doc and main_doc_status is None:
                main_doc_status = status
                main_doc_coop = str(headers.get("cross-origin-opener-policy", ""))

            if _is_same_origin(rurl, target_url):
                if status >= 400:
                    failed_same_origin.append(f"{status} {urllib.parse.urlparse(rurl).path}")
                parsed_path = urllib.parse.urlparse(rurl).path
                ext = Path(parsed_path).suffix.lower() or ".html"
                ctype = str(headers.get("content-type", "")).lower()
                is_text_asset = (
                    ext in TEXT_ASSET_EXTENSIONS
                    or "javascript" in ctype
                    or "text/html" in ctype
                    or "application/json" in ctype
                )
                if status == 200 and is_text_asset:
                    try:
                        clen = int(headers.get("content-length", "0") or "0")
                    except ValueError:
                        clen = 0
                    if clen <= MAX_ASSET_SCAN_BYTES:
                        try:
                            body = resp.text()
                        except Exception:  # noqa: BLE001
                            body = ""
                        if body and len(body.encode("utf-8", errors="ignore")) <= MAX_ASSET_SCAN_BYTES:
                            scanned_assets += 1
                            base_name = Path(parsed_path).name or "index.html"
                            findings = scan_text_for_pii(
                                body,
                                f"web_bundle/{base_name}",
                                source_type="web_asset",
                                rule_ids=WEB_PII_RULE_IDS,
                            )
                            for f in findings[:5]:
                                pii_leaks.append(
                                    f"{f.rule_id}@{base_name}:{f.line_or_commit}({f.redacted_snippet})"
                                )

        page.on("pageerror", on_pageerror)
        page.on("console", on_console)
        page.on("request", on_request)
        page.on("response", on_response)

        nav_resp = page.goto(target_url, wait_until="load", timeout=timeout_ms)
        if nav_resp is not None and main_doc_status is None:
            main_doc_status = nav_resp.status
            main_doc_coop = str(nav_resp.headers.get("cross-origin-opener-policy", ""))

        if main_doc_status != 200:
            errors.append(f"Main document HTTP status {main_doc_status} != 200")
        if require_coop and main_doc_coop.lower() != "same-origin-allow-popups":
            errors.append(
                f"Missing/invalid COOP header: got {main_doc_coop!r}, expected 'same-origin-allow-popups'"
            )

        # Wait for Flutter 3.50.0 root element (<flutter-view> or <flt-glass-pane>)
        try:
            page.wait_for_selector(
                "flutter-view, flt-glass-pane", state="attached", timeout=timeout_ms
            )
        except Exception as exc:  # noqa: BLE001
            errors.append(f"Flutter root element (<flutter-view>/<flt-glass-pane>) not found: {exc}")

        if not errors:
            # Verify non-zero bounding box (>= 90% viewport) + <canvas> or <flt-scene>
            try:
                page.wait_for_function(
                    """([minW, minH]) => {
                        const findDeep = (root, sel) => {
                            let found = root.querySelector(sel);
                            if (found) return found;
                            for (const el of root.querySelectorAll('*')) {
                                if (el.shadowRoot) {
                                    found = findDeep(el.shadowRoot, sel);
                                    if (found) return found;
                                }
                            }
                            return null;
                        };
                        const rootEl = document.querySelector('flutter-view') || document.querySelector('flt-glass-pane');
                        if (!rootEl) return false;
                        const rect = rootEl.getBoundingClientRect();
                        if (rect.width < minW || rect.height < minH) return false;
                        const surface = findDeep(document, 'canvas, flt-scene');
                        return Boolean(surface);
                    }""",
                    arg=[width * 0.9, height * 0.9],
                    timeout=timeout_ms,
                )
            except Exception as exc:  # noqa: BLE001
                errors.append(
                    f"Flutter surface failed bounding-box/canvas/<flt-scene> check: {exc}"
                )

        # Activate Flutter ARIA semantics via page.evaluate (placeholder sits at -1px,-1px)
        accessible_text = ""
        full_dom_text = ""
        clicked_tab_label: str | None = None
        seen_banners: set[str] = set()
        seen_callouts: set[str] = set()
        seen_dom_pii: set[str] = set()
        if not errors:
            try:
                page.evaluate(
                    """() => {
                        const findDeep = (root, sel) => {
                            let found = root.querySelector(sel);
                            if (found) return found;
                            for (const el of root.querySelectorAll('*')) {
                                if (el.shadowRoot) {
                                    found = findDeep(el.shadowRoot, sel);
                                    if (found) return found;
                                }
                            }
                            return null;
                        };
                        const ph = findDeep(document, 'flt-semantics-placeholder');
                        if (ph) {
                            ph.click();
                            return true;
                        }
                        return false;
                    }"""
                )
                sem_timeout = min(10_000, timeout_ms)
                page.wait_for_function(
                    """() => {
                        const findDeep = (root, sel) => {
                            let found = root.querySelector(sel);
                            if (found) return found;
                            for (const el of root.querySelectorAll('*')) {
                                if (el.shadowRoot) {
                                    found = findDeep(el.shadowRoot, sel);
                                    if (found) return found;
                                }
                            }
                            return null;
                        };
                        const host = findDeep(document, 'flt-semantics-host');
                        if (!host) return false;
                        const nodes = host.querySelectorAll('flt-semantics, [role], [aria-label]');
                        if (nodes.length === 0) return false;
                        let total = (host.innerText || '').trim().length;
                        for (const n of nodes) {
                            total += (n.getAttribute('aria-label') || '').trim().length;
                        }
                        return total >= 20;
                    }""",
                    timeout=sem_timeout,
                )
                accessible_text, full_dom_text = _collect_rendered_texts(page)
            except Exception as exc:  # noqa: BLE001
                errors.append(f"ARIA semantics activation/collection failed: {exc}")

        if not errors:
            stripped_sem = accessible_text.strip()
            if len(stripped_sem) < 20:
                errors.append(
                    f"Accessible semantics text too short ({len(stripped_sem)} chars < 20)"
                )

            low_sem = stripped_sem.lower()
            matched_markers = [m for m in DOMAIN_MARKERS if m in low_sem]
            if len(matched_markers) < 2:
                errors.append(
                    f"Expected >= 2 Spanish domain markers in ARIA tree, matched {matched_markers}"
                )

            _scan_rendered_dom(
                full_dom_text,
                phase="initial",
                errors=errors,
                pii_leaks=pii_leaks,
                seen_banners=seen_banners,
                seen_callouts=seen_callouts,
                seen_dom_pii=seen_dom_pii,
            )

            # Interactive smoke check: prioritized two-pass lookup inside flt-semantics-host
            clicked_tab_label = page.evaluate(
                """() => {
                    const findDeep = (root, sel) => {
                        let found = root.querySelector(sel);
                        if (found) return found;
                        for (const el of root.querySelectorAll('*')) {
                            if (el.shadowRoot) {
                                found = findDeep(el.shadowRoot, sel);
                                if (found) return found;
                            }
                        }
                        return null;
                    };
                    const host = findDeep(document, 'flt-semantics-host');
                    if (!host) return null;
                    const targets = ['historial', 'plan', 'ciclo', 'costos'];
                    const getOwnText = (el) => {
                        let own = '';
                        for (const node of el.childNodes) {
                            if (node.nodeType === Node.TEXT_NODE) {
                                own += ' ' + (node.textContent || '');
                            }
                        }
                        return own.trim();
                    };
                    const getCandidateLabel = (el, isLeaf) => {
                        const aria = (el.getAttribute('aria-label') || '').trim();
                        if (aria) return aria;
                        if (isLeaf) {
                            return (el.innerText || el.textContent || '').trim();
                        }
                        const own = getOwnText(el);
                        if (own) return own;
                        const txt = (el.innerText || el.textContent || '').trim();
                        return txt.length <= 40 ? txt : '';
                    };

                    // Pass 1: Explicit interactive controls ([role="tab"], [role="button"]), skipping nested wrappers
                    const interactive = host.querySelectorAll('[role="tab"], [role="button"]');
                    for (const el of interactive) {
                        if (el.querySelector('[role="tab"], [role="button"]')) {
                            continue;
                        }
                        const isLeaf = !el.querySelector('flt-semantics');
                        const label = getCandidateLabel(el, isLeaf);
                        const low = label.toLowerCase();
                        if (low && targets.some((t) => low.includes(t))) {
                            el.click();
                            return label.slice(0, 60);
                        }
                    }

                    // Pass 2 (fallback): Leaf flt-semantics elements only
                    const semNodes = host.querySelectorAll('flt-semantics');
                    for (const el of semNodes) {
                        if (el.querySelector('flt-semantics')) {
                            continue;
                        }
                        const label = getCandidateLabel(el, true);
                        const low = label.toLowerCase();
                        if (low && targets.some((t) => low.includes(t))) {
                            el.click();
                            return label.slice(0, 60);
                        }
                    }
                    return null;
                }"""
            )
            if not clicked_tab_label:
                errors.append(
                    "Interactive check failed: no secondary navigation tab/button (Historial/Plan/Costos) found in semantics tree"
                )
            else:
                page.wait_for_timeout(500)
                try:
                    _, post_full_dom_text = _collect_rendered_texts(page)
                    _scan_rendered_dom(
                        post_full_dom_text,
                        phase="post-tab-click",
                        errors=errors,
                        pii_leaks=pii_leaks,
                        seen_banners=seen_banners,
                        seen_callouts=seen_callouts,
                        seen_dom_pii=seen_dom_pii,
                    )
                except Exception as exc:  # noqa: BLE001
                    errors.append(f"Post-tab-click DOM verification failed: {exc}")

        if page_errors:
            errors.append(f"{len(page_errors)} uncaught pageerror(s): {page_errors[:3]}")
        if console_errors:
            errors.append(f"{len(console_errors)} console error(s): {console_errors[:3]}")
        if firestore_reqs:
            errors.append(
                f"{len(firestore_reqs)} forbidden pre-auth firestore.googleapis.com request(s)"
            )
        if failed_same_origin:
            errors.append(
                f"{len(failed_same_origin)} failed same-origin asset(s): {failed_same_origin[:5]}"
            )
        if pii_leaks:
            errors.append(f"{len(pii_leaks)} PII leak(s) in served assets/DOM: {pii_leaks[:5]}")

    finally:
        if page is not None:
            try:
                page.close()
            except Exception:  # noqa: BLE001
                pass
        if context is not None:
            try:
                context.close()
            except Exception:  # noqa: BLE001
                pass

    dur = int((time.monotonic() - t0) * 1000)
    vp_tag = f"{width}x{height}"
    details = (
        "; ".join(errors)
        if errors
        else (
            f"HTTP 200, Flutter surface & ARIA OK ({len(accessible_text.strip())} chars), "
            f"tab click '{clicked_tab_label}' OK, 0 errors, 0 pre-auth Firestore calls, "
            f"0 PII across {scanned_assets} assets"
        )
    )
    return (
        CheckResult(
            id=f"WEB-{vp_tag}",
            feature_ids=["F-01", "F-06", "F-10", "F-39", "F-43", "F-47"],
            name=f"Playwright Flutter Web smoke ({vp_tag}, es-PE / America/Lima)",
            status="FAIL" if errors else "PASS",
            duration_ms=dur,
            details=details,
        ),
        {
            "viewport": vp_tag,
            "http_status": main_doc_status,
            "coop": main_doc_coop,
            "scanned_assets": scanned_assets,
            "clicked_tab": clicked_tab_label,
            "page_errors": len(page_errors),
            "console_errors": len(console_errors),
            "pre_auth_firestore_requests": len(firestore_reqs),
        },
    )


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Headless Chromium Flutter 3.50.0 Web smoke test via Playwright."
    )
    target_grp = parser.add_mutually_exclusive_group(required=True)
    target_grp.add_argument(
        "--build-dir",
        default=None,
        help="Path to local Flutter Web build directory (e.g., build/web).",
    )
    target_grp.add_argument(
        "--url",
        default=None,
        help="Live URL to smoke-test (e.g., https://garage-web-....run.app).",
    )
    parser.add_argument(
        "--server-script",
        default=None,
        help="Optional Node server script (e.g., cloudrun/server.js) to run with --build-dir.",
    )
    parser.add_argument(
        "--require-coop",
        action="store_true",
        help="Assert Cross-Origin-Opener-Policy == same-origin-allow-popups (auto-enabled for --url and --server-script).",
    )
    parser.add_argument(
        "--viewports",
        default="360x800,1280x800",
        help="Comma-separated WxH viewports (default: 360x800,1280x800).",
    )
    parser.add_argument(
        "--timeout-ms",
        type=int,
        default=30000,
        help="Timeout in milliseconds for page load & selectors (default: 30000).",
    )
    parser.add_argument("--json-out", default=None, help="Optional path for JSON report.")
    parser.add_argument("--md-out", default=None, help="Optional path for Markdown report.")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if args.server_script and not args.build_dir:
        print("ERROR: --server-script can only be used with --build-dir.", file=sys.stderr)
        return 2

    try:
        viewports = _parse_viewports(args.viewports)
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    try:
        from playwright.sync_api import sync_playwright
    except ImportError as exc:
        print(
            f"ERROR: playwright.sync_api is required (run with default pyenv python3): {exc}",
            file=sys.stderr,
        )
        return 2

    require_coop = bool(args.require_coop or args.url or args.server_script)
    started = utc_now_iso()
    t0 = time.monotonic()
    results: list[CheckResult] = []
    vp_meta: list[dict[str, Any]] = []
    server_handle: _SpaHttpServerHandle | None = None

    try:
        if args.build_dir:
            build_path = Path(args.build_dir).expanduser().resolve()
            if args.server_script:
                server_handle = _start_node_server(
                    build_path, Path(args.server_script).expanduser().resolve()
                )
            else:
                server_handle = _start_python_spa_server(build_path)
            target_url = server_handle.base_url
            target_label = str(build_path)
        else:
            target_url = args.url.strip()
            target_label = target_url

        # 1. SPA deep-link check
        results.append(_check_spa_deep_link(target_url, require_coop=require_coop))

        # 2. Headless Chromium viewport checks
        with sync_playwright() as p:
            browser = p.chromium.launch(
                headless=True,
                args=["--disable-dev-shm-usage"],
            )
            try:
                for w, h in viewports:
                    res, meta = _run_viewport_smoke(
                        browser,
                        target_url,
                        w,
                        h,
                        require_coop=require_coop,
                        timeout_ms=args.timeout_ms,
                    )
                    results.append(res)
                    vp_meta.append(meta)
            finally:
                try:
                    browser.close()
                except Exception:  # noqa: BLE001
                    pass
    except Exception as exc:  # noqa: BLE001
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2
    finally:
        if server_handle is not None:
            server_handle.close()

    report = SuiteReport(
        suite="web_smoke_playwright",
        started_at_utc=started,
        duration_ms=int((time.monotonic() - t0) * 1000),
        repo_root=target_label,
        results=results,
        metadata={
            "target_url": target_url,
            "require_coop": require_coop,
            "viewports": vp_meta,
        },
    )
    print(render_markdown(report))
    write_reports(report, args.json_out, args.md_out)
    return 0 if report.overall_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())
