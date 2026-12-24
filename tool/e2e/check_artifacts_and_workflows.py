#!/usr/bin/env python3
"""Opaque-box static structural validator for Garage artifacts and workflows.

Verifies all 7 structural check groups without cloud calls or builds:
1. firestore.rules structural security (F-08, F-10)
2. firebase-blueprint.json <-> firestore.rules alignment (F-08)
3. Firebase config & Flutter data-layer contracts (F-01, F-03, F-04, F-09)
4. Android manifest, keep.xml, Gradle & .gitignore hygiene (F-10, F-37)
5. cloudrun/ Node 22 --no-build packaging & syntax (F-39)
6. GitHub Actions deploy-pages.yml & release-android.yml (F-41, F-42)
7. README.md repository & DNS CNAME guide (F-40)
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from _e2e_common import (  # noqa: E402
    CheckResult,
    SuiteReport,
    is_open_allow_condition,
    load_yaml_file,
    render_markdown,
    resolve_repo_root,
    run_cmd,
    strip_c_style_comments,
    strip_outer_parens,
    strip_string_literals,
    utc_now_iso,
    write_reports,
)
from check_privacy import scan_text_for_pii  # noqa: E402

ANDROID_NS = "http://schemas.android.com/apk/res/android"
TOOLS_NS = "http://schemas.android.com/tools"
CLOUDRUN_MAX_BYTES = 262_144_000  # 250 MiB

_strip_c_style_comments = strip_c_style_comments
_strip_string_literals = strip_string_literals
_strip_outer_parens = strip_outer_parens
_is_open_allow_condition = is_open_allow_condition
_VALID_CEL_ESCAPES = frozenset("\\'\"nrtbfva?`xuU0123")
_RULES_VERBS_PAT = (
    r"(?:read|write|get|list|create|update|delete)"
    r"(?:\s*,\s*(?:read|write|get|list|create|update|delete))*"
)


def _find_invalid_cel_escapes(pattern_body: str) -> list[str]:
    """Return any invalid single-backslash escapes in a non-raw CEL string literal."""
    bad: list[str] = []
    i = 0
    n = len(pattern_body)
    while i < n:
        if pattern_body[i] == "\\":
            if i + 1 >= n:
                bad.append("\\<EOF>")
                break
            nxt = pattern_body[i + 1]
            if nxt not in _VALID_CEL_ESCAPES:
                bad.append(f"\\{nxt}")
            i += 2
            continue
        i += 1
    return bad


def _collapse_shell_continuations(text: str) -> str:
    return re.sub(r"\\\r?\n\s*", " ", text)


def _clean_shell_run(run_text: str) -> str:
    """Strip shell `#` comments (full-line and unquoted inline) and collapse continuations."""
    active_lines: list[str] = []
    for raw_ln in run_text.splitlines():
        stripped = raw_ln.lstrip()
        if not stripped or stripped.startswith("#"):
            continue
        in_single = False
        in_double = False
        escaped = False
        cut_idx = len(raw_ln)
        for idx, ch in enumerate(raw_ln):
            if escaped:
                escaped = False
                continue
            if ch == "\\" and not in_single:
                escaped = True
                continue
            if ch == "'" and not in_double:
                in_single = not in_single
            elif ch == '"' and not in_single:
                in_double = not in_double
            elif ch == "#" and not in_single and not in_double:
                if idx > 0 and raw_ln[idx - 1].isspace():
                    cut_idx = idx
                    break
        cleaned = raw_ln[:cut_idx].rstrip()
        if cleaned.strip():
            active_lines.append(cleaned)
    collapsed = _collapse_shell_continuations("\n".join(active_lines))
    return "\n".join(
        ln for ln in collapsed.splitlines() if ln.strip() and not ln.lstrip().startswith("#")
    )


def _mask_string_literals(source: str) -> str:
    """Replace single/double quoted string interiors with spaces, preserving character offsets."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        if ch in ("'", '"'):
            quote = ch
            out.append(quote)
            i += 1
            while i < n:
                c = source[i]
                if c == "\\" and i + 1 < n:
                    out.append(" ")
                    out.append("\n" if source[i + 1] == "\n" else " ")
                    i += 2
                    continue
                if c == quote:
                    out.append(quote)
                    i += 1
                    break
                out.append("\n" if c == "\n" else " ")
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _split_top_level_dart_args(args_str: str) -> list[str]:
    """Split a Dart argument list on top-level commas (depth 0 across (), [], {}, strings)."""
    parts: list[str] = []
    buf: list[str] = []
    depth_p = 0
    depth_b = 0
    depth_c = 0
    in_single = False
    in_double = False
    i = 0
    n = len(args_str)
    while i < n:
        ch = args_str[i]
        if in_single:
            buf.append(ch)
            if ch == "\\" and i + 1 < n:
                buf.append(args_str[i + 1])
                i += 2
                continue
            if ch == "'":
                in_single = False
            i += 1
            continue
        if in_double:
            buf.append(ch)
            if ch == "\\" and i + 1 < n:
                buf.append(args_str[i + 1])
                i += 2
                continue
            if ch == '"':
                in_double = False
            i += 1
            continue
        if ch == "'":
            in_single = True
            buf.append(ch)
        elif ch == '"':
            in_double = True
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
        elif ch == "," and depth_p == 0 and depth_b == 0 and depth_c == 0:
            seg = "".join(buf).strip()
            if seg:
                parts.append(seg)
            buf = []
        else:
            buf.append(ch)
        i += 1
    tail = "".join(buf).strip()
    if tail:
        parts.append(tail)
    return parts


def _extract_top_level_named_arg(args_str: str, arg_name: str) -> str | None:
    pat = re.compile(rf"^{re.escape(arg_name)}\s*:\s*(.+)$", re.DOTALL)
    for part in _split_top_level_dart_args(args_str):
        m = pat.match(part.strip())
        if m:
            return m.group(1).strip()
    return None


def _extract_brace_block(text: str, open_brace_idx: int) -> tuple[str, int] | None:
    """Extract body inside matching `{ ... }` starting at `open_brace_idx`."""
    if open_brace_idx < 0 or open_brace_idx >= len(text) or text[open_brace_idx] != "{":
        return None
    depth = 0
    i = open_brace_idx
    n = len(text)
    in_single = False
    in_double = False
    while i < n:
        ch = text[i]
        if in_single:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == "'":
                in_single = False
            i += 1
            continue
        if in_double:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == '"':
                in_double = False
            i += 1
            continue
        if ch == "'":
            in_single = True
        elif ch == '"':
            in_double = True
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[open_brace_idx + 1 : i], i + 1
        i += 1
    return None


def _extract_paren_block(text: str, open_paren_idx: int) -> tuple[str, int] | None:
    """Extract argument body inside balanced `( ... )` starting at `open_paren_idx`, respecting strings."""
    if open_paren_idx < 0 or open_paren_idx >= len(text) or text[open_paren_idx] != "(":
        return None
    depth = 0
    i = open_paren_idx
    n = len(text)
    in_single = False
    in_double = False
    while i < n:
        ch = text[i]
        if in_single:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == "'":
                in_single = False
            i += 1
            continue
        if in_double:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == '"':
                in_double = False
            i += 1
            continue
        if ch == "'":
            in_single = True
        elif ch == '"':
            in_double = True
        elif ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return text[open_paren_idx + 1 : i], i + 1
        i += 1
    return None


_MATCH_HDR_RE = re.compile(r"\bmatch\s+((?:[^{};\s]+|\{[^{};\s]+\})+)\s*\{")


def _iter_direct_child_matches(block_body: str) -> list[tuple[str, str]]:
    """Return `(match_path, body)` pairs for direct child `match ... { ... }` blocks."""
    children: list[tuple[str, str]] = []
    pos = 0
    n = len(block_body)
    while pos < n:
        m = _MATCH_HDR_RE.search(block_body, pos)
        if not m:
            break
        brace_idx = m.end() - 1
        extracted = _extract_brace_block(block_body, brace_idx)
        if extracted is None:
            break
        inner_body, end_idx = extracted
        children.append((m.group(1), inner_body))
        pos = end_idx
    return children


def _strip_nested_match_blocks(block_body: str) -> str:
    """Remove nested `match ... { ... }` blocks so only direct statements remain."""
    out: list[str] = []
    pos = 0
    n = len(block_body)
    while pos < n:
        m = _MATCH_HDR_RE.search(block_body, pos)
        if not m:
            out.append(block_body[pos:])
            break
        out.append(block_body[pos : m.start()])
        brace_idx = m.end() - 1
        extracted = _extract_brace_block(block_body, brace_idx)
        if extracted is None:
            break
        _, end_idx = extracted
        pos = end_idx
    return "".join(out)


def _normalize_blueprint_path(raw_path: str) -> str:
    cleaned = "/" + raw_path.strip().strip("/")
    return re.sub(r"\{[A-Za-z0-9_]+\}", "{*}", cleaned)


def _extract_blueprint_entity_name(spec: Any) -> str | None:
    if isinstance(spec, str):
        return spec.rsplit("/", 1)[-1]
    if not isinstance(spec, dict):
        return None
    for key in ("entity", "entityName"):
        val = spec.get(key)
        if isinstance(val, str) and val.strip():
            return val.strip().rsplit("/", 1)[-1]
    schema = spec.get("schema")
    if isinstance(schema, str) and schema.strip():
        return schema.strip().rsplit("/", 1)[-1]
    if isinstance(schema, dict):
        ref = schema.get("$ref") or schema.get("ref") or schema.get("entity")
        if isinstance(ref, str) and ref.strip():
            return ref.strip().rsplit("/", 1)[-1]
    return None


def check_firestore_rules(repo_root: Path) -> tuple[CheckResult, str | None]:
    t0 = time.monotonic()
    rules_path = repo_root / "firestore.rules"
    if not rules_path.is_file():
        return (
            CheckResult(
                id="ART-01",
                feature_ids=["F-08", "F-10"],
                name="firestore.rules structural security checks",
                status="FAIL",
                duration_ms=int((time.monotonic() - t0) * 1000),
                details="Missing firestore.rules at repository root.",
            ),
            None,
        )

    raw = rules_path.read_text(encoding="utf-8", errors="replace")
    errors: list[str] = []

    # Raw-text privacy & admin checks (including comments!)
    pii_findings = scan_text_for_pii(
        raw,
        "firestore.rules",
        rule_ids={"PII-EMAIL", "PII-SECRET-MATERIAL", "PII-UPLOAD-REF"},
    )
    if pii_findings:
        errors.append(
            f"PII/secret literal in firestore.rules ({len(pii_findings)} findings)"
        )
    if re.search(r"\bfunction\s+isAdmin\b", raw):
        errors.append("Forbidden 'function isAdmin' found in firestore.rules")

    code = strip_c_style_comments(raw)
    code_no_strings = strip_string_literals(code)

    # Single rules_version = '2'; as first statement
    rv_matches = list(re.finditer(r"rules_version\s*=\s*['\"]2['\"]\s*;", code))
    if len(rv_matches) != 1:
        errors.append(
            f"Expected exactly 1 `rules_version = '2';`, found {len(rv_matches)}"
        )
    elif not re.match(r"^\s*rules_version\s*=\s*['\"]2['\"]\s*;", code):
        errors.append("`rules_version = '2';` must be the first statement")

    if not re.search(r"\bservice\s+cloud\.firestore\b", code_no_strings):
        errors.append("Missing `service cloud.firestore` declaration")
    if not re.search(r"\bmatch\s+/databases/\{database\}/documents\b", code_no_strings):
        errors.append("Missing `match /databases/{database}/documents` block")

    # Zero open allow rules: bare `allow <verbs>;`, `if (true)`, `if !false`, `if true && true`, `|| true`, etc.
    open_rule_hits: list[str] = []
    for allow_m in re.finditer(
        rf"\ballow\s+({_RULES_VERBS_PAT})(?:\s*:\s*if\s+([^;]+))?\s*;", code_no_strings
    ):
        cond_raw = allow_m.group(2)
        if cond_raw is None:
            open_rule_hits.append(f"bare `allow {allow_m.group(1).strip()};`")
        else:
            cond_s = cond_raw.strip()
            if is_open_allow_condition(cond_s):
                open_rule_hits.append(f"`allow ...: if {cond_s[:60]}`")
    if open_rule_hits:
        errors.append(f"Found forbidden open allow rule(s): {', '.join(open_rule_hits[:4])}")

    # Zero time-gated open rule
    if re.search(r"request\.time\s*<\s*timestamp\.date\b", code_no_strings):
        errors.append("Found forbidden time-gated open rule (`request.time < timestamp.date`)")

    # Zero ternary ? : in non-comment, non-string code
    if re.search(r"\?[^;{}]*:", code_no_strings):
        errors.append("Found forbidden ternary `? :` operator in firestore.rules")

    # Zero invalid single-backslash CEL string escapes inside non-raw .matches('...') / .matches("...")
    bad_escapes: list[str] = []
    for m in re.finditer(r"\.matches\(\s*([rR]?)(['\"])((?:\\.|(?!\2).)*)\2\s*\)", code):
        is_raw_str = bool(m.group(1))
        pattern_body = m.group(3)
        if not is_raw_str:
            inv = _find_invalid_cel_escapes(pattern_body)
            if inv:
                bad_escapes.append(f"{inv[0]} in {pattern_body[:24]}")
    if bad_escapes:
        errors.append(
            f"Invalid CEL string escape(s) in non-raw .matches(): {', '.join(bad_escapes[:5])}"
        )

    # All 9 explicit collection match blocks
    required_matches = [
        ("users", r"\bmatch\s+/?users/\{[A-Za-z0-9_]+\}\s*\{"),
        (
            "vehicles",
            r"\bmatch\s+/?(?:users/\{[A-Za-z0-9_]+\}/)?vehicles/\{[A-Za-z0-9_]+\}\s*\{",
        ),
        (
            "maintenancePlan",
            r"\bmatch\s+/?(?:users/\{[A-Za-z0-9_]+\}/vehicles/\{[A-Za-z0-9_]+\}/)?maintenancePlan/\{[A-Za-z0-9_]+\}\s*\{",
        ),
        (
            "maintenanceRecords",
            r"\bmatch\s+/?(?:users/\{[A-Za-z0-9_]+\}/vehicles/\{[A-Za-z0-9_]+\}/)?maintenanceRecords/\{[A-Za-z0-9_]+\}\s*\{",
        ),
        (
            "odometerLogs",
            r"\bmatch\s+/?(?:users/\{[A-Za-z0-9_]+\}/vehicles/\{[A-Za-z0-9_]+\}/)?odometerLogs/\{[A-Za-z0-9_]+\}\s*\{",
        ),
        (
            "fuelLogs",
            r"\bmatch\s+/?(?:users/\{[A-Za-z0-9_]+\}/vehicles/\{[A-Za-z0-9_]+\}/)?fuelLogs/\{[A-Za-z0-9_]+\}\s*\{",
        ),
        (
            "partCatalog",
            r"\bmatch\s+/?(?:users/\{[A-Za-z0-9_]+\}/vehicles/\{[A-Za-z0-9_]+\}/)?partCatalog/\{[A-Za-z0-9_]+\}\s*\{",
        ),
        (
            "checkItems",
            r"\bmatch\s+/?(?:users/\{[A-Za-z0-9_]+\}/vehicles/\{[A-Za-z0-9_]+\}/)?checkItems/\{[A-Za-z0-9_]+\}\s*\{",
        ),
        (
            "workshops",
            r"\bmatch\s+/?(?:users/\{[A-Za-z0-9_]+\}/vehicles/\{[A-Za-z0-9_]+\}/)?workshops/\{[A-Za-z0-9_]+\}\s*\{",
        ),
    ]
    for col_name, pat in required_matches:
        if not re.search(pat, code_no_strings):
            errors.append(f"Missing explicit match block for collection `{col_name}`")

    # Inspect ALL /users blocks (direct, recursive /users/{uid=**}, and split match /users { match /{uid} }):
    # must grant get and MUST NOT grant read or list (bare or non-false)
    def _inspect_users_allows(
        direct_body: str, *, allow_satisfy_get: bool, label: str
    ) -> bool:
        found_get = False
        for allow_stmt in re.finditer(
            r"\ballow\s+([^:;]+)(?::\s*if\s+([^;]+))?\s*;", direct_body
        ):
            verbs = {v.strip() for v in allow_stmt.group(1).split(",")}
            cond = (
                allow_stmt.group(2).strip()
                if allow_stmt.group(2) is not None
                else None
            )
            is_deny = cond is not None and bool(re.fullmatch(r"\(*\s*false\s*\)*", cond))
            if allow_satisfy_get and "get" in verbs and not is_deny:
                found_get = True
            if "read" in verbs and not is_deny:
                errors.append(
                    f"`{label}` must NOT grant `allow read` (prevents user listing)"
                )
            if "list" in verbs and not is_deny:
                errors.append(f"`{label}` must NOT grant `allow list`")
        return found_get

    users_matches = list(
        re.finditer(r"\bmatch\s+/?users/\{[A-Za-z0-9_]+\}\s*\{", code_no_strings)
    )
    has_users_get = False
    for users_m in users_matches:
        extracted = _extract_brace_block(code_no_strings, users_m.end() - 1)
        if extracted is None:
            errors.append("Unclosed `match /users/{userId}` block")
            continue
        users_body, _ = extracted
        direct_users = _strip_nested_match_blocks(users_body)
        if _inspect_users_allows(
            direct_users, allow_satisfy_get=True, label="/users/{userId}"
        ):
            has_users_get = True

    for users_rec_m in re.finditer(
        r"\bmatch\s+/?users/\{[A-Za-z0-9_]+=\*\*\}\s*\{", code_no_strings
    ):
        extracted = _extract_brace_block(code_no_strings, users_rec_m.end() - 1)
        if extracted is None:
            errors.append("Unclosed `match /users/{userId=**}` block")
            continue
        rec_body, _ = extracted
        _inspect_users_allows(
            _strip_nested_match_blocks(rec_body),
            allow_satisfy_get=False,
            label="/users/{userId=**}",
        )

    for users_split_m in re.finditer(r"\bmatch\s+/?users\s*\{", code_no_strings):
        extracted = _extract_brace_block(code_no_strings, users_split_m.end() - 1)
        if extracted is None:
            errors.append("Unclosed `match /users` block")
            continue
        outer_body, _ = extracted
        _inspect_users_allows(
            _strip_nested_match_blocks(outer_body),
            allow_satisfy_get=False,
            label="/users",
        )
        for child_path, child_body in _iter_direct_child_matches(outer_body):
            if re.fullmatch(r"/?\{[A-Za-z0-9_]+(?:=\*\*)?\}", child_path):
                is_rec = "=**" in child_path
                if _inspect_users_allows(
                    _strip_nested_match_blocks(child_body),
                    allow_satisfy_get=not is_rec,
                    label=f"/users/{child_path.lstrip('/')}",
                ):
                    has_users_get = True

    if users_matches and not has_users_get:
        errors.append("`/users/{userId}` block must grant `allow get`")

    # Immutability & schema/bounds checks
    has_immutability = bool(
        re.search(r"\bareImmutableFieldsUnchanged\b", code_no_strings)
        or (
            re.search(r"resource\.data\.createdAt", code_no_strings)
            and re.search(r"request\.resource\.data\.createdAt", code_no_strings)
        )
    )
    if not has_immutability:
        errors.append("Missing immutability guard (`areImmutableFieldsUnchanged` or `createdAt` check)")
    if ".hasAll(" not in code_no_strings:
        errors.append("Missing `.hasAll(` required-keys validation")
    if ".hasOnly(" not in code_no_strings:
        errors.append("Missing `.hasOnly(` allowed-keys validation")
    if ".size()" not in code_no_strings:
        errors.append("Missing `.size()` length/array bounds checks")

    # >= 9 isValid* functions referenced on create, update, and any permissive write
    validators = sorted(
        set(re.findall(r"\bfunction\s+(isValid[A-Za-z0-9_]+)\s*\(", code_no_strings))
    )
    if len(validators) < 9:
        errors.append(
            f"Expected >= 9 `isValid*` validator functions, found {len(validators)}: {validators}"
        )
    else:
        create_stmts = re.findall(
            r"\ballow\s+[^:;]*\bcreate\b[^:;]*:\s*if\s+([^;]+);", code_no_strings
        )
        update_stmts = re.findall(
            r"\ballow\s+[^:;]*\bupdate\b[^:;]*:\s*if\s+([^;]+);", code_no_strings
        )
        write_stmts = re.findall(
            r"\ballow\s+[^:;]*\bwrite\b[^:;]*:\s*if\s+([^;]+);", code_no_strings
        )
        is_not_false = lambda expr: not bool(re.fullmatch(r"\(*\s*false\s*\)*", expr.strip()))
        permissive_creates = [c.strip() for c in create_stmts if is_not_false(c)]
        permissive_updates = [u.strip() for u in update_stmts if is_not_false(u)]
        permissive_writes = [w.strip() for w in write_stmts if is_not_false(w)]
        create_blob = "\n".join(permissive_creates + permissive_writes)
        update_blob = "\n".join(permissive_updates + permissive_writes)
        used_on_create = [v for v in validators if re.search(rf"\b{re.escape(v)}\s*\(", create_blob)]
        used_on_update = [v for v in validators if re.search(rf"\b{re.escape(v)}\s*\(", update_blob)]
        if len(used_on_create) < 9:
            errors.append(
                f"Expected >= 9 `isValid*` validators referenced on create, found {len(used_on_create)}"
            )
        if len(used_on_update) < 9:
            errors.append(
                f"Expected >= 9 `isValid*` validators referenced on update, found {len(used_on_update)}"
            )
        if any(not re.search(r"\bisValid[A-Za-z0-9_]+\s*\(", c) for c in permissive_creates):
            errors.append("Found permissive `allow create` rule without an `isValid*` validator")
        if any(not re.search(r"\bisValid[A-Za-z0-9_]+\s*\(", u) for u in permissive_updates):
            errors.append("Found permissive `allow update` rule without an `isValid*` validator")
        if any(not re.search(r"\bisValid[A-Za-z0-9_]+\s*\(", w) for w in permissive_writes):
            errors.append("Found permissive `allow write` rule without an `isValid*` validator")

    # Catch-all deny `{anyName=**}` (reject ANY permissive recursive wildcard, prefixed or nested; require top-level deny-all)
    all_rec_wildcards = list(
        re.finditer(
            r"\bmatch\s+[^{};\s]*(?:\{[^{};\s]+\}[^{};\s]*)*\{[A-Za-z0-9_]+=\*\*\}\s*\{",
            code_no_strings,
        )
    )
    for wm in all_rec_wildcards:
        ext = _extract_brace_block(code_no_strings, wm.end() - 1)
        if ext is None:
            errors.append(f"Unclosed `{wm.group(0).strip()}` block")
            continue
        wbody, _ = ext
        for allow_m in re.finditer(
            r"\ballow\s+([^:;]+)(?::\s*if\s+([^;]+))?\s*;", wbody
        ):
            cond = (
                allow_m.group(2).strip()
                if allow_m.group(2) is not None
                else None
            )
            if cond is None or not re.fullmatch(r"\(*\s*false\s*\)*", cond):
                errors.append(
                    f"Forbidden permissive recursive wildcard rule in `{wm.group(0).strip()}`: "
                    f"{allow_m.group(0).strip()[:60]}"
                )

    has_deny_catchall = False
    has_top_level_wildcard = False
    db_match = re.search(
        r"\bmatch\s+/databases/\{database\}/documents\s*\{", code_no_strings
    )
    if db_match is not None:
        db_ext = _extract_brace_block(code_no_strings, db_match.end() - 1)
        if db_ext is not None:
            db_body, _ = db_ext
            for child_path, wbody in _iter_direct_child_matches(db_body):
                if not re.fullmatch(r"/?\{[A-Za-z0-9_]+=\*\*\}", child_path):
                    continue
                has_top_level_wildcard = True
                direct_wbody = _strip_nested_match_blocks(wbody)
                denied_verbs: set[str] = set()
                block_has_permissive = False
                for allow_m in re.finditer(
                    r"\ballow\s+([^:;]+)(?::\s*if\s+([^;]+))?\s*;", direct_wbody
                ):
                    cond = (
                        allow_m.group(2).strip()
                        if allow_m.group(2) is not None
                        else None
                    )
                    if cond is not None and re.fullmatch(r"\(*\s*false\s*\)*", cond):
                        denied_verbs.update(
                            v.strip() for v in allow_m.group(1).split(",")
                        )
                    else:
                        block_has_permissive = True
                denies_read = "read" in denied_verbs or (
                    "get" in denied_verbs and "list" in denied_verbs
                )
                denies_write = "write" in denied_verbs or {
                    "create",
                    "update",
                    "delete",
                }.issubset(denied_verbs)
                if denies_read and denies_write and not block_has_permissive:
                    has_deny_catchall = True

    if not has_top_level_wildcard:
        errors.append(
            "Missing catch-all `match /{document=**} { allow read, write: if false; }`"
        )
    elif not has_deny_catchall:
        errors.append(
            "Catch-all `match /{...=**}` must explicitly deny read and write (`allow read, write: if false;`)"
        )

    dur = int((time.monotonic() - t0) * 1000)
    if errors:
        return (
            CheckResult(
                id="ART-01",
                feature_ids=["F-08", "F-10"],
                name="firestore.rules structural security checks",
                status="FAIL",
                duration_ms=dur,
                details="; ".join(errors),
            ),
            code_no_strings,
        )
    return (
        CheckResult(
            id="ART-01",
            feature_ids=["F-08", "F-10"],
            name="firestore.rules structural security checks",
            status="PASS",
            duration_ms=dur,
            details=f"Valid rules_version 2, 9 collections, {len(validators)} isValid* validators, deny catch-all, 0 anti-patterns",
        ),
        code_no_strings,
    )


def check_blueprint_alignment(repo_root: Path, rules_code: str | None) -> CheckResult:
    t0 = time.monotonic()
    bp_path = repo_root / "firebase-blueprint.json"
    if not bp_path.is_file():
        return CheckResult(
            id="ART-02",
            feature_ids=["F-08"],
            name="firebase-blueprint.json <-> firestore.rules alignment",
            status="FAIL",
            duration_ms=int((time.monotonic() - t0) * 1000),
            details="Missing firebase-blueprint.json at repository root.",
        )

    errors: list[str] = []
    try:
        data = json.loads(bp_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return CheckResult(
            id="ART-02",
            feature_ids=["F-08"],
            name="firebase-blueprint.json <-> firestore.rules alignment",
            status="FAIL",
            duration_ms=int((time.monotonic() - t0) * 1000),
            details=f"Invalid JSON in firebase-blueprint.json: {exc}",
        )

    if not isinstance(data, dict):
        errors.append("Root of firebase-blueprint.json must be a JSON object")
        entities: dict[str, Any] = {}
        firestore_map: dict[str, Any] = {}
    else:
        entities = data.get("entities") if isinstance(data.get("entities"), dict) else {}
        firestore_map = data.get("firestore") if isinstance(data.get("firestore"), dict) else {}
        if not entities:
            errors.append("Missing or empty top-level 'entities' object")
        if not firestore_map:
            errors.append("Missing or empty top-level 'firestore' object")

    required_entities = (
        "UserPreferences",
        "AttachmentRef",
        "Vehicle",
        "MaintenancePlanItem",
        "MaintenancePart",
        "MaintenanceRecord",
        "OdometerLog",
        "FuelLog",
        "SparePartItem",
        "CheckItem",
        "Workshop",
    )
    for ent_name in required_entities:
        ent = entities.get(ent_name)
        if not isinstance(ent, dict):
            errors.append(f"Missing entity '{ent_name}' in blueprint")
            continue
        props = ent.get("properties")
        req = ent.get("required")
        if not isinstance(props, dict) or not props:
            errors.append(f"Entity '{ent_name}' missing non-empty 'properties'")
        if not isinstance(req, list) or not req:
            errors.append(f"Entity '{ent_name}' missing non-empty 'required' list")

    if rules_code is None:
        errors.append("Cannot verify firestore.rules alignment because firestore.rules is missing")

    required_path_to_entity = {
        "/users/{*}": "UserPreferences",
        "/users/{*}/vehicles/{*}": "Vehicle",
        "/users/{*}/vehicles/{*}/maintenancePlan/{*}": "MaintenancePlanItem",
        "/users/{*}/vehicles/{*}/maintenanceRecords/{*}": "MaintenanceRecord",
        "/users/{*}/vehicles/{*}/odometerLogs/{*}": "OdometerLog",
        "/users/{*}/vehicles/{*}/fuelLogs/{*}": "FuelLog",
        "/users/{*}/vehicles/{*}/partCatalog/{*}": "SparePartItem",
        "/users/{*}/vehicles/{*}/checkItems/{*}": "CheckItem",
        "/users/{*}/vehicles/{*}/workshops/{*}": "Workshop",
    }
    declared_norm_paths: set[str] = set()
    for raw_path, spec in firestore_map.items():
        norm_p = _normalize_blueprint_path(raw_path)
        declared_norm_paths.add(norm_p)
        ent_ref = _extract_blueprint_entity_name(spec)
        if not ent_ref:
            errors.append(f"Firestore path '{raw_path}' missing entity/schema reference")
        elif ent_ref not in entities:
            errors.append(
                f"Firestore path '{raw_path}' references undeclared entity '{ent_ref}'"
            )
        elif norm_p in required_path_to_entity and ent_ref != required_path_to_entity[norm_p]:
            errors.append(
                f"Firestore path '{raw_path}' must map to entity '{required_path_to_entity[norm_p]}', got '{ent_ref}'"
            )

        # Verify leaf collection exists in firestore.rules
        segments = [seg for seg in raw_path.strip("/").split("/") if seg]
        if len(segments) >= 2:
            leaf_col = segments[-2]
            if rules_code is not None and not re.search(
                rf"\bmatch\s+/?(?:[A-Za-z0-9_{{/}}]+/)?{re.escape(leaf_col)}/\{{[A-Za-z0-9_]+\}}\s*\{{",
                rules_code,
            ):
                errors.append(
                    f"Blueprint leaf collection '{leaf_col}' has no explicit match in firestore.rules"
                )

    missing_paths = sorted(set(required_path_to_entity.keys()) - declared_norm_paths)
    if missing_paths:
        errors.append(f"Missing required blueprint firestore paths: {missing_paths}")

    dur = int((time.monotonic() - t0) * 1000)
    return CheckResult(
        id="ART-02",
        feature_ids=["F-08"],
        name="firebase-blueprint.json <-> firestore.rules alignment",
        status="FAIL" if errors else "PASS",
        duration_ms=dur,
        details=(
            "; ".join(errors)
            if errors
            else f"All 11 entities and {len(declared_norm_paths)} Firestore paths align with firestore.rules"
        ),
    )


def check_firebase_config_and_data_layer(repo_root: Path) -> CheckResult:
    t0 = time.monotonic()
    errors: list[str] = []
    project_id: str | None = None

    # 1. firebase-applet-config.json
    cfg_path = repo_root / "firebase-applet-config.json"
    if not cfg_path.is_file():
        errors.append("Missing firebase-applet-config.json")
    else:
        try:
            cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
            if not isinstance(cfg, dict):
                errors.append("firebase-applet-config.json must be a JSON object")
            else:
                if cfg.get("firestoreDatabaseId") != "garage-db":
                    errors.append(
                        f"firebase-applet-config.json firestoreDatabaseId must be 'garage-db', got {cfg.get('firestoreDatabaseId')!r}"
                    )
                for req_k in ("projectId", "apiKey", "appId", "authDomain"):
                    val = cfg.get(req_k)
                    if not isinstance(val, str) or not val.strip():
                        errors.append(f"firebase-applet-config.json missing non-empty '{req_k}'")
                if isinstance(cfg.get("projectId"), str) and cfg["projectId"].strip():
                    project_id = cfg["projectId"].strip()
        except (OSError, json.JSONDecodeError) as exc:
            errors.append(f"Invalid firebase-applet-config.json: {exc}")

    # 2. .firebaserc
    rc_path = repo_root / ".firebaserc"
    if not rc_path.is_file():
        errors.append("Missing .firebaserc")
    else:
        try:
            rc = json.loads(rc_path.read_text(encoding="utf-8"))
            rc_default = (
                rc.get("projects", {}).get("default")
                if isinstance(rc, dict) and isinstance(rc.get("projects"), dict)
                else None
            )
            if not isinstance(rc_default, str) or not rc_default.strip():
                errors.append(".firebaserc missing projects.default")
            elif project_id and rc_default.strip() != project_id:
                errors.append(
                    f".firebaserc projects.default ({rc_default}) != firebase-applet-config.json projectId ({project_id})"
                )
        except (OSError, json.JSONDecodeError) as exc:
            errors.append(f"Invalid .firebaserc: {exc}")

    # 3. lib/firebase_options.dart
    fb_opts = repo_root / "lib" / "firebase_options.dart"
    if not fb_opts.is_file():
        errors.append("Missing lib/firebase_options.dart")
    else:
        fb_opts_text = fb_opts.read_text(encoding="utf-8", errors="replace")
        if project_id and project_id not in fb_opts_text:
            errors.append(
                f"lib/firebase_options.dart does not reference projectId '{project_id}'"
            )

    # 4. android/app/google-services.json
    gs_path = repo_root / "android" / "app" / "google-services.json"
    if not gs_path.is_file():
        errors.append("Missing android/app/google-services.json")
    else:
        try:
            gs = json.loads(gs_path.read_text(encoding="utf-8"))
            gs_proj = (
                gs.get("project_info", {}).get("project_id")
                if isinstance(gs, dict) and isinstance(gs.get("project_info"), dict)
                else None
            )
            if not gs_proj:
                errors.append("google-services.json missing project_info.project_id")
            elif project_id and gs_proj != project_id:
                errors.append(
                    f"google-services.json project_id ({gs_proj}) != {project_id}"
                )
            clients = gs.get("client") if isinstance(gs, dict) else None
            pkgs: set[str] = set()
            if isinstance(clients, list):
                for c in clients:
                    if isinstance(c, dict):
                        pkg = (
                            c.get("client_info", {})
                            .get("android_client_info", {})
                            .get("package_name")
                        )
                        if isinstance(pkg, str):
                            pkgs.add(pkg)
            if "com.saavedracbr.garage" not in pkgs:
                errors.append(
                    f"google-services.json missing package_name 'com.saavedracbr.garage' (found: {sorted(pkgs)})"
                )
        except (OSError, json.JSONDecodeError) as exc:
            errors.append(f"Invalid android/app/google-services.json: {exc}")

    # 5. pubspec.yaml positive Flutter 3.50.0 `material_ui` contract check (F-01)
    pubspec_path = repo_root / "pubspec.yaml"
    pubspec_data, pubspec_err = load_yaml_file(pubspec_path)
    if pubspec_err or not isinstance(pubspec_data, dict):
        errors.append(
            f"pubspec.yaml error: {pubspec_err or 'root is not a mapping'}"
        )
    else:
        deps = pubspec_data.get("dependencies")
        if not isinstance(deps, dict) or "material_ui" not in deps:
            errors.append(
                "pubspec.yaml dependencies must include `material_ui` (Flutter 3.50.0 F-01 contract)"
            )

    # 6. Scan lib/**/*.dart contracts
    lib_dir = repo_root / "lib"
    dart_files = sorted(lib_dir.rglob("*.dart")) if lib_dir.is_dir() else []
    if not dart_files:
        errors.append("No Dart source files found under lib/")
    else:
        garage_db_symbols: set[str] = set()
        alias_defs: list[tuple[str, str]] = []
        file_import_prefixes: dict[str, set[str]] = {}
        instance_for_calls: list[tuple[str, str | None, str]] = []
        bare_instance_files: list[str] = []
        dart_html_files: list[str] = []
        flutter_material_files: list[str] = []
        has_material_ui_import = False
        has_firestore_error_info = False

        _const_literal_re = re.compile(
            r"\b(?:static\s+)?(?:const|final)\s+(?:String\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*['\"]garage-db['\"]\s*;"
        )
        _getter_literal_re = re.compile(
            r"\b(?:static\s+)?(?:String\s+)?get\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?:=>\s*['\"]garage-db['\"]\s*;|\{\s*return\s+['\"]garage-db['\"]\s*;\s*\})"
        )
        _alias_expr_re = re.compile(
            r"\b(?:static\s+)?(?:(?:const|final)\s+(?:String\s+)?|(?:String\s+)?get\s+)([A-Za-z_][A-Za-z0-9_]*)\s*(?:=|=>)\s*([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*){0,2})\s*;"
        )
        _alias_block_getter_re = re.compile(
            r"\b(?:static\s+)?(?:String\s+)?get\s+([A-Za-z_][A-Za-z0-9_]*)\s*\{\s*return\s+([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*){0,2})\s*;\s*\}"
        )
        _type_decl_re = re.compile(
            r"\b(?:(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*class\s+([A-Za-z_][A-Za-z0-9_]*)"
            r"|(?:base\s+)?mixin\s+([A-Za-z_][A-Za-z0-9_]*)"
            r"|extension\s+(?!on\b)([A-Za-z_][A-Za-z0-9_]*))[^{;]*\{"
        )

        def _normalize_rhs_ref(rhs: str, prefixes: set[str]) -> str:
            parts = rhs.split(".")
            if len(parts) >= 2 and parts[0] in prefixes:
                return ".".join(parts[1:])
            return rhs

        for df in dart_files:
            rel = df.relative_to(repo_root).as_posix()
            raw = df.read_text(encoding="utf-8", errors="replace")
            code = _strip_c_style_comments(raw)
            code_masked = _mask_string_literals(code)

            prefixes = set(
                re.findall(
                    r"(?:^|[;\s])import\s+['\"][^'\"]+['\"]\s+as\s+([A-Za-z_][A-Za-z0-9_]*)\b",
                    code,
                )
            )
            file_import_prefixes[rel] = prefixes

            # Extract class/mixin/extension spans so `ClassName.constName` resolves accurately
            class_spans: list[tuple[str, int, int]] = []
            scan_pos = 0
            while scan_pos < len(code_masked):
                tm = _type_decl_re.search(code_masked, scan_pos)
                if not tm:
                    break
                cls_name = tm.group(1) or tm.group(2) or tm.group(3)
                ext = _extract_brace_block(code, tm.end() - 1)
                if ext is None:
                    scan_pos = tm.end()
                    continue
                cls_body, end_idx = ext
                class_spans.append((cls_name, tm.start(), end_idx))

                for cm in _const_literal_re.finditer(cls_body):
                    garage_db_symbols.add(f"{cls_name}.{cm.group(1)}")
                for gm in _getter_literal_re.finditer(cls_body):
                    garage_db_symbols.add(f"{cls_name}.{gm.group(1)}")
                for areg in (_alias_expr_re, _alias_block_getter_re):
                    for am in areg.finditer(cls_body):
                        lhs = f"{cls_name}.{am.group(1)}"
                        rhs = _normalize_rhs_ref(am.group(2), prefixes)
                        if "." in rhs:
                            alias_defs.append((lhs, rhs))
                        else:
                            alias_defs.append((lhs, f"{cls_name}.{rhs}"))
                            alias_defs.append((lhs, rhs))
                scan_pos = end_idx

            # Collect top-level constants/getters outside class/mixin/extension spans
            top_chars = list(code)
            for _, s_idx, e_idx in class_spans:
                for idx in range(s_idx, min(e_idx, len(top_chars))):
                    if top_chars[idx] != "\n":
                        top_chars[idx] = " "
            top_level_code = "".join(top_chars)
            for cm in _const_literal_re.finditer(top_level_code):
                garage_db_symbols.add(cm.group(1))
            for gm in _getter_literal_re.finditer(top_level_code):
                garage_db_symbols.add(gm.group(1))
            for areg in (_alias_expr_re, _alias_block_getter_re):
                for am in areg.finditer(top_level_code):
                    alias_defs.append((am.group(1), _normalize_rhs_ref(am.group(2), prefixes)))

            if rel.startswith("lib/data/firestore/") and re.search(
                r"\bclass\s+FirestoreErrorInfo\b", code_masked
            ):
                has_firestore_error_info = True

            # String-aware balanced-parenthesis extraction for EVERY FirebaseFirestore.instanceFor(...)
            for im in re.finditer(r"\bFirebaseFirestore\s*\.\s*instanceFor\s*\(", code_masked):
                extracted = _extract_paren_block(code, im.end() - 1)
                args_str = extracted[0] if extracted is not None else ""
                enclosing_cls: str | None = None
                for cname, s_idx, e_idx in class_spans:
                    if s_idx <= im.start() < e_idx:
                        enclosing_cls = cname
                        break
                instance_for_calls.append((rel, enclosing_cls, args_str))

            if re.search(r"\bFirebaseFirestore\s*\.\s*instance\b(?!For\b)", code_masked):
                bare_instance_files.append(rel)

            if re.search(r"(?:^|[;\s])(?:import|export)\s+['\"]dart:html['\"]", code):
                dart_html_files.append(rel)

            if re.search(
                r"(?:^|[;\s])(?:import|export)\s+['\"]package:flutter/material\.dart['\"]",
                code,
            ):
                flutter_material_files.append(rel)

            if re.search(
                r"(?:^|[;\s])(?:import|export)\s+['\"]package:material_ui/material_ui\.dart['\"]",
                code,
            ):
                has_material_ui_import = True

        # Propagate constant/getter aliases to 'garage-db'
        changed = True
        while changed:
            changed = False
            for lhs, rhs in alias_defs:
                if rhs in garage_db_symbols and lhs not in garage_db_symbols:
                    garage_db_symbols.add(lhs)
                    changed = True

        # Validate EVERY FirebaseFirestore.instanceFor(...) call binds top-level databaseId to 'garage-db'
        invalid_instance_for: list[str] = []
        for rel, enclosing_cls, args_str in instance_for_calls:
            call_ok = False
            db_expr = _extract_top_level_named_arg(args_str, "databaseId")
            if db_expr is not None:
                db_expr = _strip_outer_parens(db_expr)
                if re.fullmatch(r"['\"]garage-db['\"]", db_expr):
                    call_ok = True
                elif re.fullmatch(
                    r"[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*){0,2}", db_expr
                ):
                    prefixes = file_import_prefixes.get(rel, set())
                    norm_ref = _normalize_rhs_ref(db_expr, prefixes)
                    if "." in norm_ref:
                        call_ok = norm_ref in garage_db_symbols
                    else:
                        call_ok = (norm_ref in garage_db_symbols) or (
                            enclosing_cls is not None
                            and f"{enclosing_cls}.{norm_ref}" in garage_db_symbols
                        )
            if not call_ok:
                snippet = re.sub(r"\s+", " ", args_str).strip()[:80]
                invalid_instance_for.append(f"{rel}({snippet})")

        if not instance_for_calls:
            errors.append("Missing `FirebaseFirestore.instanceFor(...)` binding in lib/")
        elif invalid_instance_for:
            errors.append(
                f"Found `FirebaseFirestore.instanceFor(...)` call(s) not binding `databaseId` to `'garage-db'`: {invalid_instance_for}"
            )
        if bare_instance_files:
            errors.append(
                f"Forbidden bare `FirebaseFirestore.instance` in: {bare_instance_files}"
            )
        if not has_firestore_error_info:
            errors.append("Missing `class FirestoreErrorInfo` under lib/data/firestore/")
        if dart_html_files:
            errors.append(f"Forbidden `import 'dart:html'` in: {dart_html_files}")
        if flutter_material_files:
            errors.append(
                f"Forbidden deprecated `import 'package:flutter/material.dart'` in: {flutter_material_files}"
            )
        has_ui_surface = (lib_dir / "main.dart").is_file() or (lib_dir / "ui").is_dir()
        if has_ui_surface and not has_material_ui_import:
            errors.append(
                "Missing `import 'package:material_ui/material_ui.dart'` in lib/ (required by Flutter 3.50.0 F-01 contract)"
            )

    dur = int((time.monotonic() - t0) * 1000)
    return CheckResult(
        id="ART-03",
        feature_ids=["F-01", "F-03", "F-04", "F-09"],
        name="Firebase config & Flutter data-layer contracts",
        status="FAIL" if errors else "PASS",
        duration_ms=dur,
        details=(
            "; ".join(errors)
            if errors
            else f"Configs align on project '{project_id}' & DB 'garage-db'; {len(dart_files)} Dart files verified"
        ),
    )


def check_android_and_gitignore(repo_root: Path) -> CheckResult:
    t0 = time.monotonic()
    errors: list[str] = []

    # 1. AndroidManifest.xml
    manifest_path = repo_root / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest_path.is_file():
        errors.append("Missing android/app/src/main/AndroidManifest.xml")
    else:
        try:
            tree = ET.parse(manifest_path)
            root = tree.getroot()
            name_attr = f"{{{ANDROID_NS}}}name"
            perms = {
                elem.attrib.get(name_attr, "")
                for elem in root.findall("uses-permission")
            }
            for req_perm in (
                "android.permission.POST_NOTIFICATIONS",
                "android.permission.RECEIVE_BOOT_COMPLETED",
            ):
                if req_perm not in perms:
                    errors.append(f"AndroidManifest.xml missing permission {req_perm}")
            for bad_perm in (
                "android.permission.SCHEDULE_EXACT_ALARM",
                "android.permission.USE_EXACT_ALARM",
            ):
                if bad_perm in perms:
                    errors.append(
                        f"AndroidManifest.xml must NOT declare forbidden permission {bad_perm}"
                    )

            app_elem = root.find("application")
            receivers = app_elem.findall("receiver") if app_elem is not None else []
            has_sched_recv = False
            has_boot_recv = False
            has_boot_action = False
            for r in receivers:
                rname = r.attrib.get(name_attr, "")
                if rname.endswith("ScheduledNotificationReceiver"):
                    has_sched_recv = True
                if rname.endswith("ScheduledNotificationBootReceiver"):
                    has_boot_recv = True
                    for ifilter in r.findall("intent-filter"):
                        for act in ifilter.findall("action"):
                            if (
                                act.attrib.get(name_attr, "")
                                == "android.intent.action.BOOT_COMPLETED"
                            ):
                                has_boot_action = True
            if not has_sched_recv:
                errors.append("AndroidManifest.xml missing ScheduledNotificationReceiver")
            if not has_boot_recv:
                errors.append("AndroidManifest.xml missing ScheduledNotificationBootReceiver")
            elif not has_boot_action:
                errors.append(
                    "ScheduledNotificationBootReceiver missing android.intent.action.BOOT_COMPLETED intent-filter"
                )
        except ET.ParseError as exc:
            errors.append(f"Invalid XML in AndroidManifest.xml: {exc}")

    # 2. keep.xml
    keep_path = repo_root / "android" / "app" / "src" / "main" / "res" / "raw" / "keep.xml"
    if not keep_path.is_file():
        errors.append("Missing android/app/src/main/res/raw/keep.xml")
    else:
        try:
            kroot = ET.parse(keep_path).getroot()
            keep_val = kroot.attrib.get(f"{{{TOOLS_NS}}}keep", "")
            if not keep_val or ("@drawable" not in keep_val and "@mipmap" not in keep_val):
                errors.append(
                    "keep.xml must declare tools:keep preserving @drawable or @mipmap resources"
                )
        except ET.ParseError as exc:
            errors.append(f"Invalid XML in keep.xml: {exc}")

    # 3. Gradle build file
    gradle_kts = repo_root / "android" / "app" / "build.gradle.kts"
    gradle_groovy = repo_root / "android" / "app" / "build.gradle"
    gradle_path = gradle_kts if gradle_kts.is_file() else gradle_groovy
    if not gradle_path.is_file():
        errors.append("Missing android/app/build.gradle.kts (or build.gradle)")
    else:
        gtext = _strip_c_style_comments(gradle_path.read_text(encoding="utf-8", errors="replace"))
        if not re.search(
            r'applicationId\s*=?\s*["\']com\.saavedracbr\.garage["\']', gtext
        ):
            errors.append(
                f"{gradle_path.name} missing applicationId 'com.saavedracbr.garage'"
            )
        if not re.search(
            r"(?:isCoreLibraryDesugaringEnabled\s*=\s*true|coreLibraryDesugaringEnabled\s*=?\s*true)",
            gtext,
        ):
            errors.append(f"{gradle_path.name} missing core library desugaring enabled")
        desugar_m = re.search(
            r"desugar_jdk_libs:(\d+)\.(\d+)\.(\d+)", gtext
        )
        if not desugar_m:
            errors.append(f"{gradle_path.name} missing desugar_jdk_libs dependency")
        else:
            ver = tuple(int(desugar_m.group(i)) for i in (1, 2, 3))
            if ver < (2, 1, 4):
                errors.append(
                    f"desugar_jdk_libs version {ver[0]}.{ver[1]}.{ver[2]} must be >= 2.1.4"
                )
        if "key.properties" not in gtext or not re.search(r"\bexists\s*\(\s*\)", gtext):
            errors.append(
                f"{gradle_path.name} must conditionally load key.properties with an exists() guard"
            )

    # 4. .gitignore hygiene
    gi_path = repo_root / ".gitignore"
    if not gi_path.is_file():
        errors.append("Missing .gitignore at repository root")
    else:
        raw_gi_lines = [
            ln.strip()
            for ln in gi_path.read_text(encoding="utf-8", errors="replace").splitlines()
            if ln.strip() and not ln.strip().startswith("#")
        ]
        gi_lines = [ln for ln in raw_gi_lines if not ln.startswith("!")]
        negated_gi_lines = [ln[1:].strip() for ln in raw_gi_lines if ln.startswith("!")]
        required_gi = [
            ("*.jks", r"(?:^|/)\*\.jks$"),
            ("*.keystore", r"(?:^|/)\*\.keystore$"),
            ("*.p12", r"(?:^|/)\*\.p12$"),
            ("key.properties", r"(?:^|/)key\.properties$"),
            (".env", r"(?:^|/)\.env(?:\*|$)"),
            (".agents/", r"(?:^|/)\.agents(?:/\*\*?|/)?$"),
        ]
        for label, pat in required_gi:
            if not any(re.search(pat, ln) for ln in gi_lines):
                errors.append(f".gitignore missing pattern for '{label}'")
            elif any(re.search(pat, neg) for neg in negated_gi_lines):
                errors.append(
                    f".gitignore must NOT negate required ignore pattern '{label}'"
                )

    dur = int((time.monotonic() - t0) * 1000)
    return CheckResult(
        id="ART-04",
        feature_ids=["F-10", "F-37"],
        name="Android manifest, keep.xml, Gradle & .gitignore hygiene",
        status="FAIL" if errors else "PASS",
        duration_ms=dur,
        details=(
            "; ".join(errors)
            if errors
            else "Manifest permissions/receivers, keep.xml, Gradle desugaring/signing & .gitignore valid"
        ),
    )


def _dir_size_bytes(directory: Path) -> int:
    total = 0
    for dirpath, _, filenames in os.walk(directory):
        for fname in filenames:
            try:
                total += (Path(dirpath) / fname).stat().st_size
            except OSError:
                continue
    return total


def check_cloudrun_packaging(repo_root: Path) -> CheckResult:
    t0 = time.monotonic()
    errors: list[str] = []
    cr_dir = repo_root / "cloudrun"

    # Zero Dockerfile* or project.toml in repo root or cloudrun/
    for check_dir in (repo_root, cr_dir):
        if check_dir.is_dir():
            for child in check_dir.iterdir():
                if child.is_file():
                    low_name = child.name.lower()
                    if low_name.startswith("dockerfile"):
                        errors.append(
                            f"Forbidden Dockerfile variant found at {child.relative_to(repo_root)}"
                        )
                    elif low_name == "project.toml":
                        errors.append(
                            f"Forbidden project.toml found at {child.relative_to(repo_root)}"
                        )

    if not cr_dir.is_dir():
        return CheckResult(
            id="ART-05",
            feature_ids=["F-39"],
            name="cloudrun/ Node 22 --no-build packaging & syntax",
            status="FAIL",
            duration_ms=int((time.monotonic() - t0) * 1000),
            details="Missing cloudrun/ directory.",
        )

    # package.json
    pkg_path = cr_dir / "package.json"
    if not pkg_path.is_file():
        errors.append("Missing cloudrun/package.json")
    else:
        try:
            pkg = json.loads(pkg_path.read_text(encoding="utf-8"))
            start_cmd = (
                pkg.get("scripts", {}).get("start")
                if isinstance(pkg, dict) and isinstance(pkg.get("scripts"), dict)
                else None
            )
            if start_cmd != "node server.js":
                errors.append(
                    f"cloudrun/package.json scripts.start must be 'node server.js', got {start_cmd!r}"
                )
            if re.search(r"\bbun\b", json.dumps(pkg), re.IGNORECASE):
                errors.append("cloudrun/package.json must not reference 'bun'")
        except (OSError, json.JSONDecodeError) as exc:
            errors.append(f"Invalid cloudrun/package.json: {exc}")

    # server.js
    srv_path = cr_dir / "server.js"
    if not srv_path.is_file():
        errors.append("Missing cloudrun/server.js")
    else:
        node_res = run_cmd(["node", "--check", str(srv_path)], cwd=repo_root, timeout=30)
        if node_res.returncode != 0:
            errors.append(
                f"`node --check cloudrun/server.js` failed: {node_res.stderr.strip()}"
            )
        srv_text = srv_path.read_text(encoding="utf-8", errors="replace")
        srv_code = _strip_c_style_comments(srv_text, preserve_backticks=True)
        if "process.env.PORT" not in srv_code:
            errors.append("cloudrun/server.js must bind process.env.PORT")
        if (
            "Cross-Origin-Opener-Policy" not in srv_code
            and "cross-origin-opener-policy" not in srv_code.lower()
        ):
            errors.append("cloudrun/server.js missing Cross-Origin-Opener-Policy header")
        if "same-origin-allow-popups" not in srv_code:
            errors.append("cloudrun/server.js missing 'same-origin-allow-popups' COOP value")
        if "index.html" not in srv_code:
            errors.append("cloudrun/server.js missing SPA index.html fallback")

    # .gcloudignore
    gci_path = cr_dir / ".gcloudignore"
    if not gci_path.is_file():
        errors.append("Missing cloudrun/.gcloudignore")
    else:
        gci_lines = [
            ln.strip()
            for ln in gci_path.read_text(encoding="utf-8", errors="replace").splitlines()
        ]
        for ln in gci_lines:
            compact = re.sub(r"\s+", "", ln).lower()
            if compact.startswith("#!include:") and ".gitignore" in compact:
                errors.append(
                    f"cloudrun/.gcloudignore must NOT include .gitignore (found '{ln}')"
                )
            if not ln or ln.startswith("#"):
                continue
            if re.fullmatch(r"(?:\*\*/|\./|/)*public(?:/(?:\*+/?)*)?", ln):
                errors.append(
                    f"cloudrun/.gcloudignore must NOT ignore public/ (found '{ln}')"
                )

    # Size < 250 MiB
    size_bytes = _dir_size_bytes(cr_dir)
    if size_bytes >= CLOUDRUN_MAX_BYTES:
        errors.append(
            f"cloudrun/ directory size ({size_bytes / (1024 * 1024):.1f} MiB) exceeds 250 MiB limit"
        )

    dur = int((time.monotonic() - t0) * 1000)
    return CheckResult(
        id="ART-05",
        feature_ids=["F-39"],
        name="cloudrun/ Node 22 --no-build packaging & syntax",
        status="FAIL" if errors else "PASS",
        duration_ms=dur,
        details=(
            "; ".join(errors)
            if errors
            else f"package.json, server.js (node --check OK), .gcloudignore & size ({size_bytes / (1024 * 1024):.2f} MiB) valid"
        ),
    )


def _collect_workflow_permissions(wf: dict[str, Any]) -> dict[str, str]:
    perms: dict[str, str] = {}
    top = wf.get("permissions")
    if isinstance(top, dict):
        for k, v in top.items():
            perms[str(k)] = str(v)
    jobs = wf.get("jobs")
    if isinstance(jobs, dict):
        for job in jobs.values():
            if isinstance(job, dict) and isinstance(job.get("permissions"), dict):
                for k, v in job["permissions"].items():
                    perms[str(k)] = str(v)
    return perms


def _collect_workflow_steps(wf: dict[str, Any]) -> list[dict[str, Any]]:
    return [st for st, _ in _collect_workflow_steps_with_context(wf)]


def _collect_workflow_steps_with_context(
    wf: dict[str, Any],
) -> list[tuple[dict[str, Any], dict[str, Any]]]:
    steps: list[tuple[dict[str, Any], dict[str, Any]]] = []
    jobs = wf.get("jobs")
    if isinstance(jobs, dict):
        for job in jobs.values():
            if isinstance(job, dict) and isinstance(job.get("steps"), list):
                for st in job["steps"]:
                    if isinstance(st, dict):
                        steps.append((st, job))
    return steps


def _workflow_on_triggers(wf: dict[str, Any]) -> dict[str, Any]:
    raw_on = wf.get("on")
    if isinstance(raw_on, dict):
        return raw_on
    if isinstance(raw_on, list):
        return {str(item): {} for item in raw_on}
    if isinstance(raw_on, str):
        return {raw_on: {}}
    return {}


_BASE_HREF_ROOT_PAT = r"""--base-href(?:\s+|=)(?:"/"|'/'|/(?=\s|$))"""
_NON_GH_TOKEN_SECRET_RE = re.compile(r"\bsecrets\.(?!GITHUB_TOKEN\b)[A-Za-z0-9_]+")


def check_github_workflows(repo_root: Path) -> CheckResult:
    t0 = time.monotonic()
    errors: list[str] = []

    # 1. deploy-pages.yml
    pages_path = repo_root / ".github" / "workflows" / "deploy-pages.yml"
    pages_wf, pages_err = load_yaml_file(pages_path)
    if pages_err or not isinstance(pages_wf, dict):
        errors.append(f"deploy-pages.yml error: {pages_err or 'root is not a mapping'}")
    else:
        triggers = _workflow_on_triggers(pages_wf)
        if "push" not in triggers:
            errors.append("deploy-pages.yml missing 'on.push' trigger")
        else:
            push_cfg = triggers.get("push")
            if isinstance(push_cfg, dict) and isinstance(push_cfg.get("branches"), list):
                branches = [str(b) for b in push_cfg["branches"]]
                if "main" not in branches:
                    errors.append(f"deploy-pages.yml on.push.branches missing 'main' ({branches})")
        if "workflow_dispatch" not in triggers:
            errors.append("deploy-pages.yml missing 'on.workflow_dispatch' trigger")

        perms = _collect_workflow_permissions(pages_wf)
        if perms.get("pages") != "write":
            errors.append("deploy-pages.yml missing permission `pages: write`")
        if perms.get("id-token") != "write":
            errors.append("deploy-pages.yml missing permission `id-token: write`")

        steps = _collect_workflow_steps(pages_wf)
        runs_blob = "\n".join(
            _clean_shell_run(str(st.get("run", ""))) for st in steps if st.get("run")
        )
        uses_list = [str(st.get("uses", "")) for st in steps if st.get("uses")]
        if not re.search(
            rf"flutter\s+build\s+web\b[^\n]*--release[^\n]*{_BASE_HREF_ROOT_PAT}",
            runs_blob,
        ) and not re.search(
            rf"flutter\s+build\s+web\b[^\n]*{_BASE_HREF_ROOT_PAT}[^\n]*--release",
            runs_blob,
        ):
            errors.append(
                'deploy-pages.yml missing `flutter build web --release --base-href "/"` step'
            )
        if "garage.saavedracbr.com" not in runs_blob or "CNAME" not in runs_blob:
            errors.append(
                "deploy-pages.yml missing step creating build/web/CNAME with garage.saavedracbr.com"
            )
        if "index.html" not in runs_blob or "404.html" not in runs_blob:
            errors.append("deploy-pages.yml missing step copying index.html to 404.html")
        if not any(u.startswith("actions/upload-pages-artifact@") for u in uses_list):
            errors.append("deploy-pages.yml missing actions/upload-pages-artifact")
        if not any(u.startswith("actions/deploy-pages@") for u in uses_list):
            errors.append("deploy-pages.yml missing actions/deploy-pages")

    # 2. release-android.yml
    rel_path = repo_root / ".github" / "workflows" / "release-android.yml"
    rel_wf, rel_err = load_yaml_file(rel_path)
    if rel_err or not isinstance(rel_wf, dict):
        errors.append(f"release-android.yml error: {rel_err or 'root is not a mapping'}")
    else:
        triggers = _workflow_on_triggers(rel_wf)
        if "push" not in triggers:
            errors.append("release-android.yml missing 'on.push' trigger")
        else:
            push_cfg = triggers.get("push")
            tags = push_cfg.get("tags") if isinstance(push_cfg, dict) else None
            if not isinstance(tags, list) or not any(str(t).startswith("v") for t in tags):
                errors.append("release-android.yml missing 'on.push.tags' with 'v*' pattern")
        if "workflow_dispatch" not in triggers:
            errors.append("release-android.yml missing 'on.workflow_dispatch' trigger")

        perms = _collect_workflow_permissions(rel_wf)
        if perms.get("contents") != "write":
            errors.append("release-android.yml missing permission `contents: write`")

        steps_with_ctx = _collect_workflow_steps_with_context(rel_wf)
        runs_blob = "\n".join(
            _clean_shell_run(str(st.get("run", "")))
            for st, _ in steps_with_ctx
            if st.get("run")
        )
        uses_list = [str(st.get("uses", "")) for st, _ in steps_with_ctx if st.get("uses")]
        with_blob = json.dumps(
            [st.get("with", {}) for st, _ in steps_with_ctx if st.get("with")],
            default=str,
        )
        raw_rel = rel_path.read_text(encoding="utf-8", errors="replace")

        if not re.search(r"flutter\s+build\s+apk\b[^\n]*--release", runs_blob):
            errors.append("release-android.yml missing `flutter build apk --release` step")
        if "sha256sum" not in runs_blob or (
            ".sha256" not in runs_blob and ".sha256" not in with_blob
        ):
            errors.append("release-android.yml missing .sha256 checksum generation via sha256sum")
        has_release_upload = any(
            u.startswith("softprops/action-gh-release@") for u in uses_list
        ) or ("gh release" in runs_blob)
        if not has_release_upload:
            errors.append(
                "release-android.yml missing GitHub Release upload (softprops/action-gh-release or gh release)"
            )

        # Ensure every keystore/signing step is strictly gated on a non-GITHUB_TOKEN secret
        wf_env = rel_wf.get("env") if isinstance(rel_wf.get("env"), dict) else {}
        for st, job in steps_with_ctx:
            st_run = _clean_shell_run(str(st.get("run", "")))
            if re.search(r"key\.properties|\.jks|base64", st_run, re.IGNORECASE):
                scope_ctx = {
                    "step": st,
                    "job_env": job.get("env") if isinstance(job.get("env"), dict) else {},
                    "job_if": job.get("if"),
                    "workflow_env": wf_env,
                }
                scope_blob = json.dumps(scope_ctx, default=str)
                if not _NON_GH_TOKEN_SECRET_RE.search(scope_blob):
                    errors.append(
                        "release-android.yml keystore/signing step is not gated on non-GITHUB_TOKEN GitHub secrets"
                    )

        # Zero hardcoded keystore passwords or secrets
        pii_findings = scan_text_for_pii(
            raw_rel,
            ".github/workflows/release-android.yml",
            rule_ids={"PII-SECRET-MATERIAL", "PII-EMAIL"},
        )
        if pii_findings:
            errors.append(
                f"release-android.yml contains forbidden secret/PII material ({len(pii_findings)} findings)"
            )

    dur = int((time.monotonic() - t0) * 1000)
    return CheckResult(
        id="ART-06",
        feature_ids=["F-41", "F-42"],
        name="GitHub Actions workflows (deploy-pages.yml & release-android.yml)",
        status="FAIL" if errors else "PASS",
        duration_ms=dur,
        details=(
            "; ".join(errors)
            if errors
            else "deploy-pages.yml and release-android.yml parsed & verified via YAML loader"
        ),
    )


def check_readme_dns_guide(repo_root: Path) -> CheckResult:
    t0 = time.monotonic()
    readme_path = repo_root / "README.md"
    if not readme_path.is_file():
        return CheckResult(
            id="ART-07",
            feature_ids=["F-40"],
            name="README.md repository & DNS CNAME documentation",
            status="FAIL",
            duration_ms=int((time.monotonic() - t0) * 1000),
            details="Missing README.md at repository root.",
        )

    text = readme_path.read_text(encoding="utf-8", errors="replace")
    required_markers = (
        "saavedracbr/garage",
        "garage.saavedracbr.com",
        "CNAME",
        "saavedracbr.github.io",
    )
    missing = [m for m in required_markers if m not in text]
    dur = int((time.monotonic() - t0) * 1000)
    return CheckResult(
        id="ART-07",
        feature_ids=["F-40"],
        name="README.md repository & DNS CNAME documentation",
        status="FAIL" if missing else "PASS",
        duration_ms=dur,
        details=(
            f"README.md missing required references: {missing}"
            if missing
            else "README.md documents saavedracbr/garage, garage.saavedracbr.com, CNAME & saavedracbr.github.io"
        ),
    )


def check_storage_artifacts(repo_root: Path) -> CheckResult:
    t0 = time.monotonic()
    errors: list[str] = []

    sr_path = repo_root / "storage.rules"
    if not sr_path.is_file():
        errors.append("Missing storage.rules at repository root")
    else:
        raw_sr = sr_path.read_text(encoding="utf-8", errors="replace")
        pii = scan_text_for_pii(
            raw_sr,
            "storage.rules",
            rule_ids={"PII-EMAIL", "PII-SECRET-MATERIAL", "PII-UPLOAD-REF"},
        )
        if pii:
            errors.append(f"PII/secret literal in storage.rules ({len(pii)} findings)")
        code_sr = strip_c_style_comments(raw_sr)
        no_str_sr = strip_string_literals(code_sr)
        if not re.match(r"^\s*rules_version\s*=\s*['\"]2['\"]\s*;", code_sr):
            errors.append("storage.rules must begin with rules_version = '2';")
        if "service firebase.storage" not in no_str_sr:
            errors.append("storage.rules missing `service firebase.storage`")
        if (
            "match /users/{userId}/vehicles/{vehicleId}/attachments/{attachmentFile}"
            not in no_str_sr
        ):
            errors.append("storage.rules missing owner-scoped attachments match block")
        if "allow delete:" not in no_str_sr:
            errors.append("storage.rules must separate `allow delete:` from create/update")
        if "10 * 1024 * 1024" not in no_str_sr:
            errors.append("storage.rules missing 10 MB size cap")
        if "image/(jpeg|png|webp)|application/pdf" not in raw_sr:
            errors.append("storage.rules missing MIME whitelist")
        if not re.search(
            r"match\s+/\{allPaths=\*\*\}\s*\{\s*allow\s+read\s*,\s*write\s*:\s*if\s+false\s*;\s*\}",
            no_str_sr,
        ):
            errors.append("storage.rules missing catch-all deny `match /{allPaths=**}`")
        for allow_m in re.finditer(
            rf"\ballow\s+({_RULES_VERBS_PAT})(?:\s*:\s*if\s+([^;]+))?\s*;", no_str_sr
        ):
            cond_raw = allow_m.group(2)
            if cond_raw is None or is_open_allow_condition(cond_raw.strip()):
                errors.append("storage.rules contains forbidden open allow rule")
                break

    cors_path = repo_root / "storage-cors.json"
    if not cors_path.is_file():
        errors.append("Missing storage-cors.json at repository root")
    else:
        try:
            cors_data = json.loads(cors_path.read_text(encoding="utf-8"))
            if not isinstance(cors_data, list) or not cors_data:
                errors.append("storage-cors.json must be a non-empty JSON list")
            else:
                cors_ok = any(
                    isinstance(entry, dict)
                    and "https://garage.saavedracbr.com"
                    in {str(o) for o in entry.get("origin", [])}
                    and {"GET", "PUT", "POST", "DELETE"}.issubset(
                        {str(m).upper() for m in entry.get("method", [])}
                    )
                    for entry in cors_data
                )
                if not cors_ok:
                    errors.append(
                        "storage-cors.json missing https://garage.saavedracbr.com origin with GET/PUT/POST/DELETE"
                    )
        except (OSError, json.JSONDecodeError) as exc:
            errors.append(f"Invalid storage-cors.json: {exc}")

    dur = int((time.monotonic() - t0) * 1000)
    return CheckResult(
        id="ART-08",
        feature_ids=["F-08", "F-10"],
        name="Cloud Storage rules & CORS configuration",
        status="FAIL" if errors else "PASS",
        duration_ms=dur,
        details=(
            "; ".join(errors)
            if errors
            else "storage.rules (rules_version 2, owner-only, 10 MB, MIME whitelist, deny catch-all, 0 PII) & storage-cors.json valid"
        ),
    )


def run_all_checks(repo_root: Path) -> SuiteReport:
    started = utc_now_iso()
    t0 = time.monotonic()
    results: list[CheckResult] = []

    res_rules, rules_code = check_firestore_rules(repo_root)
    results.append(res_rules)
    results.append(check_blueprint_alignment(repo_root, rules_code))
    results.append(check_firebase_config_and_data_layer(repo_root))
    results.append(check_android_and_gitignore(repo_root))
    results.append(check_cloudrun_packaging(repo_root))
    results.append(check_github_workflows(repo_root))
    results.append(check_readme_dns_guide(repo_root))
    results.append(check_storage_artifacts(repo_root))

    return SuiteReport(
        suite="check_artifacts_and_workflows",
        started_at_utc=started,
        duration_ms=int((time.monotonic() - t0) * 1000),
        repo_root=str(repo_root),
        results=results,
    )


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Static structural validator for firestore.rules, blueprint, Firebase config, Android, cloudrun/, workflows, and README."
    )
    parser.add_argument(
        "--repo-root",
        default=None,
        help="Path to the garage repository root (default: auto-detected).",
    )
    parser.add_argument("--json-out", default=None, help="Optional path for JSON report.")
    parser.add_argument("--md-out", default=None, help="Optional path for Markdown report.")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        repo_root = resolve_repo_root(args.repo_root, require_pubspec=False)
        if not repo_root.is_dir():
            print(f"ERROR: Repo root does not exist: {repo_root}", file=sys.stderr)
            return 2
        report = run_all_checks(repo_root)
    except Exception as exc:  # noqa: BLE001
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    print(render_markdown(report))
    write_reports(report, args.json_out, args.md_out)
    return 0 if report.overall_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())
