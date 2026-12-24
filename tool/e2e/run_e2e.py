#!/usr/bin/env python3
"""Master opaque-box E2E CLI runner for Garage (Tiers 1-4).

Executes Dart/Flutter E2E suites, privacy/git-history scans, static artifact
and workflow verification, release Web & Android APK builds/inspections,
Playwright headless Chromium smoke tests, and read-only live cloud checks.
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import re
import shutil
import sys
import tempfile
import time
import zipfile
import zlib
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from _e2e_common import (  # noqa: E402
    CheckResult,
    CmdResult,
    SuiteReport,
    render_markdown,
    resolve_repo_root,
    run_cmd,
    utc_now_iso,
    write_reports,
)

APK_REL_PATH = Path("build/app/outputs/flutter-apk/app-release.apk")
FORBIDDEN_APK_ENTRY_GLOBS = (
    "*.jks",
    "*.keystore",
    "*.p12",
    "*.pfx",
    "*.pem",
    "*.key",
    "*key.properties*",
    "*.env",
    "*.env.*",
    "*service-account*.json",
    "*service_account*.json",
    "*client_secret*.json",
)
_RE_FLUTTER_PROGRESS = re.compile(
    r"^\s*\d{2,}:\d{2}\s+\+(\d+)(?:\s+~(\d+))?(?:\s+-(\d+))?:",
    re.MULTILINE,
)


def _tail(text: str, max_lines: int = 20, max_chars: int = 1200) -> str:
    lines = [ln for ln in text.splitlines() if ln.strip()]
    joined = "\n".join(lines[-max_lines:])
    if len(joined) > max_chars:
        joined = joined[-max_chars:]
    return joined


def _maybe_print_verbose_failure(step_id: str, res: CmdResult, *, verbose: bool) -> None:
    if not verbose or res.returncode == 0:
        return
    print(f"\n--- [{step_id}] FAILED (exit={res.returncode}) ---", file=sys.stderr)
    if res.stdout.strip():
        print("[stdout tail]\n" + _tail(res.stdout), file=sys.stderr)
    if res.stderr.strip():
        print("[stderr tail]\n" + _tail(res.stderr), file=sys.stderr)


def _run_dart_tier(
    step_id: str,
    tier_num: int,
    feature_ids: list[str],
    name: str,
    repo_root: Path,
    *,
    verbose: bool,
) -> CheckResult:
    t0 = time.monotonic()
    files = sorted(repo_root.glob(f"test/e2e/tier{tier_num}_*.dart"))
    if not files:
        return CheckResult(
            id=step_id,
            feature_ids=feature_ids,
            name=name,
            status="FAIL",
            duration_ms=int((time.monotonic() - t0) * 1000),
            details=f"No test files matched test/e2e/tier{tier_num}_*.dart (0 files found)",
        )

    rel_files = [str(f.relative_to(repo_root)) for f in files]
    cmd = ["flutter", "test", "--reporter", "expanded", *rel_files]
    res = run_cmd(cmd, cwd=repo_root, timeout=600)
    _maybe_print_verbose_failure(step_id, res, verbose=verbose)

    # Parse ONLY Flutter expanded-reporter progress lines anchored on res.stdout
    max_passed = 0
    max_skipped = 0
    max_failed = 0
    for m in _RE_FLUTTER_PROGRESS.finditer(res.stdout):
        p_cnt = int(m.group(1))
        s_cnt = int(m.group(2)) if m.group(2) is not None else 0
        f_cnt = int(m.group(3)) if m.group(3) is not None else 0
        if p_cnt > max_passed:
            max_passed = p_cnt
        if s_cnt > max_skipped:
            max_skipped = s_cnt
        if f_cnt > max_failed:
            max_failed = f_cnt

    combined = res.stdout + "\n" + res.stderr
    zero_ran = bool(
        re.search(
            r"(?:^|\n)\s*(?:\d{2,}:\d{2}\s+\+\d+(?:\s+~\d+)?(?:\s+-\d+)?:\s*)?"
            r"(?:No tests ran|0 tests passed|All tests skipped)",
            combined,
            re.IGNORECASE,
        )
    )

    if res.returncode != 0 or max_failed > 0:
        tail_msg = _tail(res.stderr or res.stdout, max_lines=4, max_chars=240)
        return CheckResult(
            id=step_id,
            feature_ids=feature_ids,
            name=name,
            status="FAIL",
            duration_ms=res.duration_ms,
            details=(
                f"flutter test failed (exit={res.returncode}, passed={max_passed}, "
                f"skipped={max_skipped}, failed={max_failed}) on {len(files)} file(s): {tail_msg}"
            ),
            command=" ".join(cmd),
        )
    if max_skipped > 0:
        return CheckResult(
            id=step_id,
            feature_ids=feature_ids,
            name=name,
            status="FAIL",
            duration_ms=res.duration_ms,
            details=(
                f"flutter test reported {max_skipped} skipped test(s) "
                f"(passed={max_passed}; 0 skipped allowed per TEST_INFRA.md §5) across {rel_files}"
            ),
            command=" ".join(cmd),
        )
    if zero_ran or max_passed == 0:
        return CheckResult(
            id=step_id,
            feature_ids=feature_ids,
            name=name,
            status="FAIL",
            duration_ms=res.duration_ms,
            details=f"flutter test exited 0 but executed 0 passing tests across {rel_files}",
            command=" ".join(cmd),
        )

    return CheckResult(
        id=step_id,
        feature_ids=feature_ids,
        name=name,
        status="PASS",
        duration_ms=res.duration_ms,
        details=f"{max_passed} passing test(s), 0 skipped across {len(files)} file(s): {', '.join(rel_files)}",
        command=" ".join(cmd),
    )


def _find_aapt2() -> str | None:
    on_path = shutil.which("aapt2")
    if on_path:
        return on_path
    preferred = Path("/opt/android-sdk/build-tools/35.0.0/aapt2")
    if preferred.is_file():
        return str(preferred)
    bt_root = Path("/opt/android-sdk/build-tools")
    if bt_root.is_dir():
        for candidate in sorted(bt_root.glob("*/aapt2"), reverse=True):
            if candidate.is_file():
                return str(candidate)
    return None


def _inspect_apk(repo_root: Path, *, verbose: bool) -> CheckResult:
    t0 = time.monotonic()
    apk_path = repo_root / APK_REL_PATH
    if not apk_path.is_file():
        return CheckResult(
            id="T4-APK-INSPECT",
            feature_ids=["F-01", "F-10", "F-37", "F-43"],
            name="Android APK binary, manifest & zero-keystore inspection",
            status="FAIL",
            duration_ms=int((time.monotonic() - t0) * 1000),
            details=f"Release APK not found at {APK_REL_PATH} (T4-BUILD-APK must succeed first).",
        )

    errors: list[str] = []
    apk_size = apk_path.stat().st_size
    if apk_size <= 1_000_000:
        errors.append(f"APK size too small ({apk_size} bytes <= 1,000,000)")

    apkanalyzer = shutil.which("apkanalyzer") or (
        "/opt/android-sdk/cmdline-tools/latest/bin/apkanalyzer"
        if Path("/opt/android-sdk/cmdline-tools/latest/bin/apkanalyzer").is_file()
        else None
    )
    aapt2 = _find_aapt2()

    # 1. Application ID
    app_id = ""
    if apkanalyzer:
        r_id = run_cmd([apkanalyzer, "manifest", "application-id", str(apk_path)], cwd=repo_root, timeout=60)
        _maybe_print_verbose_failure("T4-APK-INSPECT:app-id", r_id, verbose=verbose)
        if r_id.returncode == 0:
            app_id = r_id.stdout.strip()
    if not app_id and aapt2:
        r_id = run_cmd([aapt2, "dump", "packagename", str(apk_path)], cwd=repo_root, timeout=60)
        if r_id.returncode == 0:
            app_id = r_id.stdout.strip()
    if app_id != "com.saavedracbr.garage":
        errors.append(f"Application ID expected 'com.saavedracbr.garage', got {app_id!r}")

    # 2. Permissions
    perms_text = ""
    if apkanalyzer:
        r_perm = run_cmd([apkanalyzer, "manifest", "permissions", str(apk_path)], cwd=repo_root, timeout=60)
        if r_perm.returncode == 0:
            perms_text = r_perm.stdout
    if not perms_text and aapt2:
        r_perm = run_cmd([aapt2, "dump", "permissions", str(apk_path)], cwd=repo_root, timeout=60)
        if r_perm.returncode == 0:
            perms_text = r_perm.stdout
    if not perms_text:
        errors.append("Failed to extract APK permissions via apkanalyzer or aapt2")
    else:
        for req_p in (
            "android.permission.POST_NOTIFICATIONS",
            "android.permission.RECEIVE_BOOT_COMPLETED",
        ):
            if req_p not in perms_text:
                errors.append(f"APK missing required permission {req_p}")
        for bad_p in (
            "android.permission.SCHEDULE_EXACT_ALARM",
            "android.permission.USE_EXACT_ALARM",
        ):
            if bad_p in perms_text:
                errors.append(f"APK must NOT declare forbidden permission {bad_p}")

    # 3. SDK levels (min >= 24, target >= 34)
    min_sdk: int | None = None
    target_sdk: int | None = None
    if apkanalyzer:
        r_min = run_cmd([apkanalyzer, "manifest", "min-sdk", str(apk_path)], cwd=repo_root, timeout=60)
        if r_min.returncode == 0 and r_min.stdout.strip().isdigit():
            min_sdk = int(r_min.stdout.strip())
        r_tgt = run_cmd([apkanalyzer, "manifest", "target-sdk", str(apk_path)], cwd=repo_root, timeout=60)
        if r_tgt.returncode == 0 and r_tgt.stdout.strip().isdigit():
            target_sdk = int(r_tgt.stdout.strip())
    if (min_sdk is None or target_sdk is None) and aapt2:
        r_badg = run_cmd([aapt2, "dump", "badging", str(apk_path)], cwd=repo_root, timeout=60)
        if r_badg.returncode == 0:
            m_min = re.search(r"sdkVersion:'(\d+)'", r_badg.stdout)
            m_tgt = re.search(r"targetSdkVersion:'(\d+)'", r_badg.stdout)
            if min_sdk is None and m_min:
                min_sdk = int(m_min.group(1))
            if target_sdk is None and m_tgt:
                target_sdk = int(m_tgt.group(1))

    if min_sdk is None or min_sdk < 24:
        errors.append(f"APK min-sdk must be >= 24, got {min_sdk}")
    if target_sdk is None or target_sdk < 34:
        errors.append(f"APK target-sdk must be >= 34, got {target_sdk}")

    # 4. Printed manifest receivers
    manifest_xml = ""
    if apkanalyzer:
        r_xml = run_cmd([apkanalyzer, "manifest", "print", str(apk_path)], cwd=repo_root, timeout=60)
        if r_xml.returncode == 0:
            manifest_xml = r_xml.stdout
    if not manifest_xml and aapt2:
        r_xml = run_cmd(
            [aapt2, "dump", "xmltree", str(apk_path), "--file", "AndroidManifest.xml"],
            cwd=repo_root,
            timeout=60,
        )
        if r_xml.returncode == 0:
            manifest_xml = r_xml.stdout
    if not manifest_xml:
        errors.append("Failed to inspect APK AndroidManifest.xml via apkanalyzer or aapt2")
    else:
        for recv in ("ScheduledNotificationReceiver", "ScheduledNotificationBootReceiver"):
            if recv not in manifest_xml:
                errors.append(f"APK manifest missing receiver '{recv}'")

    # 5. Archive integrity & zero-keystore check via zipfile
    try:
        with zipfile.ZipFile(apk_path, "r") as zf:
            bad_entry = zf.testzip()
            if bad_entry is not None:
                errors.append(f"Corrupted APK zip entry: {bad_entry}")
            names = zf.namelist()
            if "AndroidManifest.xml" not in names:
                errors.append("APK archive missing AndroidManifest.xml")
            if not any(re.fullmatch(r"classes\d*\.dex", n) for n in names):
                errors.append("APK archive missing classes*.dex")
            if not any(re.fullmatch(r"lib/[^/]+/libflutter\.so", n) for n in names):
                errors.append("APK archive missing lib/*/libflutter.so")
            forbidden_hits = [
                n
                for n in names
                if any(
                    fnmatch.fnmatch(Path(n).name.lower(), pat)
                    or fnmatch.fnmatch(n.lower(), pat)
                    for pat in FORBIDDEN_APK_ENTRY_GLOBS
                )
            ]
            if forbidden_hits:
                errors.append(
                    f"APK contains forbidden keystore/secret entries: {forbidden_hits[:5]}"
                )
    except (zipfile.BadZipFile, zlib.error, EOFError, RuntimeError, OSError) as exc:
        errors.append(f"Invalid or corrupted APK zip archive: {exc}")

    return CheckResult(
        id="T4-APK-INSPECT",
        feature_ids=["F-01", "F-10", "F-37", "F-43"],
        name="Android APK binary, manifest & zero-keystore inspection",
        status="FAIL" if errors else "PASS",
        duration_ms=int((time.monotonic() - t0) * 1000),
        details=(
            "; ".join(errors)
            if errors
            else (
                f"Verified {apk_size / (1024 * 1024):.2f} MiB APK: {app_id}, "
                f"minSdk={min_sdk}, targetSdk={target_sdk}, permissions/receivers OK, "
                "zip intact, 0 keystores"
            )
        ),
    )


def _run_subscript_step(
    step_id: str,
    feature_ids: list[str],
    name: str,
    cmd: list[str],
    repo_root: Path,
    *,
    timeout: int = 300,
    verbose: bool = False,
    json_path: Path | None = None,
) -> tuple[CheckResult, dict[str, Any] | None]:
    res = run_cmd(cmd, cwd=repo_root, timeout=timeout)
    _maybe_print_verbose_failure(step_id, res, verbose=verbose)

    parsed_json: dict[str, Any] | None = None
    if json_path is not None and json_path.is_file():
        try:
            parsed_json = json.loads(json_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            parsed_json = None

    if res.returncode == 0:
        summary = "Passed"
        if isinstance(parsed_json, dict) and isinstance(parsed_json.get("counts"), dict):
            c = parsed_json["counts"]
            summary = (
                f"PASS={c.get('PASS', 0)}, WARN={c.get('WARN', 0)}, "
                f"SKIP={c.get('SKIP', 0)}, FAIL={c.get('FAIL', 0)}"
            )
        return (
            CheckResult(
                id=step_id,
                feature_ids=feature_ids,
                name=name,
                status="PASS",
                duration_ms=res.duration_ms,
                details=summary,
                command=" ".join(cmd),
            ),
            parsed_json,
        )

    fail_detail = f"exit={res.returncode}"
    if isinstance(parsed_json, dict) and isinstance(parsed_json.get("results"), list):
        failed_sub = [
            f"{r.get('id')}: {str(r.get('details', ''))[:140]}"
            for r in parsed_json["results"]
            if isinstance(r, dict) and r.get("status") == "FAIL"
        ]
        if failed_sub:
            fail_detail = f"exit={res.returncode} — " + " | ".join(failed_sub[:4])
    else:
        tail = _tail(res.stderr or res.stdout, max_lines=4, max_chars=240)
        if tail:
            fail_detail = f"exit={res.returncode} — {tail}"

    return (
        CheckResult(
            id=step_id,
            feature_ids=feature_ids,
            name=name,
            status="FAIL",
            duration_ms=res.duration_ms,
            details=fail_detail,
            command=" ".join(cmd),
        ),
        parsed_json,
    )


def run_tiers(args: argparse.Namespace, repo_root: Path) -> SuiteReport:
    started = utc_now_iso()
    t0 = time.monotonic()
    results: list[CheckResult] = []
    tiers_to_run = (
        ["1", "2", "3", "4"] if args.tier == "all" else [str(args.tier)]
    )
    py = sys.executable

    with tempfile.TemporaryDirectory(prefix="garage_e2e_run_") as tmp_str:
        tmp_dir = Path(tmp_str)

        # ==================== TIER 1 ====================
        if "1" in tiers_to_run:
            results.append(
                _run_dart_tier(
                    "T1-DART",
                    1,
                    ["F-06", "F-07", "F-11..F-38", "F-44..F-48"],
                    "Tier 1 Dart/Flutter Category-Partition E2E suite",
                    repo_root,
                    verbose=args.verbose,
                )
            )

        # ==================== TIER 2 ====================
        if "2" in tiers_to_run:
            results.append(
                _run_dart_tier(
                    "T2-DART",
                    2,
                    ["F-06..F-38", "F-44..F-48"],
                    "Tier 2 Dart/Flutter BVA, Corner & Negative E2E suite",
                    repo_root,
                    verbose=args.verbose,
                )
            )

            priv_self_json = tmp_dir / "privacy_selftest.json"
            r_self, _ = _run_subscript_step(
                "T2-PRIV-SELF",
                ["F-10"],
                "Privacy scanner synthetic --self-test",
                [py, str(SCRIPT_DIR / "check_privacy.py"), "--self-test", "--json-out", str(priv_self_json)],
                repo_root,
                timeout=120,
                verbose=args.verbose,
                json_path=priv_self_json,
            )
            results.append(r_self)

            priv_scan_json = tmp_dir / "privacy_scan.json"
            r_scan, _ = _run_subscript_step(
                "T2-PRIV-SCAN",
                ["F-10"],
                "Privacy & zero-keystore scan (working tree + git log --all)",
                [
                    py,
                    str(SCRIPT_DIR / "check_privacy.py"),
                    "--repo-root",
                    str(repo_root),
                    "--json-out",
                    str(priv_scan_json),
                ],
                repo_root,
                timeout=240,
                verbose=args.verbose,
                json_path=priv_scan_json,
            )
            results.append(r_scan)

        # ==================== TIER 3 ====================
        if "3" in tiers_to_run:
            results.append(
                _run_dart_tier(
                    "T3-DART",
                    3,
                    ["F-06", "F-07", "F-09", "F-11..F-38", "F-45..F-48"],
                    "Tier 3 Dart/Flutter Pairwise Combinatorial E2E suite",
                    repo_root,
                    verbose=args.verbose,
                )
            )

            an_res = run_cmd(["flutter", "analyze"], cwd=repo_root, timeout=300)
            _maybe_print_verbose_failure("T3-ANALYZE", an_res, verbose=args.verbose)
            results.append(
                CheckResult(
                    id="T3-ANALYZE",
                    feature_ids=["F-01", "F-43"],
                    name="Static analysis (`flutter analyze`)",
                    status="PASS" if an_res.returncode == 0 else "FAIL",
                    duration_ms=an_res.duration_ms,
                    details=(
                        "0 issues found"
                        if an_res.returncode == 0
                        else f"exit={an_res.returncode}: {_tail(an_res.stdout or an_res.stderr, max_lines=4, max_chars=240)}"
                    ),
                    command="flutter analyze",
                )
            )

            art_json = tmp_dir / "artifacts.json"
            r_art, _ = _run_subscript_step(
                "T3-ARTIFACTS",
                ["F-01", "F-03", "F-04", "F-08", "F-09", "F-37", "F-39..F-42"],
                "Static artifacts, rules/blueprint, Android, cloudrun & workflows check",
                [
                    py,
                    str(SCRIPT_DIR / "check_artifacts_and_workflows.py"),
                    "--repo-root",
                    str(repo_root),
                    "--json-out",
                    str(art_json),
                ],
                repo_root,
                timeout=120,
                verbose=args.verbose,
                json_path=art_json,
            )
            results.append(r_art)

        # ==================== TIER 4 ====================
        if "4" in tiers_to_run:
            results.append(
                _run_dart_tier(
                    "T4-DART",
                    4,
                    ["F-06", "F-07", "F-11..F-38", "F-44..F-48"],
                    "Tier 4 Dart/Flutter Real-World Kia Rio 2012 Lima Workloads",
                    repo_root,
                    verbose=args.verbose,
                )
            )

            # T4-BUILD-WEB
            web_dir = repo_root / "build" / "web"
            index_html = web_dir / "index.html"
            bootstrap_js = web_dir / "flutter_bootstrap.js"
            bw_t0 = time.monotonic()
            bw_errors: list[str] = []
            reused_web = False
            if args.skip_build and index_html.is_file():
                reused_web = True
            else:
                bw_cmd = ["flutter", "build", "web", "--release", "--base-href", "/"]
                bw_res = run_cmd(bw_cmd, cwd=repo_root, timeout=600)
                _maybe_print_verbose_failure("T4-BUILD-WEB", bw_res, verbose=args.verbose)
                if bw_res.returncode != 0:
                    bw_errors.append(
                        f"flutter build web failed (exit={bw_res.returncode}): {_tail(bw_res.stderr or bw_res.stdout, max_lines=3, max_chars=220)}"
                    )

            if not index_html.is_file() or index_html.stat().st_size == 0:
                bw_errors.append("build/web/index.html missing or empty")
            else:
                idx_txt = index_html.read_text(encoding="utf-8", errors="replace")
                if '<base href="/">' not in idx_txt and "<base href='/'>" not in idx_txt:
                    bw_errors.append('build/web/index.html missing `<base href="/">`')
            if not bootstrap_js.is_file() or bootstrap_js.stat().st_size == 0:
                bw_errors.append("build/web/flutter_bootstrap.js missing or empty")

            results.append(
                CheckResult(
                    id="T4-BUILD-WEB",
                    feature_ids=["F-01", "F-41", "F-43"],
                    name="Release Flutter Web build (`--base-href \"/\"`)",
                    status="FAIL" if bw_errors else "PASS",
                    duration_ms=int((time.monotonic() - bw_t0) * 1000),
                    details=(
                        "; ".join(bw_errors)
                        if bw_errors
                        else (
                            "Reused verified build/web bundle (--skip-build)"
                            if reused_web
                            else "Built & verified release build/web (index.html + flutter_bootstrap.js + base href)"
                        )
                    ),
                )
            )

            # T4-WEB-LOCAL
            if not index_html.is_file():
                results.append(
                    CheckResult(
                        id="T4-WEB-LOCAL",
                        feature_ids=["F-01", "F-06", "F-10", "F-43", "F-47"],
                        name="Playwright headless Chromium smoke (local build/web)",
                        status="FAIL",
                        duration_ms=0,
                        details="Cannot run local Playwright smoke because build/web/index.html is missing.",
                    )
                )
            else:
                wl_json = tmp_dir / "web_local.json"
                r_wl, _ = _run_subscript_step(
                    "T4-WEB-LOCAL",
                    ["F-01", "F-06", "F-10", "F-43", "F-47"],
                    "Playwright headless Chromium smoke (local build/web)",
                    [
                        py,
                        str(SCRIPT_DIR / "web_smoke_playwright.py"),
                        "--build-dir",
                        str(web_dir),
                        "--json-out",
                        str(wl_json),
                    ],
                    repo_root,
                    timeout=240,
                    verbose=args.verbose,
                    json_path=wl_json,
                )
                # Also smoke-test cloudrun/server.js if staged cloudrun/public/index.html exists
                cr_server = repo_root / "cloudrun" / "server.js"
                cr_public = repo_root / "cloudrun" / "public"
                if r_wl.status == "PASS" and cr_server.is_file() and (cr_public / "index.html").is_file():
                    cr_json = tmp_dir / "web_cloudrun_local.json"
                    r_cr, _ = _run_subscript_step(
                        "T4-WEB-LOCAL-NODE",
                        ["F-39"],
                        "Playwright smoke via local cloudrun/server.js",
                        [
                            py,
                            str(SCRIPT_DIR / "web_smoke_playwright.py"),
                            "--build-dir",
                            str(cr_public),
                            "--server-script",
                            str(cr_server),
                            "--require-coop",
                            "--json-out",
                            str(cr_json),
                        ],
                        repo_root,
                        timeout=240,
                        verbose=args.verbose,
                        json_path=cr_json,
                    )
                    r_wl.duration_ms += r_cr.duration_ms
                    if r_cr.status != "PASS":
                        r_wl.status = "FAIL"
                        r_wl.details = f"build/web OK, but cloudrun/server.js smoke failed: {r_cr.details}"
                    else:
                        r_wl.details += " + local cloudrun/server.js COOP smoke PASS"
                results.append(r_wl)

            # T4-BUILD-APK
            apk_path = repo_root / APK_REL_PATH
            ba_t0 = time.monotonic()
            ba_errors: list[str] = []
            reused_apk = False
            if args.skip_build and apk_path.is_file():
                reused_apk = True
            else:
                ba_res = run_cmd(
                    ["flutter", "build", "apk", "--release"],
                    cwd=repo_root,
                    timeout=900,
                )
                _maybe_print_verbose_failure("T4-BUILD-APK", ba_res, verbose=args.verbose)
                if ba_res.returncode != 0:
                    ba_errors.append(
                        f"flutter build apk failed (exit={ba_res.returncode}): {_tail(ba_res.stderr or ba_res.stdout, max_lines=3, max_chars=220)}"
                    )
            if not apk_path.is_file():
                ba_errors.append(f"Expected APK not produced at {APK_REL_PATH}")

            results.append(
                CheckResult(
                    id="T4-BUILD-APK",
                    feature_ids=["F-01", "F-43"],
                    name="Release Android APK build (`flutter build apk --release`)",
                    status="FAIL" if ba_errors else "PASS",
                    duration_ms=int((time.monotonic() - ba_t0) * 1000),
                    details=(
                        "; ".join(ba_errors)
                        if ba_errors
                        else (
                            f"Reused existing APK at {APK_REL_PATH} (--skip-build)"
                            if reused_apk
                            else f"Built release APK at {APK_REL_PATH}"
                        )
                    ),
                )
            )

            # T4-APK-INSPECT
            results.append(_inspect_apk(repo_root, verbose=args.verbose))

            # T4-LIVE-CLOUD
            primary_cloud_url: str | None = None
            if args.skip_live_cloud:
                results.append(
                    CheckResult(
                        id="T4-LIVE-CLOUD",
                        feature_ids=["F-02..F-05", "F-08", "F-39", "F-40"],
                        name="Read-only live GCP, Firebase, Cloud Run & GitHub checks",
                        status="SKIP",
                        duration_ms=0,
                        details="Skipped via --skip-live-cloud",
                    )
                )
            else:
                lc_json = tmp_dir / "live_cloud.json"
                r_lc, lc_data = _run_subscript_step(
                    "T4-LIVE-CLOUD",
                    ["F-02..F-05", "F-08", "F-39", "F-40"],
                    "Read-only live GCP, Firebase, Cloud Run & GitHub checks",
                    [
                        py,
                        str(SCRIPT_DIR / "check_live_cloud.py"),
                        "--repo-root",
                        str(repo_root),
                        "--json-out",
                        str(lc_json),
                    ],
                    repo_root,
                    timeout=300,
                    verbose=args.verbose,
                    json_path=lc_json,
                )
                if isinstance(lc_data, dict) and isinstance(lc_data.get("metadata"), dict):
                    url_val = lc_data["metadata"].get("primaryCloudRunUrl")
                    if isinstance(url_val, str) and url_val.strip():
                        primary_cloud_url = url_val.strip()
                results.append(r_lc)

            # T4-WEB-LIVE
            if args.skip_live_cloud and not args.web_url:
                results.append(
                    CheckResult(
                        id="T4-WEB-LIVE",
                        feature_ids=["F-01", "F-05", "F-06", "F-10", "F-39", "F-47"],
                        name="Playwright headless Chromium smoke (live Cloud Run URL)",
                        status="SKIP",
                        duration_ms=0,
                        details="Skipped via --skip-live-cloud",
                    )
                )
            else:
                target_live_url = (args.web_url or primary_cloud_url or "").strip()
                if not target_live_url:
                    results.append(
                        CheckResult(
                            id="T4-WEB-LIVE",
                            feature_ids=["F-01", "F-05", "F-06", "F-10", "F-39", "F-47"],
                            name="Playwright headless Chromium smoke (live Cloud Run URL)",
                            status="FAIL",
                            duration_ms=0,
                            details="No live Cloud Run URL discovered from T4-LIVE-CLOUD and --web-url was not provided.",
                        )
                    )
                else:
                    wlive_json = tmp_dir / "web_live.json"
                    r_wlive, _ = _run_subscript_step(
                        "T4-WEB-LIVE",
                        ["F-01", "F-05", "F-06", "F-10", "F-39", "F-47"],
                        "Playwright headless Chromium smoke (live Cloud Run URL)",
                        [
                            py,
                            str(SCRIPT_DIR / "web_smoke_playwright.py"),
                            "--url",
                            target_live_url,
                            "--require-coop",
                            "--json-out",
                            str(wlive_json),
                        ],
                        repo_root,
                        timeout=240,
                        verbose=args.verbose,
                        json_path=wlive_json,
                    )
                    results.append(r_wlive)

    return SuiteReport(
        suite=f"run_e2e --tier {args.tier}",
        started_at_utc=started,
        duration_ms=int((time.monotonic() - t0) * 1000),
        repo_root=str(repo_root),
        results=results,
        metadata={
            "tier": args.tier,
            "skip_live_cloud": args.skip_live_cloud,
            "skip_build": args.skip_build,
            "web_url_override": args.web_url,
        },
    )


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Master opaque-box E2E test suite runner for Garage (Tiers 1-4)."
    )
    parser.add_argument(
        "--tier",
        choices=("1", "2", "3", "4", "all"),
        default="all",
        help="Tier to execute (default: all).",
    )
    parser.add_argument(
        "--skip-live-cloud",
        action="store_true",
        help="Skip live GCP/Firebase/Cloud Run/GitHub verification steps (offline/pre-M5 only).",
    )
    parser.add_argument(
        "--skip-build",
        action="store_true",
        help="Reuse existing build/web and release APK artifacts if already present.",
    )
    parser.add_argument(
        "--web-url",
        default=None,
        help="Optional live Cloud Run URL override for Tier 4 Playwright smoke.",
    )
    parser.add_argument(
        "--repo-root",
        default=None,
        help="Path to the garage repository root (default: auto-detected).",
    )
    parser.add_argument("--json-out", default=None, help="Optional path for JSON report.")
    parser.add_argument("--md-out", default=None, help="Optional path for Markdown report.")
    parser.add_argument(
        "--verbose",
        action="store_true",
        help="Print failing subprocess stdout/stderr tails to stderr.",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        repo_root = resolve_repo_root(args.repo_root, require_pubspec=True)
        report = run_tiers(args, repo_root)
    except Exception as exc:  # noqa: BLE001
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    print(render_markdown(report))
    write_reports(report, args.json_out, args.md_out)
    return 0 if report.overall_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())
