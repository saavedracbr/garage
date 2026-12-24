#!/usr/bin/env python3
"""Opaque-box privacy, PII, secrets, and forbidden-file scanner (F-10).

Scans working tree, tracked git files, and full git history (`git log --all`
author/committer emails, historical paths, and patch diffs) using abstract
detectors with zero real PII embedded in this script.

Supports `--self-test` to prove all leak classes (including git-history-only
deleted leaks) are caught in an ephemeral `/tmp` git repository while a clean
synthetic control repository passes with 0 findings.
"""

from __future__ import annotations

import argparse
import fnmatch
import os
import re
import sys
import tempfile
import time
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from _e2e_common import (  # noqa: E402
    CheckResult,
    SuiteReport,
    redact_value,
    render_markdown,
    resolve_repo_root,
    run_cmd,
    utc_now_iso,
    write_reports,
)

# Directories excluded from working-tree walk (tracked/committed files are still scanned via git).
EXCLUDED_WALK_DIRS = frozenset(
    {
        ".git",
        ".dart_tool",
        "build",
        ".idea",
        "__pycache__",
    }
)
EXCLUDED_WALK_REL_PREFIXES = (
    "android/.gradle/",
    "android/build/",
)

# Binary extensions skipped for text content regexes (paths are still checked by FORBIDDEN-FILE).
BINARY_EXTENSIONS = frozenset(
    {
        ".png",
        ".jpg",
        ".jpeg",
        ".gif",
        ".webp",
        ".ico",
        ".ttf",
        ".otf",
        ".woff",
        ".woff2",
        ".wasm",
        ".so",
        ".jar",
        ".dex",
        ".apk",
        ".aab",
        ".pdf",
        ".pyc",
        ".zip",
        ".gz",
        ".tar",
        ".class",
    }
)

# Safe public Firebase client configs (allowed by FORBIDDEN-FILE; contents STILL scanned!).
SAFE_CLIENT_CONFIG_ALLOWLIST = frozenset(
    {
        "firebase-applet-config.json",
        "firebase-blueprint.json",
        "android/app/google-services.json",
    }
)

FORBIDDEN_EXT_GLOBS = (
    "*.jks",
    "*.keystore",
    "*.p12",
    "*.pfx",
    "*.pem",
    "*.key",
    "*.p8",
    "*.mobileprovision",
)

FORBIDDEN_BASENAME_GLOBS = (
    "key.properties",
    ".env",
    ".env.*",
    "*service-account*.json",
    "*service_account*.json",
    "*client_secret*.json",
    "*credentials*.json",
    "*" + "tarj" + "eta*",
    "*" + "sun" + "arp*",
    "*" + "part" + "ida*",
)

# Programmatically assembled abstract detector patterns so this file scans ITSELF cleanly
# with zero self-exemption.
_PERSONAL_DOMAINS = "|".join(
    [
        "gm" + "ail",
        "hot" + "mail",
        "out" + "look",
        "li" + "ve",
        "yah" + "oo",
        "ic" + "loud",
        "pro" + "ton",
        "proton" + "mail",
        "m" + "e",
    ]
)
_OWNER_HANDLE = "saavedra" + "cbr"
_RE_EMAIL_PERSONAL = re.compile(
    r"(?i)\b[A-Z0-9._%+-]+" + "@" + r"(?:" + _PERSONAL_DOMAINS + r")\.[A-Z]{2,}\b"
)
_RE_EMAIL_OWNER = re.compile(
    r"(?i)\b" + _OWNER_HANDLE + "@" + r"(?!users\.noreply\.github\.com)[A-Z0-9.-]+\.[A-Z]{2,}\b"
)
_RE_EMAIL_RFC2606 = re.compile(
    r"(?i)\b[A-Z0-9._%+-]+" + "@" + r"(?:example\.(?:com|org|net)|test\.invalid)\b"
)

_RE_VIN_WMI = re.compile(
    r"(?i)\b(?:KN[A-HJ-NPR-Z0-9]{15}|KM[A-HJ-NPR-Z0-9]{15}|3KP[A-HJ-NPR-Z0-9]{14})\b"
)
_RE_VIN_CONTEXT = re.compile(
    r"(?i)(?:['\"]?\b(?:vin|chasis|nro_serie)\b['\"]?)\s*[:=]\s*['\"]?([A-HJ-NPR-Z0-9]{17})['\"]?"
)
_RE_VIN_TEST_SYNTHETIC = re.compile(
    r"(?i)^(?:TESTVIN|FAKEVIN|MOCKVIN|DEMO000)[A-Z0-9]{10}$"
)

_ENGINE_PREFIX = "G4" + "FA"
_RE_ENGINE_SERIAL_CODE = re.compile(
    r"(?i)\b" + _ENGINE_PREFIX + r"-?([A-Z0-9]{6,})\b"
)
_RE_ENGINE_SERIAL_SPACED = re.compile(
    r"(?i)\b" + _ENGINE_PREFIX + r"\s+([A-Z][A-Z0-9]{5,})\b"
)
_RE_ENGINE_SERIAL_CONTEXT = re.compile(
    r"(?i)(?:['\"]?\b(?:engineSerial|engine_serial|numero_motor|nro_motor)\b['\"]?\s*[:=]\s*)"
    r"(?:"
    r"['\"]([A-Z0-9 -]{6,})['\"]"
    r"|"
    r"([A-Z0-9][A-Z0-9-]{5,})(?![A-Za-z0-9_.-])"
    r")"
)
_RE_ENGINE_TEST_SYNTHETIC = re.compile(
    r"(?i)^(?:TESTENG|FAKEENG|" + _ENGINE_PREFIX + r"[- ]?TEST|MOCKENG)"
)

_RE_PLATE_CONTEXT = re.compile(
    r"(?i)(?:['\"]?\b(?:pl"
    + r"ate(?:_?number)?|pl"
    + r"aca(?:_?numero)?)\b['\"]?\s*[:=]\s*)"
    r"(?:"
    r"['\"]([A-Z0-9]{2,4}[- ]?[A-Z0-9]{3,4}|\d{4}[- ]?[A-Z]{2})['\"]"
    r"|"
    r"([A-Z0-9]{2,4}-[A-Z0-9]{3,4}|[A-Z0-9]{3} \d{3}|[A-Z]{2} \d{4}|\d{4} [A-Z]{2}|[A-Z0-9]{6})(?![A-Za-z0-9_.-])"
    r")"
)
_RE_PLATE_STANDALONE = re.compile(
    r"(?i)(?<![A-Za-z0-9_-])([A-HJ-NP-Z][A-HJ-NP-Z0-9]{2}-\d{3})(?![A-Za-z0-9_-])"
)
_RE_FIREBASE_PUBLIC_TOKEN = re.compile(
    r"(?:AIza" + r"Sy[A-Za-z0-9_-]{20,}|1:\d+:(?:web|android):[0-9a-f]+)"
)
_PLATE_TEST_PREFIXES = ("TST", "ABC", "XYZ", "DEM", "MOD", "000", "TEST")
# Strictly 3-character technical/domain acronyms checked case-insensitively against standalone plates.
_PLATE_TECH_IGNORE_PREFIXES = frozenset(
    {
        "AES",
        "AGP",
        "API",
        "APK",
        "APP",
        "ARN",
        "ATF",
        "BSD",
        "BTN",
        "CDN",
        "CLI",
        "CNG",
        "CPU",
        "CSS",
        "CSV",
        "DEX",
        "DNS",
        "DOC",
        "DOM",
        "DOT",
        "E2E",
        "ENV",
        "ERR",
        "FTP",
        "GCP",
        "GCS",
        "GIT",
        "GLP",
        "GMT",
        "GPL",
        "HEX",
        "IAM",
        "ICS",
        "ISO",
        "JDK",
        "JKS",
        "JPG",
        "JWT",
        "KMS",
        "KPI",
        "LOG",
        "LPG",
        "MD5",
        "MIT",
        "MTC",
        "NAV",
        "NPM",
        "P12",
        "PDF",
        "PEM",
        "PEN",
        "PET",
        "PFX",
        "PII",
        "PNG",
        "RAM",
        "REC",
        "RFC",
        "RGB",
        "RSA",
        "SDK",
        "SHA",
        "SPA",
        "SQL",
        "SSH",
        "SSL",
        "SVG",
        "TCP",
        "TLS",
        "UDP",
        "UID",
        "URI",
        "URL",
        "USD",
        "UTC",
        "UTF",
        "VEH",
        "WEB",
        "WMI",
        "XML",
        "YML",
    }
)

_PARTIDA_WORD = "part" + "ida"
_RE_PARTIDA = re.compile(
    r"(?i)(?:"
    r"(?:['\"]?\b(?:"
    + _PARTIDA_WORD
    + r"[\s_]*(?:registral|electr[oó]nica)|t[ií]tulo[\s_]*registral)\b['\"]?"
    r"(?:\s*(?:nro\.?|n[°ºo]\.?|sunarp))?\s*[:=#-]?\s*['\"]?\b\d{6,10}\b['\"]?)"
    r"|"
    r"(?:['\"]?\b"
    + _PARTIDA_WORD
    + r"\b['\"]?(?:\s*(?:sunarp\s*)?(?:nro\.?|n[°ºo]\.?|#)|\s+sunarp)\s*[:=#-]?\s*['\"]?\b\d{6,10}\b['\"]?)"
    r"|"
    r"(?:['\"]?\b"
    + _PARTIDA_WORD
    + r"\b['\"]?\s*[:=-]\s*['\"]?\b\d{8}\b['\"]?)"
    r")(?!\s*km\b)"
)

_SECRET_PATTERNS = (
    re.compile(
        "-----BEGIN " + r"(?:RSA |EC |DSA |OPENSSH |ENCRYPTED )?" + "PRIVATE KEY-----"
    ),
    re.compile(r'(?i)"client_' + r'secret"\s*:\s*"[^"]{6,}"'),
    re.compile(r'"type"\s*:\s*"service_' + r'account"'),
    re.compile("/opt/antigravity/" + "tokens/"),
    re.compile(r"\b" + "ya" + r"29\.[A-Za-z0-9_-]{20,}\b"),
    re.compile(
        r"\b(?:" + "gh" + "p|" + "gh" + "o|" + "gh" + "u|" + "gh" + r"s)_[A-Za-z0-9]{20,}\b"
    ),
    re.compile(r"\b" + "github_" + r"pat_[A-Za-z0-9_]{20,}\b"),
)

_KEYSTORE_PW_KEYS = (
    "store" + r"_?pass" + "word|"
    + "key" + r"_?pass" + "word|"
    + "keystore" + r"_?pass" + "word"
)
_RE_KEYSTORE_ASSIGN_KEY = re.compile(
    r"(?i)(?:['\"]?(?:\b|(?<=\\[nr]))(?:[A-Za-z0-9_]*_)?(?:"
    + _KEYSTORE_PW_KEYS
    + r")\b['\"]?)(?:\s*:\s*String\??\s*=[ \t]*|\s*[:=][ \t]*)"
)
_RE_KEYSTORE_CLI_FLAG = re.compile(
    r"(?i)(?:^|\s)-(?:" + "store" + "pass|" + "key" + r"pass)(?:[ \t]+|=[ \t]*)"
)
_RE_DYNAMIC_GHA_EXPR = re.compile(r"^\$\{\{[^}]+\}\}$")
_RE_DYNAMIC_ENV_REF = re.compile(
    r"^(?:\$[A-Za-z_][A-Za-z0-9_]*|\$\{[A-Za-z_][A-Za-z0-9_]*\})$"
)
_RE_DYNAMIC_FMT_ONLY = re.compile(
    r"^(?:%[sd]|%[({][A-Za-z0-9_]+[})][sd]|\{\d*\})$"
)
_RE_RUNTIME_PROP_LOOKUP = re.compile(
    r"(?i)^(?:"
    r"(?:keystoreProperties|properties|props)\s*(?:\[|\.\s*getProperty\s*\(|\.\s*get\s*\()|"
    r"System\.getenv\s*\(|"
    r"providers\.environmentVariable\s*\(|"
    r"Platform\.environment\s*\[|"
    r"project\.(?:findProperty|property)\s*\(|"
    r"env\.[A-Za-z_][A-Za-z0-9_]*"
    r")"
)
_RE_TRAILING_KOTLIN_CAST = re.compile(
    r"\s+as\??\s+[A-Za-z_][A-Za-z0-9_.]*\??$"
)
_RE_FALLBACK_OP = re.compile(
    r"^\s*(?:as\??\s+[A-Za-z_][A-Za-z0-9_.]*\??\s*)?(?:\?:|\|\|)\s*"
)
_NON_SECRET_PW_TOKENS = frozenset(
    {
        "null",
        "none",
        "true",
        "false",
        "undefined",
        "string",
        "optional",
        "secret",
        "throw",
    }
)

_RE_UPLOAD_REF = re.compile(
    r"(?i)(?:"
    + "/home/antigravity/"
    + "upload"
    + "|"
    + "tarj"
    + "eta_de_propiedad"
    + r")"
)


@dataclass(frozen=True)
class PrivacyFinding:
    rule_id: str
    source_type: str
    path: str
    line_or_commit: str
    redacted_snippet: str


def normalize_rel_path(rel_path: str) -> str:
    norm = rel_path.replace("\\", "/")
    while norm.startswith("./"):
        norm = norm[2:]
    return norm.lstrip("/")


def is_test_path(rel_path: str) -> bool:
    norm = normalize_rel_path(rel_path)
    return norm.startswith("test/") or norm.startswith("tool/e2e/")


def is_forbidden_path(rel_path: str) -> tuple[bool, str]:
    norm = normalize_rel_path(rel_path)
    if not norm:
        return False, ""
    if norm in SAFE_CLIENT_CONFIG_ALLOWLIST:
        return False, ""

    low = norm.lower()
    parts = low.split("/")
    base = parts[-1]

    if ".agents" in parts:
        return True, "forbidden .agents directory"
    if "upload" in parts[:-1] or low == "upload" or low.startswith("upload/"):
        return True, "forbidden upload directory"

    for pat in FORBIDDEN_EXT_GLOBS:
        if fnmatch.fnmatch(base, pat):
            return True, f"forbidden extension ({pat})"

    for pat in FORBIDDEN_BASENAME_GLOBS:
        if fnmatch.fnmatch(base, pat):
            return True, f"forbidden filename ({pat})"

    return False, ""


def _is_synthetic_plate(val: str) -> bool:
    upper = val.upper()
    prefix = re.split(r"[- ]", upper, maxsplit=1)[0]
    if prefix in _PLATE_TEST_PREFIXES:
        return True
    return any(upper.startswith(p) for p in _PLATE_TEST_PREFIXES)


def _strip_balanced_outer_parens(expr: str) -> str:
    s = expr.strip()
    while len(s) >= 2 and s[0] == "(" and s[-1] == ")":
        depth = 0
        in_s = False
        in_d = False
        matches_end = True
        for idx, ch in enumerate(s):
            if in_s:
                if ch == "'" and (idx == 0 or s[idx - 1] != "\\"):
                    in_s = False
                continue
            if in_d:
                if ch == '"' and (idx == 0 or s[idx - 1] != "\\"):
                    in_d = False
                continue
            if ch == "'":
                in_s = True
            elif ch == '"':
                in_d = True
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0 and idx < len(s) - 1:
                    matches_end = False
                    break
        if not matches_end or depth != 0:
            break
        s = s[1:-1].strip()
    return s


def _unwrap_runtime_expr(expr: str) -> str:
    cur = expr.strip()
    while True:
        nxt = _strip_balanced_outer_parens(cur)
        m_wrap = re.match(r"^(?:checkNotNull|requireNotNull)\s*(\(.*\))$", nxt)
        if m_wrap:
            inner_raw = m_wrap.group(1)
            unwrapped = _strip_balanced_outer_parens(inner_raw)
            if unwrapped != inner_raw:
                nxt = unwrapped
        nxt2 = _RE_TRAILING_KOTLIN_CAST.sub("", nxt).strip()
        if nxt2 == cur:
            return cur
        cur = nxt2


def _split_top_level_fallback(expr: str) -> list[str]:
    """Split `expr` on top-level `?:` or `||` operators (depth 0, outside quotes)."""
    parts: list[str] = []
    buf: list[str] = []
    depth_p = 0
    depth_b = 0
    depth_c = 0
    in_s = False
    in_d = False
    i = 0
    n = len(expr)
    while i < n:
        ch = expr[i]
        if in_s:
            buf.append(ch)
            if ch == "\\" and i + 1 < n:
                buf.append(expr[i + 1])
                i += 2
                continue
            if ch == "'":
                in_s = False
            i += 1
            continue
        if in_d:
            buf.append(ch)
            if ch == "\\" and i + 1 < n:
                buf.append(expr[i + 1])
                i += 2
                continue
            if ch == '"':
                in_d = False
            i += 1
            continue
        if ch == "'":
            in_s = True
            buf.append(ch)
        elif ch == '"':
            in_d = True
            buf.append(ch)
        elif ch == "(":
            depth_p += 1
            buf.append(ch)
        elif ch == ")":
            depth_p = max(0, depth_p - 1)
            buf.append(ch)
        elif ch == "[":
            depth_b += 1
            buf.append(ch)
        elif ch == "]":
            depth_b = max(0, depth_b - 1)
            buf.append(ch)
        elif ch == "{":
            depth_c += 1
            buf.append(ch)
        elif ch == "}":
            depth_c = max(0, depth_c - 1)
            buf.append(ch)
        elif (
            depth_p == 0
            and depth_b == 0
            and depth_c == 0
            and i + 1 < n
            and expr[i : i + 2] in ("?:", "||")
        ):
            parts.append("".join(buf).strip())
            buf = []
            i += 2
            continue
        else:
            buf.append(ch)
        i += 1
    parts.append("".join(buf).strip())
    return parts


def _is_runtime_prop_lookup(expr: str) -> bool:
    return bool(_RE_RUNTIME_PROP_LOOKUP.match(_unwrap_runtime_expr(expr)))


def _extract_rhs_expr(line: str, start: int) -> tuple[str, str, int]:
    """Extract (quote_kind, value, end_idx) for a keystore password RHS starting at `start`."""
    n = len(line)
    if start >= n:
        return ("unquoted", "", n)
    ch0 = line[start]
    if ch0 == '"':
        i = start + 1
        while i < n:
            if line[i] == "\\" and i + 1 < n:
                i += 2
                continue
            if line[i] == '"':
                return ("double", line[start + 1 : i], i + 1)
            i += 1
        return ("double", line[start + 1 :], n)
    if ch0 == "'":
        i = start + 1
        while i < n:
            if line[i] == "'":
                return ("single", line[start + 1 : i], i + 1)
            i += 1
        return ("single", line[start + 1 :], n)
    if line.startswith("${{", start):
        end = line.find("}}", start + 3)
        if end != -1:
            return ("gha_expr", line[start : end + 2], end + 2)
        return ("unquoted", line[start:].strip(), n)

    i = start
    depth_p = 0
    depth_b = 0
    depth_c = 0
    in_s = False
    in_d = False
    while i < n:
        c = line[i]
        if in_s:
            if c == "\\" and i + 1 < n:
                i += 2
                continue
            if c == "'":
                in_s = False
            i += 1
            continue
        if in_d:
            if c == "\\" and i + 1 < n:
                i += 2
                continue
            if c == '"':
                in_d = False
            i += 1
            continue
        if depth_p > 0 or depth_b > 0 or depth_c > 0:
            if c == "'":
                in_s = True
            elif c == '"':
                in_d = True
            elif c == "(":
                depth_p += 1
            elif c == ")":
                depth_p = max(0, depth_p - 1)
            elif c == "[":
                depth_b += 1
            elif c == "]":
                depth_b = max(0, depth_b - 1)
            elif c == "{":
                depth_c += 1
            elif c == "}":
                depth_c = max(0, depth_c - 1)
            i += 1
            continue
        if c in " \t\r\n#,;\"'}":
            break
        if c == "\\" and i + 1 < n and line[i + 1] in ("n", "r"):
            break
        if i + 1 < n and line[i : i + 2] in ("?:", "||"):
            break
        if c == "/" and i + 1 < n and line[i + 1] == "/":
            break
        if c == "(":
            depth_p += 1
        elif c == "[":
            depth_b += 1
        elif c == "{":
            depth_c += 1
        i += 1
    return ("unquoted", line[start:i], i)


def _find_hardcoded_keystore_passwords(line: str) -> list[str]:
    """Detect hardcoded keystore/key passwords while excluding dynamic secret/env expansions."""
    hits: list[str] = []

    def _is_secret_literal(val: str, *, quote_kind: str) -> bool:
        cleaned = val.strip()
        if len(cleaned) < 4:
            return False
        if quote_kind == "gha_expr" or _RE_DYNAMIC_GHA_EXPR.fullmatch(cleaned):
            return False
        if _RE_DYNAMIC_FMT_ONLY.fullmatch(cleaned):
            return False
        if quote_kind == "single":
            # Single-quoted `$VAR` does NOT expand in shell/Dart/Python
            return True
        if _RE_DYNAMIC_ENV_REF.fullmatch(cleaned):
            return False
        if quote_kind == "unquoted":
            unwrapped = _unwrap_runtime_expr(cleaned)
            branches = _split_top_level_fallback(unwrapped)
            if len(branches) > 1:
                if _is_runtime_prop_lookup(branches[0]):
                    for fb in branches[1:]:
                        if not fb:
                            continue
                        fb_qk, fb_val, _ = _extract_rhs_expr(fb, 0)
                        if _is_secret_literal(fb_val, quote_kind=fb_qk):
                            return True
                    return False
            elif _is_runtime_prop_lookup(unwrapped):
                return False
            if cleaned.lower().rstrip("?,)") in _NON_SECRET_PW_TOKENS:
                return False
        return True

    for key_pat in (_RE_KEYSTORE_ASSIGN_KEY, _RE_KEYSTORE_CLI_FLAG):
        pos = 0
        while pos < len(line):
            m = key_pat.search(line, pos)
            if not m:
                break
            quote_kind, val, end_idx = _extract_rhs_expr(line, m.end())
            if _is_secret_literal(val, quote_kind=quote_kind):
                hits.append(line[m.start() : end_idx].strip())
                pos = max(end_idx, m.end())
                continue
            cur_end = end_idx
            if quote_kind == "unquoted" and _is_runtime_prop_lookup(val):
                while cur_end < len(line):
                    m_fb = _RE_FALLBACK_OP.match(line[cur_end:])
                    if not m_fb:
                        break
                    fb_start = cur_end + m_fb.end()
                    fb_qk, fb_val, fb_end = _extract_rhs_expr(line, fb_start)
                    if _is_secret_literal(fb_val, quote_kind=fb_qk):
                        hits.append(line[m.start() : fb_end].strip())
                        cur_end = fb_end
                        break
                    cur_end = max(fb_end, fb_start)
                    if not (fb_qk == "unquoted" and _is_runtime_prop_lookup(fb_val)):
                        break
            pos = max(cur_end, m.end())

    return hits


def scan_line_for_pii(
    line: str,
    rel_path: str,
    *,
    source_type: str,
    line_or_commit: str,
    rule_ids: set[str] | None = None,
) -> list[PrivacyFinding]:
    findings: list[PrivacyFinding] = []
    test_scope = is_test_path(rel_path)

    def want(rid: str) -> bool:
        return rule_ids is None or rid in rule_ids

    # 1. PII-EMAIL
    if want("PII-EMAIL"):
        for pat in (_RE_EMAIL_PERSONAL, _RE_EMAIL_OWNER):
            for m in pat.finditer(line):
                findings.append(
                    PrivacyFinding(
                        rule_id="PII-EMAIL",
                        source_type=source_type,
                        path=rel_path,
                        line_or_commit=line_or_commit,
                        redacted_snippet=redact_value(m.group(0)),
                    )
                )
        if not test_scope:
            for m in _RE_EMAIL_RFC2606.finditer(line):
                findings.append(
                    PrivacyFinding(
                        rule_id="PII-EMAIL",
                        source_type=source_type,
                        path=rel_path,
                        line_or_commit=line_or_commit,
                        redacted_snippet=redact_value(m.group(0)),
                    )
                )

    # 2. PII-VIN-KIA
    if want("PII-VIN-KIA"):
        seen_vin: set[str] = set()
        for m in _RE_VIN_WMI.finditer(line):
            cand = m.group(0)
            if not any(ch.isdigit() for ch in cand):
                continue
            if test_scope and _RE_VIN_TEST_SYNTHETIC.match(cand):
                continue
            seen_vin.add(cand.upper())
            findings.append(
                PrivacyFinding(
                    rule_id="PII-VIN-KIA",
                    source_type=source_type,
                    path=rel_path,
                    line_or_commit=line_or_commit,
                    redacted_snippet=redact_value(cand),
                )
            )
        for m in _RE_VIN_CONTEXT.finditer(line):
            cand = m.group(1)
            if cand.upper() in seen_vin:
                continue
            if not any(ch.isdigit() for ch in cand):
                continue
            if test_scope and _RE_VIN_TEST_SYNTHETIC.match(cand):
                continue
            seen_vin.add(cand.upper())
            findings.append(
                PrivacyFinding(
                    rule_id="PII-VIN-KIA",
                    source_type=source_type,
                    path=rel_path,
                    line_or_commit=line_or_commit,
                    redacted_snippet=redact_value(cand),
                )
            )

    # 3. PII-ENGINE-SERIAL
    if want("PII-ENGINE-SERIAL"):
        seen_eng: set[str] = set()
        for m in _RE_ENGINE_SERIAL_CODE.finditer(line):
            cand = m.group(0)
            serial_suffix = m.group(1)
            if not any(ch.isdigit() for ch in serial_suffix):
                continue
            if test_scope and _RE_ENGINE_TEST_SYNTHETIC.match(cand):
                continue
            seen_eng.add(cand.upper())
            findings.append(
                PrivacyFinding(
                    rule_id="PII-ENGINE-SERIAL",
                    source_type=source_type,
                    path=rel_path,
                    line_or_commit=line_or_commit,
                    redacted_snippet=redact_value(cand),
                )
            )
        for m in _RE_ENGINE_SERIAL_SPACED.finditer(line):
            cand = m.group(0)
            serial_suffix = m.group(1)
            if cand.upper() in seen_eng:
                continue
            if sum(ch.isdigit() for ch in serial_suffix) < 3:
                continue
            if serial_suffix.lower().endswith(("cc", "km", "hp")):
                continue
            if test_scope and _RE_ENGINE_TEST_SYNTHETIC.match(cand):
                continue
            seen_eng.add(cand.upper())
            findings.append(
                PrivacyFinding(
                    rule_id="PII-ENGINE-SERIAL",
                    source_type=source_type,
                    path=rel_path,
                    line_or_commit=line_or_commit,
                    redacted_snippet=redact_value(cand),
                )
            )
        for m in _RE_ENGINE_SERIAL_CONTEXT.finditer(line):
            cand = (m.group(1) or m.group(2) or "").strip()
            if not cand or cand.upper() in seen_eng:
                continue
            if sum(ch.isdigit() for ch in cand) < 2:
                continue
            if test_scope and _RE_ENGINE_TEST_SYNTHETIC.match(cand):
                continue
            seen_eng.add(cand.upper())
            findings.append(
                PrivacyFinding(
                    rule_id="PII-ENGINE-SERIAL",
                    source_type=source_type,
                    path=rel_path,
                    line_or_commit=line_or_commit,
                    redacted_snippet=redact_value(cand),
                )
            )

    # 4. PII-PLATE-PERU (2-tier)
    if want("PII-PLATE-PERU"):
        seen_plates: set[str] = set()
        for m in _RE_PLATE_CONTEXT.finditer(line):
            is_unquoted = m.group(1) is None and m.group(2) is not None
            cand = (m.group(1) or m.group(2) or "").strip()
            if not cand:
                continue
            if is_unquoted and re.fullmatch(r"[a-z]{2} \d{4}|\d{4} [a-z]{2}", cand):
                continue
            if not any(ch.isalpha() for ch in cand) or sum(ch.isdigit() for ch in cand) < 3:
                continue
            if test_scope and _is_synthetic_plate(cand):
                continue
            seen_plates.add(cand.upper())
            findings.append(
                PrivacyFinding(
                    rule_id="PII-PLATE-PERU",
                    source_type=source_type,
                    path=rel_path,
                    line_or_commit=line_or_commit,
                    redacted_snippet=redact_value(cand),
                )
            )
        # Mask ONLY matched public Firebase key / App ID token spans (never skip the whole line)
        masked_line = _RE_FIREBASE_PUBLIC_TOKEN.sub(
            lambda m: " " * len(m.group(0)), line
        )
        for m in _RE_PLATE_STANDALONE.finditer(masked_line):
            cand = m.group(1)
            if cand.upper() in seen_plates:
                continue
            prefix_raw = cand.split("-", 1)[0]
            prefix = prefix_raw.upper()
            if prefix in _PLATE_TECH_IGNORE_PREFIXES:
                continue
            if cand == cand.lower() and not any(ch.isdigit() for ch in prefix_raw):
                continue
            if test_scope and _is_synthetic_plate(cand):
                continue
            findings.append(
                PrivacyFinding(
                    rule_id="PII-PLATE-PERU",
                    source_type=source_type,
                    path=rel_path,
                    line_or_commit=line_or_commit,
                    redacted_snippet=redact_value(cand),
                )
            )

    # 5. PII-PARTIDA
    if want("PII-PARTIDA"):
        for m in _RE_PARTIDA.finditer(line):
            findings.append(
                PrivacyFinding(
                    rule_id="PII-PARTIDA",
                    source_type=source_type,
                    path=rel_path,
                    line_or_commit=line_or_commit,
                    redacted_snippet=redact_value(m.group(0)),
                )
            )

    # 6. PII-SECRET-MATERIAL
    if want("PII-SECRET-MATERIAL"):
        for pat in _SECRET_PATTERNS:
            for m in pat.finditer(line):
                findings.append(
                    PrivacyFinding(
                        rule_id="PII-SECRET-MATERIAL",
                        source_type=source_type,
                        path=rel_path,
                        line_or_commit=line_or_commit,
                        redacted_snippet=redact_value(m.group(0)),
                    )
                )
        for hit in _find_hardcoded_keystore_passwords(line):
            findings.append(
                PrivacyFinding(
                    rule_id="PII-SECRET-MATERIAL",
                    source_type=source_type,
                    path=rel_path,
                    line_or_commit=line_or_commit,
                    redacted_snippet=redact_value(hit),
                )
            )

    # 7. PII-UPLOAD-REF
    if want("PII-UPLOAD-REF"):
        for m in _RE_UPLOAD_REF.finditer(line):
            findings.append(
                PrivacyFinding(
                    rule_id="PII-UPLOAD-REF",
                    source_type=source_type,
                    path=rel_path,
                    line_or_commit=line_or_commit,
                    redacted_snippet=redact_value(m.group(0)),
                )
            )

    return findings


def scan_text_for_pii(
    text: str,
    rel_path: str,
    *,
    source_type: str = "content",
    rule_ids: set[str] | None = None,
) -> list[PrivacyFinding]:
    """Reusable multi-line PII scanner shared with web smoke and live cloud checks."""
    all_findings: list[PrivacyFinding] = []
    norm_path = normalize_rel_path(rel_path)
    for idx, line in enumerate(text.splitlines(), start=1):
        all_findings.extend(
            scan_line_for_pii(
                line,
                norm_path,
                source_type=source_type,
                line_or_commit=f"L{idx}",
                rule_ids=rule_ids,
            )
        )
    return all_findings


def _is_excluded_walk_dir(rel_dir: str) -> bool:
    norm = normalize_rel_path(rel_dir)
    if not norm:
        return False
    parts = norm.split("/")
    if any(part in EXCLUDED_WALK_DIRS for part in parts):
        return True
    norm_slash = norm + "/"
    return any(norm_slash.startswith(prefix) for prefix in EXCLUDED_WALK_REL_PREFIXES)


def scan_working_tree(repo_root: Path) -> tuple[list[PrivacyFinding], int]:
    findings: list[PrivacyFinding] = []
    files_scanned = 0

    for dirpath, dirnames, filenames in os.walk(repo_root):
        rel_dir = os.path.relpath(dirpath, repo_root)
        if rel_dir == ".":
            rel_dir = ""
        # Check forbidden directories (e.g. .agents, upload) before pruning
        pruned: list[str] = []
        for d in sorted(dirnames):
            child_rel = f"{rel_dir}/{d}" if rel_dir else d
            if _is_excluded_walk_dir(child_rel):
                continue
            pruned.append(d)
        dirnames[:] = pruned

        for fname in sorted(filenames):
            rel_path = normalize_rel_path(f"{rel_dir}/{fname}" if rel_dir else fname)
            files_scanned += 1

            forbidden, reason = is_forbidden_path(rel_path)
            if forbidden:
                findings.append(
                    PrivacyFinding(
                        rule_id="FORBIDDEN-FILE",
                        source_type="working_tree",
                        path=rel_path,
                        line_or_commit="working_tree",
                        redacted_snippet=redact_value(reason),
                    )
                )

            full_path = Path(dirpath) / fname
            if full_path.suffix.lower() in BINARY_EXTENSIONS:
                continue
            try:
                raw = full_path.read_bytes()
            except OSError:
                continue
            if b"\x00" in raw[:4096]:
                continue
            text = raw.decode("utf-8", errors="replace")
            findings.extend(
                scan_text_for_pii(text, rel_path, source_type="working_tree")
            )

    return findings, files_scanned


def scan_git_tracked_and_history(
    repo_root: Path,
) -> tuple[list[PrivacyFinding], dict[str, Any], str | None]:
    findings: list[PrivacyFinding] = []
    meta: dict[str, Any] = {
        "tracked_files": 0,
        "commits_scanned": 0,
    }

    if not (repo_root / ".git").exists():
        return (
            findings,
            meta,
            "Not a git repository (.git missing); pass --working-tree-only for pre-git checks.",
        )

    git_base = ["git", "-c", "core.quotePath=false"]

    # 1. Tracked files
    ls_res = run_cmd([*git_base, "ls-files"], cwd=repo_root, timeout=60)
    if ls_res.returncode != 0:
        return findings, meta, f"git ls-files failed: {ls_res.stderr.strip()}"
    tracked = [line.strip() for line in ls_res.stdout.splitlines() if line.strip()]
    meta["tracked_files"] = len(tracked)
    for rel_path in tracked:
        forbidden, reason = is_forbidden_path(rel_path)
        if forbidden:
            findings.append(
                PrivacyFinding(
                    rule_id="FORBIDDEN-FILE",
                    source_type="git_tracked",
                    path=normalize_rel_path(rel_path),
                    line_or_commit="HEAD",
                    redacted_snippet=redact_value(reason),
                )
            )

    # Check whether any commits exist
    cnt_res = run_cmd([*git_base, "rev-list", "--all", "--count"], cwd=repo_root, timeout=30)
    if cnt_res.returncode != 0:
        return findings, meta, f"git rev-list failed: {cnt_res.stderr.strip()}"
    commit_count = int(cnt_res.stdout.strip() or "0")
    meta["commits_scanned"] = commit_count
    if commit_count == 0:
        return findings, meta, None

    # 2. Author & committer emails across all branches/tags
    email_res = run_cmd(
        [*git_base, "log", "--all", "--format=%H|%ae|%ce"], cwd=repo_root, timeout=60
    )
    if email_res.returncode != 0:
        return findings, meta, f"git log emails failed: {email_res.stderr.strip()}"
    for row in email_res.stdout.splitlines():
        parts = row.split("|")
        if len(parts) < 3:
            continue
        commit_sha, author_email, committer_email = parts[0][:12], parts[1].strip(), parts[2].strip()
        for label, email in (("author", author_email), ("committer", committer_email)):
            if not email:
                continue
            if email.lower().endswith("@users.noreply.github.com"):
                continue
            if _RE_EMAIL_PERSONAL.search(email) or _RE_EMAIL_OWNER.search(email):
                findings.append(
                    PrivacyFinding(
                        rule_id="PII-EMAIL",
                        source_type=f"git_{label}_email",
                        path="<git-commit-metadata>",
                        line_or_commit=commit_sha,
                        redacted_snippet=redact_value(email),
                    )
                )

    # 3. Commit messages across all branches/tags
    msg_res = run_cmd(
        [*git_base, "log", "--all", "--format====COMMIT:%H===%n%B"],
        cwd=repo_root,
        timeout=90,
    )
    if msg_res.returncode != 0:
        return findings, meta, f"git log commit messages failed: {msg_res.stderr.strip()}"
    current_commit = "unknown"
    for msg_line in msg_res.stdout.splitlines():
        s = msg_line.strip()
        if s.startswith("===COMMIT:") and s.endswith("==="):
            current_commit = s[len("===COMMIT:") : -3][:12]
            continue
        if not s:
            continue
        findings.extend(
            scan_line_for_pii(
                msg_line,
                "<git-commit-message>",
                source_type="git_commit_message",
                line_or_commit=current_commit,
            )
        )

    # 4. Historical paths across all commits (including merge commits via -m)
    names_res = run_cmd(
        [*git_base, "log", "--all", "-m", "--name-only", "--pretty=format:===COMMIT:%H==="],
        cwd=repo_root,
        timeout=90,
    )
    if names_res.returncode != 0:
        return findings, meta, f"git log paths failed: {names_res.stderr.strip()}"
    current_commit = "unknown"
    seen_hist_forbidden: set[tuple[str, str]] = set()
    for line in names_res.stdout.splitlines():
        s = line.strip()
        if not s:
            continue
        if s.startswith("===COMMIT:") and s.endswith("==="):
            current_commit = s[len("===COMMIT:") : -3][:12]
            continue
        norm_p = normalize_rel_path(s)
        forbidden, reason = is_forbidden_path(norm_p)
        if forbidden:
            key = (current_commit, norm_p)
            if key not in seen_hist_forbidden:
                seen_hist_forbidden.add(key)
                findings.append(
                    PrivacyFinding(
                        rule_id="FORBIDDEN-FILE",
                        source_type="git_history_path",
                        path=norm_p,
                        line_or_commit=current_commit,
                        redacted_snippet=redact_value(reason),
                    )
                )

    # 5. Full patch diffs across all commits (including merge commits via -m)
    patch_res = run_cmd(
        [*git_base, "log", "--all", "-m", "-p", "--no-color", "--unified=0"],
        cwd=repo_root,
        timeout=180,
    )
    if patch_res.returncode != 0:
        return findings, meta, f"git log patch failed: {patch_res.stderr.strip()}"

    current_commit = "unknown"
    current_path = "<unknown>"
    prev_minus_path = "<unknown>"
    for raw_line in patch_res.stdout.splitlines():
        if raw_line.startswith("commit "):
            tokens = raw_line.split()
            if len(tokens) >= 2 and re.fullmatch(r"[0-9a-fA-F]{7,40}", tokens[1]):
                current_commit = tokens[1][:12]
            continue
        if raw_line.startswith("diff --git "):
            m_diff = re.match(r"^diff --git a/(.+) b/(.+)$", raw_line)
            if m_diff:
                prev_minus_path = normalize_rel_path(m_diff.group(1))
                current_path = normalize_rel_path(m_diff.group(2))
            continue
        if raw_line.startswith("--- "):
            p = raw_line[4:].strip()
            if p.startswith("a/"):
                prev_minus_path = normalize_rel_path(p[2:])
            continue
        if raw_line.startswith("+++ "):
            p = raw_line[4:].strip()
            if p.startswith("b/"):
                current_path = normalize_rel_path(p[2:])
            elif p == "/dev/null":
                current_path = prev_minus_path
            continue
        if raw_line.startswith("+") or raw_line.startswith("-"):
            # Skip binary file notices
            content_line = raw_line[1:]
            target_path = prev_minus_path if raw_line.startswith("-") else current_path
            if Path(target_path).suffix.lower() in BINARY_EXTENSIONS:
                continue
            findings.extend(
                scan_line_for_pii(
                    content_line,
                    target_path,
                    source_type="git_history_diff",
                    line_or_commit=current_commit,
                )
            )

    return findings, meta, None


def _init_temp_git_repo(repo_dir: Path) -> None:
    repo_dir.mkdir(parents=True, exist_ok=True)
    noreply_email = "12345+" + _OWNER_HANDLE + "@" + "users.noreply.github.com"
    for cmd in (
        ["git", "init", "-b", "main"],
        ["git", "config", "user.name", "Synthetic E2E"],
        ["git", "config", "user.email", noreply_email],
    ):
        res = run_cmd(cmd, cwd=repo_dir, timeout=30)
        if res.returncode != 0:
            raise RuntimeError(f"Temp git setup failed ({cmd}): {res.stderr.strip()}")


def _git_commit_all(repo_dir: Path, message: str) -> None:
    for cmd in (
        ["git", "add", "-A"],
        ["git", "commit", "-m", message, "--allow-empty"],
    ):
        res = run_cmd(cmd, cwd=repo_dir, timeout=30)
        if res.returncode != 0:
            raise RuntimeError(f"Temp git commit failed ({cmd}): {res.stderr.strip()}")


def run_self_test() -> SuiteReport:
    started = utc_now_iso()
    t0 = time.monotonic()
    results: list[CheckResult] = []

    with tempfile.TemporaryDirectory(prefix="garage_privacy_selftest_") as tmp_str:
        tmp_root = Path(tmp_str)

        def run_case(
            cid: str,
            name: str,
            expected_rules: set[str],
            setup_fn: Any,
            *,
            expect_clean: bool = False,
            expected_paths: set[str] | None = None,
            require_clean_wt: bool = False,
        ) -> None:
            ct0 = time.monotonic()
            case_dir = tmp_root / cid.lower()
            _init_temp_git_repo(case_dir)
            setup_fn(case_dir)
            wt_findings, _ = scan_working_tree(case_dir)
            git_findings, _, git_err = scan_git_tracked_and_history(case_dir)
            combined = wt_findings + git_findings
            found_rules = {f.rule_id for f in combined}
            found_paths = {f.path for f in combined}
            dur = int((time.monotonic() - ct0) * 1000)

            if git_err:
                results.append(
                    CheckResult(
                        id=cid,
                        feature_ids=["F-10"],
                        name=name,
                        status="FAIL",
                        duration_ms=dur,
                        details=f"Git scan error: {git_err}",
                    )
                )
                return

            if expect_clean:
                ok = len(combined) == 0
                details = (
                    "0 findings on clean synthetic control repo"
                    if ok
                    else f"Unexpected findings: {sorted(found_rules)} ({len(combined)} total)"
                )
            else:
                ok = expected_rules.issubset(found_rules)
                if expected_paths is not None:
                    ok = ok and expected_paths.issubset(found_paths)
                if require_clean_wt:
                    ok = ok and len(wt_findings) == 0 and len(git_findings) > 0
                details = (
                    f"Detected expected rules {sorted(expected_rules)} ({len(combined)} findings)"
                    if ok
                    else (
                        f"Expected rules={sorted(expected_rules)}, paths={sorted(expected_paths or set())}, "
                        f"clean_wt={require_clean_wt}; got rules={sorted(found_rules)}, "
                        f"paths={sorted(found_paths)}, wt_count={len(wt_findings)}"
                    )
                )

            results.append(
                CheckResult(
                    id=cid,
                    feature_ids=["F-10"],
                    name=name,
                    status="PASS" if ok else "FAIL",
                    duration_ms=dur,
                    details=details,
                )
            )

        # Case 1: Personal email leak in lib/
        def case1(d: Path) -> None:
            (d / "lib").mkdir(parents=True, exist_ok=True)
            email = "selftest" + "@" + "gm" + "ail.com"
            (d / "lib" / "leak_email.dart").write_text(
                f"const owner = '{email}';\n", encoding="utf-8"
            )
            _git_commit_all(d, "add email leak")

        run_case("SELF-01", "Detect personal email in lib/", {"PII-EMAIL"}, case1)

        # Case 2: Synthetic Kia-format 17-char VIN in lib/
        def case2(d: Path) -> None:
            (d / "lib").mkdir(parents=True, exist_ok=True)
            vin = "KN" + ("A" * 10) + "00001"
            (d / "lib" / "leak_vin.dart").write_text(
                f"const v = '{vin}';\n", encoding="utf-8"
            )
            _git_commit_all(d, "add vin leak")

        run_case("SELF-02", "Detect Kia-format 17-char VIN in lib/", {"PII-VIN-KIA"}, case2)

        # Case 3: Synthetic G4FA + 8-char engine serial in lib/
        def case3(d: Path) -> None:
            (d / "lib").mkdir(parents=True, exist_ok=True)
            eng = _ENGINE_PREFIX + "00000001"
            (d / "lib" / "leak_eng.dart").write_text(
                f"const eng = '{eng}';\n", encoding="utf-8"
            )
            _git_commit_all(d, "add engine serial leak")

        run_case(
            "SELF-03",
            "Detect G4FA engine serial in lib/",
            {"PII-ENGINE-SERIAL"},
            case3,
        )

        # Case 4: Synthetic Peru plate in lib/
        def case4(d: Path) -> None:
            (d / "lib").mkdir(parents=True, exist_ok=True)
            plate_val = "P9" + "Z-" + "888"
            (d / "lib" / "leak_plate.dart").write_text(
                "const pl" + f'ate = "{plate_val}";\n', encoding="utf-8"
            )
            _git_commit_all(d, "add plate leak")

        run_case("SELF-04", "Detect Peru license plate in lib/", {"PII-PLATE-PERU"}, case4)

        # Case 5: Synthetic Partida Registral in lib/
        def case5(d: Path) -> None:
            (d / "lib").mkdir(parents=True, exist_ok=True)
            txt = "Part" + "ida Registral: " + "5200" + "0001"
            (d / "lib" / "leak_reg.dart").write_text(
                f"// {txt}\n", encoding="utf-8"
            )
            _git_commit_all(d, "add registry leak")

        run_case("SELF-05", "Detect Partida Registral in lib/", {"PII-PARTIDA"}, case5)

        # Case 6: Forbidden keystore + .env.local
        def case6(d: Path) -> None:
            (d / "android" / "app").mkdir(parents=True, exist_ok=True)
            (d / "android" / "app" / "fake.jks").write_bytes(b"FAKEKEYSTORE")
            (d / ".env.local").write_text("FOO=bar\n", encoding="utf-8")
            _git_commit_all(d, "add forbidden files")

        run_case(
            "SELF-06",
            "Detect forbidden keystore (.jks) and .env.local",
            {"FORBIDDEN-FILE"},
            case6,
            expected_paths={"android/app/fake.jks", ".env.local"},
        )

        # Case 7: Secret material + upload reference
        def case7(d: Path) -> None:
            (d / "lib").mkdir(parents=True, exist_ok=True)
            pk = "-----BEGIN " + "PRIVATE KEY-----"
            cs = '"client_' + 'secret": "supersecret123"'
            sa = '"type": "service_' + 'account"'
            up = "/home/antigravity/" + "upload/doc.pdf"
            (d / "lib" / "leak_sec.json").write_text(
                f"{pk}\n{{{cs}, {sa}}}\n// {up}\n", encoding="utf-8"
            )
            _git_commit_all(d, "add secret material and upload ref")

        run_case(
            "SELF-07",
            "Detect private key, client_secret, service_account, upload ref",
            {"PII-SECRET-MATERIAL", "PII-UPLOAD-REF"},
            case7,
        )

        # Case 8: Git-history-only leak (deleted in Commit 2 so working tree is clean)
        def case8(d: Path) -> None:
            (d / "android").mkdir(parents=True, exist_ok=True)
            (d / "lib").mkdir(parents=True, exist_ok=True)
            email = "deleted_leak" + "@" + "gm" + "ail.com"
            (d / "android" / "key.properties").write_text(
                "storeFile=release.jks\n", encoding="utf-8"
            )
            (d / "lib" / "old.dart").write_text(
                f"const oldEmail = '{email}';\n", encoding="utf-8"
            )
            _git_commit_all(d, "commit 1 with leaks")
            res_rm = run_cmd(
                ["git", "rm", "android/key.properties", "lib/old.dart"],
                cwd=d,
                timeout=30,
            )
            if res_rm.returncode != 0:
                raise RuntimeError(f"git rm failed: {res_rm.stderr}")
            _git_commit_all(d, "commit 2 deletes leaks")

        run_case(
            "SELF-08",
            "Detect git-history-only deleted keystore & email leak",
            {"FORBIDDEN-FILE", "PII-EMAIL"},
            case8,
            expected_paths={"android/key.properties", "lib/old.dart"},
            require_clean_wt=True,
        )

        # Case 9: Clean synthetic control repo (MUST pass with 0 findings)
        def case9(d: Path) -> None:
            (d / "lib").mkdir(parents=True, exist_ok=True)
            (d / "test").mkdir(parents=True, exist_ok=True)
            (d / "android" / "app").mkdir(parents=True, exist_ok=True)
            (d / ".github" / "workflows").mkdir(parents=True, exist_ok=True)
            (d / "lib" / "template.dart").write_text(
                "\n".join(
                    [
                        f"const engine = 'Motor Gamma 1.4L MPI {_ENGINE_PREFIX} 1396cc 107 hp';",
                        f"const baselineNote = 'Kia Rio {_ENGINE_PREFIX} 116000 km baseline';",
                        f"const startLabel = 'Kilometraje de {_PARTIDA_WORD}: 116000 km';",
                        f"const milestoneLabel = 'Linea de {_PARTIDA_WORD} 120000 km';",
                        "const accentNote = 'Accent Rojo Señal (red-800 / #C62828), min-100 to max-500, day-365';",
                        "// pl" + "aca: de 2012",
                        "// Pl" + "aca: en 2026 se renueva CITV",
                        "// pl" + "aca: 2012 es el año modelo",
                        "const pl" + "ate = '';",
                        f"const repo = '{_OWNER_HANDLE}/garage';",
                        f"const domain = 'garage.{_OWNER_HANDLE}.com';",
                        f"const appId = 'com.{_OWNER_HANDLE}.garage';",
                    ]
                )
                + "\n",
                encoding="utf-8",
            )
            fake_api_key = "AIza" + "SyDummyPublicFirebaseConfigKey0000000"
            (d / "firebase-applet-config.json").write_text(
                f'{{"apiKey": "{fake_api_key}", "firestoreDatabaseId": "garage-db"}}\n',
                encoding="utf-8",
            )
            (d / "README.md").write_text(
                "Uses AES-256 encryption, SHA-256 checksums, and E2E-001 test naming.\n",
                encoding="utf-8",
            )
            sp_key = "store" + "Password"
            kp_key = "key" + "Password"
            (d / "android" / "app" / "build.gradle.kts").write_text(
                "\n".join(
                    [
                        f'{sp_key} = (keystoreProperties["{sp_key}"] as String?)',
                        f'{kp_key} = checkNotNull(keystoreProperties.getProperty("{kp_key}"))',
                        f'{sp_key} = keystoreProperties.getProperty("{sp_key}") ?: ""',
                        f'{kp_key} = (keystoreProperties["{kp_key}"] ?: System.getenv("ANDROID_KEY_PASSWORD"))',
                    ]
                )
                + "\n",
                encoding="utf-8",
            )
            (d / ".github" / "workflows" / "release-android.yml").write_text(
                "\n".join(
                    [
                        f'{sp_key}="${{{{ secrets.ANDROID_KEYSTORE_PASSWORD }}}}"',
                        f'{kp_key}="$ANDROID_KEY_PASSWORD"',
                        f"printf '{sp_key}=%s\\n' \"$ANDROID_KEYSTORE_PASSWORD\" > android/key.properties",
                        f'printf "{sp_key}=%s\\n{kp_key}=%s\\n" "$ANDROID_KEYSTORE_PASSWORD" "$ANDROID_KEY_PASSWORD"',
                        f"{sp_key} = keystoreProperties['{sp_key}']",
                        f'{kp_key} = System.getenv("ANDROID_KEY_PASSWORD")',
                    ]
                )
                + "\n",
                encoding="utf-8",
            )
            syn_email = "user" + "@" + "example.com"
            syn_vin = "TEST" + "VIN" + "0000000001"
            syn_plate = "TST" + "-007"
            syn_eng = "TEST" + "ENG" + "0000001"
            (d / "test" / "domain_test.dart").write_text(
                "\n".join(
                    [
                        f"const email = '{syn_email}';",
                        f"const vin = '{syn_vin}';",
                        "const pl" + f"ate = '{syn_plate}';",
                        f"const engineSerial = '{syn_eng}';",
                    ]
                )
                + "\n",
                encoding="utf-8",
            )
            _git_commit_all(d, "clean synthetic control commit")

        run_case(
            "SELF-09",
            "Clean synthetic control repo (Kia Rio Spanish copy, Kotlin Gradle lookup, ${{ secrets.* }}) passes with 0 findings",
            set(),
            case9,
            expect_clean=True,
        )

        # Case 10: Non-ASCII deleted keystore in git history (core.quotePath=false)
        def case10(d: Path) -> None:
            (d / "keys").mkdir(parents=True, exist_ok=True)
            non_ascii_jks = d / "keys" / "señal.jks"
            non_ascii_jks.write_bytes(b"FAKEKEYSTORE")
            _git_commit_all(d, "add non-ascii keystore")
            res_rm = run_cmd(
                ["git", "-c", "core.quotePath=false", "rm", "keys/señal.jks"],
                cwd=d,
                timeout=30,
            )
            if res_rm.returncode != 0:
                raise RuntimeError(f"git rm non-ascii failed: {res_rm.stderr}")
            _git_commit_all(d, "remove non-ascii keystore")

        run_case(
            "SELF-10",
            "Detect git-history-only deleted non-ASCII keystore (keys/señal.jks)",
            {"FORBIDDEN-FILE"},
            case10,
            expected_paths={"keys/señal.jks"},
            require_clean_wt=True,
        )

        # Case 11: PII leak inside git commit message (clean working tree)
        def case11(d: Path) -> None:
            (d / "README.md").write_text("# Clean readme\n", encoding="utf-8")
            msg_email = "msgleak" + "@" + "gm" + "ail.com"
            msg_plate = "B2" + "X-" + "456"
            msg_vin = "KN" + ("B" * 10) + "00002"
            _git_commit_all(d, f"fix for {msg_email} {msg_plate} {msg_vin}")

        run_case(
            "SELF-11",
            "Detect PII leak inside git commit message",
            {"PII-EMAIL", "PII-PLATE-PERU", "PII-VIN-KIA"},
            case11,
            expected_paths={"<git-commit-message>"},
            require_clean_wt=True,
        )

        # Case 12: Unquoted storePassword=... & YAML KEYSTORE_PASSWORD literal caught
        def case12(d: Path) -> None:
            (d / ".github" / "workflows").mkdir(parents=True, exist_ok=True)
            sp_key = "store" + "Password"
            yaml_key = "KEYSTORE_" + "PASSWORD"
            fake_pw = "MyHardcoded" + "Pass123"
            (d / ".github" / "workflows" / "bad.yml").write_text(
                f"{sp_key}={fake_pw}\n{yaml_key}: \"{fake_pw}\"\n",
                encoding="utf-8",
            )
            _git_commit_all(d, "add hardcoded keystore passwords")

        run_case(
            "SELF-12",
            "Detect unquoted storePassword=... and YAML KEYSTORE_PASSWORD literals",
            {"PII-SECRET-MATERIAL"},
            case12,
        )

        # Case 13: Hardcoded keystore passwords via single-quoted $, printf literal, or Kotlin Elvis fallback
        def case13(d: Path) -> None:
            (d / "android" / "app").mkdir(parents=True, exist_ok=True)
            (d / ".github" / "workflows").mkdir(parents=True, exist_ok=True)
            sp_key = "store" + "Password"
            dollar_pw = "My$ecret" + "Pass123"
            printf_pw = "MySecret" + "123"
            elvis_pw = "HardcodedFallback" + "123"
            (d / "android" / "app" / "signing.kts").write_text(
                f"{sp_key}='{dollar_pw}'\n",
                encoding="utf-8",
            )
            (d / ".github" / "workflows" / "printf_leak.yml").write_text(
                f"printf '{sp_key}={printf_pw}\\n'\n",
                encoding="utf-8",
            )
            (d / "android" / "app" / "elvis_leak.kts").write_text(
                f'{sp_key} = keystoreProperties.getProperty("{sp_key}") ?: "{elvis_pw}"\n',
                encoding="utf-8",
            )
            (d / "android" / "app" / "elvis_paren_leak.kts").write_text(
                f'{sp_key} = (keystoreProperties["{sp_key}"] ?: "{elvis_pw}")\n',
                encoding="utf-8",
            )
            _git_commit_all(d, "add single-quoted dollar, printf, and Elvis fallback keystore passwords")

        run_case(
            "SELF-13",
            "Detect single-quoted $, printf literal, and Kotlin Elvis fallback keystore passwords",
            {"PII-SECRET-MATERIAL"},
            case13,
            expected_paths={
                "android/app/signing.kts",
                ".github/workflows/printf_leak.yml",
                "android/app/elvis_leak.kts",
                "android/app/elvis_paren_leak.kts",
            },
        )

    total_ms = int((time.monotonic() - t0) * 1000)
    return SuiteReport(
        suite="check_privacy --self-test",
        started_at_utc=started,
        duration_ms=total_ms,
        repo_root="<ephemeral:/tmp>",
        results=results,
        metadata={"self_test_cases": len(results)},
    )


def run_repo_scan(repo_root: Path, *, working_tree_only: bool) -> SuiteReport:
    started = utc_now_iso()
    t0 = time.monotonic()
    results: list[CheckResult] = []
    all_findings: list[PrivacyFinding] = []

    # 1. Working tree scan
    wt_t0 = time.monotonic()
    wt_findings, files_scanned = scan_working_tree(repo_root)
    wt_ms = int((time.monotonic() - wt_t0) * 1000)
    all_findings.extend(wt_findings)
    if wt_findings:
        sample = "; ".join(
            f"{f.rule_id}@{f.path}:{f.line_or_commit}({f.redacted_snippet})"
            for f in wt_findings[:8]
        )
        wt_details = f"{len(wt_findings)} findings across {files_scanned} files: {sample}"
    else:
        wt_details = f"0 findings across {files_scanned} files"
    results.append(
        CheckResult(
            id="PRIV-WT",
            feature_ids=["F-10"],
            name="Working-tree PII, secrets & forbidden files scan",
            status="FAIL" if wt_findings else "PASS",
            duration_ms=wt_ms,
            details=wt_details,
        )
    )

    # 2. Git tracked + full git history scan
    git_meta: dict[str, Any] = {}
    if working_tree_only:
        results.append(
            CheckResult(
                id="PRIV-GIT",
                feature_ids=["F-10"],
                name="Git tracked files & full history (git log --all) scan",
                status="SKIP",
                duration_ms=0,
                details="Skipped via --working-tree-only",
            )
        )
    else:
        gt_t0 = time.monotonic()
        git_findings, git_meta, git_err = scan_git_tracked_and_history(repo_root)
        gt_ms = int((time.monotonic() - gt_t0) * 1000)
        all_findings.extend(git_findings)
        if git_err:
            results.append(
                CheckResult(
                    id="PRIV-GIT",
                    feature_ids=["F-10"],
                    name="Git tracked files & full history (git log --all) scan",
                    status="FAIL",
                    duration_ms=gt_ms,
                    details=git_err,
                )
            )
        elif git_findings:
            sample = "; ".join(
                f"{f.rule_id}@{f.path}:{f.line_or_commit}({f.redacted_snippet})"
                for f in git_findings[:8]
            )
            results.append(
                CheckResult(
                    id="PRIV-GIT",
                    feature_ids=["F-10"],
                    name="Git tracked files & full history (git log --all) scan",
                    status="FAIL",
                    duration_ms=gt_ms,
                    details=(
                        f"{len(git_findings)} findings across "
                        f"{git_meta.get('tracked_files', 0)} tracked files & "
                        f"{git_meta.get('commits_scanned', 0)} commits: {sample}"
                    ),
                )
            )
        else:
            results.append(
                CheckResult(
                    id="PRIV-GIT",
                    feature_ids=["F-10"],
                    name="Git tracked files & full history (git log --all) scan",
                    status="PASS",
                    duration_ms=gt_ms,
                    details=(
                        f"0 findings across {git_meta.get('tracked_files', 0)} tracked files "
                        f"& {git_meta.get('commits_scanned', 0)} commits"
                    ),
                )
            )

    total_ms = int((time.monotonic() - t0) * 1000)
    return SuiteReport(
        suite="check_privacy",
        started_at_utc=started,
        duration_ms=total_ms,
        repo_root=str(repo_root),
        results=results,
        metadata={
            "working_tree_only": working_tree_only,
            "files_scanned": files_scanned,
            "git": git_meta,
            "findings_count": len(all_findings),
            "findings": [asdict(f) for f in all_findings],
        },
    )


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Opaque-box PII, secrets, and forbidden-file scanner (working tree + git history)."
    )
    parser.add_argument(
        "--repo-root",
        default=None,
        help="Path to the garage repository root (default: auto-detected).",
    )
    parser.add_argument(
        "--working-tree-only",
        action="store_true",
        help="Scan working tree only and skip git history checks.",
    )
    parser.add_argument(
        "--self-test",
        action="store_true",
        help="Run the isolated synthetic self-test suite in /tmp and exit.",
    )
    parser.add_argument("--json-out", default=None, help="Optional path for JSON report.")
    parser.add_argument("--md-out", default=None, help="Optional path for Markdown report.")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        if args.self_test:
            report = run_self_test()
        else:
            repo_root = resolve_repo_root(args.repo_root, require_pubspec=False)
            if not repo_root.is_dir():
                print(f"ERROR: Repo root does not exist: {repo_root}", file=sys.stderr)
                return 2
            report = run_repo_scan(repo_root, working_tree_only=args.working_tree_only)
    except Exception as exc:  # noqa: BLE001
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    print(render_markdown(report))
    write_reports(report, args.json_out, args.md_out)
    return 0 if report.overall_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())
