"""Shared primitives for Garage opaque-box E2E CLI harnesses.

Provides structured check/report dataclasses, JSON + Markdown formatters,
PII-safe redaction, timeout-guarded subprocess execution (never shell=True),
and YAML loading with automatic /usr/bin/python3 PyYAML bridge and YAML 1.1
`on:` normalization.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import time
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Literal, Sequence

CheckStatus = Literal["PASS", "FAIL", "SKIP", "WARN"]


@dataclass
class CheckResult:
    id: str
    feature_ids: list[str]
    name: str
    status: CheckStatus
    duration_ms: int
    details: str
    command: str | None = None


@dataclass
class SuiteReport:
    suite: str
    started_at_utc: str
    duration_ms: int
    repo_root: str
    results: list[CheckResult]
    metadata: dict[str, Any] = field(default_factory=dict)

    @property
    def overall_pass(self) -> bool:
        return len(self.results) > 0 and all(r.status != "FAIL" for r in self.results)

    def counts_by_status(self) -> dict[str, int]:
        counts = {"PASS": 0, "FAIL": 0, "WARN": 0, "SKIP": 0}
        for r in self.results:
            counts[r.status] = counts.get(r.status, 0) + 1
        return counts

    def to_dict(self) -> dict[str, Any]:
        return {
            "suite": self.suite,
            "started_at_utc": self.started_at_utc,
            "duration_ms": self.duration_ms,
            "repo_root": self.repo_root,
            "overall_pass": self.overall_pass,
            "counts": self.counts_by_status(),
            "metadata": self.metadata,
            "results": [asdict(r) for r in self.results],
        }


@dataclass
class CmdResult:
    returncode: int
    stdout: str
    stderr: str
    duration_ms: int
    timed_out: bool


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def resolve_repo_root(arg: str | None = None, *, require_pubspec: bool = True) -> Path:
    root = Path(arg).expanduser().resolve() if arg else Path(__file__).resolve().parents[2]
    if require_pubspec and not (root / "pubspec.yaml").is_file():
        raise ValueError(
            f"Resolved repository root '{root}' does not contain pubspec.yaml."
        )
    return root


def _decode_stream(data: str | bytes | None) -> str:
    if data is None:
        return ""
    if isinstance(data, bytes):
        return data.decode("utf-8", errors="replace")
    return data


def run_cmd(
    cmd: Sequence[str],
    cwd: Path | str | None = None,
    timeout: int = 300,
    env: dict[str, str] | None = None,
) -> CmdResult:
    if isinstance(cmd, (str, bytes)):
        raise TypeError("run_cmd requires a sequence of string arguments, never a shell string.")
    cmd_list = [str(part) for part in cmd]
    if not cmd_list:
        raise ValueError("run_cmd requires a non-empty command list.")

    merged_env: dict[str, str] | None = None
    if env is not None:
        merged_env = os.environ.copy()
        merged_env.update(env)

    start = time.monotonic()
    try:
        proc = subprocess.run(
            cmd_list,
            cwd=str(cwd) if cwd is not None else None,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
            env=merged_env,
            shell=False,
        )
        duration_ms = int((time.monotonic() - start) * 1000)
        return CmdResult(
            returncode=proc.returncode,
            stdout=proc.stdout or "",
            stderr=proc.stderr or "",
            duration_ms=duration_ms,
            timed_out=False,
        )
    except subprocess.TimeoutExpired as exc:
        duration_ms = int((time.monotonic() - start) * 1000)
        return CmdResult(
            returncode=124,
            stdout=_decode_stream(exc.stdout),
            stderr=_decode_stream(exc.stderr) + f"\n[TIMEOUT after {timeout}s]",
            duration_ms=duration_ms,
            timed_out=True,
        )
    except FileNotFoundError as exc:
        duration_ms = int((time.monotonic() - start) * 1000)
        return CmdResult(
            returncode=127,
            stdout="",
            stderr=f"Executable not found: {cmd_list[0]} ({exc})",
            duration_ms=duration_ms,
            timed_out=False,
        )


def redact_value(value: str) -> str:
    """Safely mask potentially sensitive strings without leaking middle characters."""
    cleaned = re.sub(r"\s+", " ", value).strip()
    if len(cleaned) > 6:
        redacted = f"{cleaned[:2]}***{cleaned[-2:]}"
    else:
        redacted = "***"
    return redacted[:24]


def _escape_md_cell(text: str) -> str:
    collapsed = re.sub(r"\s+", " ", text).strip()
    return collapsed.replace("|", "\\|")


def _format_duration(ms: int) -> str:
    if ms < 1000:
        return f"{ms}ms"
    return f"{ms / 1000:.2f}s"


def render_markdown(report: SuiteReport) -> str:
    verdict = "PASS" if report.overall_pass else "FAIL"
    counts = report.counts_by_status()
    lines = [
        f"# E2E Suite Report — {report.suite}",
        "",
        f"- **Status:** `{verdict}`",
        f"- **Started (UTC):** `{report.started_at_utc}`",
        f"- **Duration:** `{_format_duration(report.duration_ms)}`",
        f"- **Repo Root:** `{report.repo_root}`",
        (
            f"- **Counts:** PASS={counts['PASS']} | FAIL={counts['FAIL']} | "
            f"WARN={counts['WARN']} | SKIP={counts['SKIP']} (Total={len(report.results)})"
        ),
        "",
        "| ID | Features | Check | Status | Time | Details |",
        "|---|---|---|---|---|---|",
    ]
    for r in report.results:
        feats = ", ".join(r.feature_ids) if r.feature_ids else "—"
        lines.append(
            f"| `{_escape_md_cell(r.id)}` | {_escape_md_cell(feats)} | "
            f"{_escape_md_cell(r.name)} | **{r.status}** | "
            f"{_format_duration(r.duration_ms)} | {_escape_md_cell(r.details)} |"
        )
    lines.append("")
    return "\n".join(lines)


def write_reports(
    report: SuiteReport,
    json_out: Path | str | None = None,
    md_out: Path | str | None = None,
) -> None:
    if json_out is not None:
        json_path = Path(json_out)
        json_path.parent.mkdir(parents=True, exist_ok=True)
        json_path.write_text(
            json.dumps(report.to_dict(), indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )
    if md_out is not None:
        md_path = Path(md_out)
        md_path.parent.mkdir(parents=True, exist_ok=True)
        md_path.write_text(render_markdown(report), encoding="utf-8")


def strip_c_style_comments(source: str, *, preserve_backticks: bool = False) -> str:
    """Strip // and /* */ comments while preserving single/double (and optional backtick) literals."""
    out: list[str] = []
    i = 0
    n = len(source)
    in_single = False
    in_double = False
    in_backtick = False
    while i < n:
        ch = source[i]
        nxt = source[i + 1] if i + 1 < n else ""
        if in_single:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(nxt)
                i += 2
                continue
            if ch == "'":
                in_single = False
            i += 1
            continue
        if in_double:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(nxt)
                i += 2
                continue
            if ch == '"':
                in_double = False
            i += 1
            continue
        if in_backtick:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(nxt)
                i += 2
                continue
            if ch == "`":
                in_backtick = False
            i += 1
            continue
        if ch == "'":
            in_single = True
            out.append(ch)
            i += 1
            continue
        if ch == '"':
            in_double = True
            out.append(ch)
            i += 1
            continue
        if preserve_backticks and ch == "`":
            in_backtick = True
            out.append(ch)
            i += 1
            continue
        if ch == "/" and nxt == "/":
            i += 2
            while i < n and source[i] != "\n":
                i += 1
            continue
        if ch == "/" and nxt == "*":
            i += 2
            while i + 1 < n and not (source[i] == "*" and source[i + 1] == "/"):
                if source[i] == "\n":
                    out.append("\n")
                i += 1
            i += 2
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def strip_string_literals(source: str) -> str:
    """Replace single/double quoted string contents with empty quotes."""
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
                    i += 2
                    continue
                if c == quote:
                    out.append(quote)
                    i += 1
                    break
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def strip_outer_parens(expr: str) -> str:
    """Strip matching balanced outer parentheses around `expr`."""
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


_strip_outer_parens = strip_outer_parens
_TAUT_ATOM_PAT = r"\(*\s*(?:true|!\s*\(*\s*false\s*\)*)\s*\)*"
_RE_OPEN_TAUTOLOGY = re.compile(
    rf"(?:^|\|\|)\s*{_TAUT_ATOM_PAT}(?:\s*&&\s*{_TAUT_ATOM_PAT})*\s*(?:$|\|\|)"
)


def is_open_allow_condition(cond_s: str) -> bool:
    """Return True if a Firestore rules `allow ...: if <cond>` condition is tautologically open."""
    unwrapped = strip_outer_parens(cond_s)
    return bool(_RE_OPEN_TAUTOLOGY.search(unwrapped))


def _normalize_yaml_data(data: Any, *, is_top_level: bool = False) -> Any:
    if isinstance(data, dict):
        normalized: dict[str, Any] = {}
        has_explicit_on = "on" in data
        for key, val in data.items():
            if is_top_level and not has_explicit_on and (key is True or key == "true"):
                norm_key = "on"
            elif isinstance(key, bool):
                norm_key = "true" if key else "false"
            else:
                norm_key = str(key)
            normalized[norm_key] = _normalize_yaml_data(val, is_top_level=False)
        return normalized
    if isinstance(data, list):
        return [_normalize_yaml_data(item, is_top_level=False) for item in data]
    return data


def _strip_yaml_comment(line: str) -> str:
    in_single = False
    in_double = False
    escaped = False
    for idx, ch in enumerate(line):
        if escaped:
            escaped = False
            continue
        if ch == "\\" and in_double:
            escaped = True
            continue
        if ch == "'" and not in_double:
            in_single = not in_single
        elif ch == '"' and not in_single:
            in_double = not in_double
        elif ch == "#" and not in_single and not in_double:
            if idx == 0 or line[idx - 1].isspace():
                return line[:idx].rstrip()
    return line.rstrip()


def _has_unquoted_mapping_colon(text: str) -> bool:
    """Return True if an unquoted plain scalar contains a mapping colon (`: ` or trailing `:`)."""
    in_single = False
    in_double = False
    escaped = False
    n = len(text)
    for idx, ch in enumerate(text):
        if escaped:
            escaped = False
            continue
        if ch == "\\" and in_double:
            escaped = True
            continue
        if ch == "'" and not in_double:
            in_single = not in_single
        elif ch == '"' and not in_single:
            in_double = not in_double
        elif ch == ":" and not in_single and not in_double:
            if idx + 1 == n or text[idx + 1].isspace():
                return True
    return False


def _split_flow_items(inner: str) -> list[str]:
    """Split comma-separated items inside a YAML flow sequence/mapping, validating balance."""
    items: list[str] = []
    buf: list[str] = []
    depth_sq = 0
    depth_cu = 0
    in_single = False
    in_double = False
    escaped = False
    for ch in inner:
        if escaped:
            buf.append(ch)
            escaped = False
            continue
        if ch == "\\" and in_double:
            buf.append(ch)
            escaped = True
            continue
        if ch == "'" and not in_double:
            in_single = not in_single
            buf.append(ch)
            continue
        if ch == '"' and not in_single:
            in_double = not in_double
            buf.append(ch)
            continue
        if not in_single and not in_double:
            if ch == "[":
                depth_sq += 1
            elif ch == "]":
                depth_sq -= 1
                if depth_sq < 0:
                    raise ValueError(f"Unmatched ']' in YAML flow value: {inner}")
            elif ch == "{":
                depth_cu += 1
            elif ch == "}":
                depth_cu -= 1
                if depth_cu < 0:
                    raise ValueError(f"Unmatched '}}' in YAML flow value: {inner}")
            elif ch == "," and depth_sq == 0 and depth_cu == 0:
                items.append("".join(buf).strip())
                buf = []
                continue
        buf.append(ch)
    if in_single or in_double:
        raise ValueError(f"Unclosed quote in YAML flow value: {inner}")
    if depth_sq != 0 or depth_cu != 0:
        raise ValueError(f"Unbalanced brackets in YAML flow value: {inner}")
    tail = "".join(buf).strip()
    if tail:
        items.append(tail)
    return items


def _parse_yaml_scalar(raw: str) -> Any:
    val = raw.strip()
    if val == "":
        return ""
    if val.startswith('"'):
        chars: list[str] = []
        i = 1
        n = len(val)
        closed = False
        while i < n:
            ch = val[i]
            if ch == "\\":
                if i + 1 >= n:
                    raise ValueError(f"Unclosed double-quoted YAML scalar: {val}")
                nxt = val[i + 1]
                if nxt == "n":
                    chars.append("\n")
                elif nxt == "r":
                    chars.append("\r")
                elif nxt == "t":
                    chars.append("\t")
                elif nxt in ('"', "\\", "/"):
                    chars.append(nxt)
                else:
                    chars.append("\\")
                    chars.append(nxt)
                i += 2
                continue
            if ch == '"':
                closed = True
                i += 1
                break
            chars.append(ch)
            i += 1
        if not closed or i != n:
            raise ValueError(f"Malformed double-quoted YAML scalar: {val}")
        return "".join(chars)
    if val.startswith("'"):
        chars = []
        i = 1
        n = len(val)
        closed = False
        while i < n:
            ch = val[i]
            if ch == "'":
                if i + 1 < n and val[i + 1] == "'":
                    chars.append("'")
                    i += 2
                    continue
                closed = True
                i += 1
                break
            chars.append(ch)
            i += 1
        if not closed or i != n:
            raise ValueError(f"Malformed single-quoted YAML scalar: {val}")
        return "".join(chars)
    if val.startswith("["):
        if not val.endswith("]"):
            raise ValueError(f"Unclosed flow sequence in YAML: {val}")
        inner = val[1:-1].strip()
        if not inner:
            return []
        return [_parse_yaml_scalar(part) for part in _split_flow_items(inner)]
    if val.startswith("{"):
        if not val.endswith("}"):
            raise ValueError(f"Unclosed flow mapping in YAML: {val}")
        inner = val[1:-1].strip()
        if not inner:
            return {}
        out: dict[str, Any] = {}
        for part in _split_flow_items(inner):
            kv = _split_yaml_kv(part)
            if kv is None:
                if ":" in part:
                    k_raw, v_raw = part.split(":", 1)
                    kv = (k_raw.strip().strip("'\""), v_raw.strip())
                else:
                    raise ValueError(f"Invalid entry in YAML flow mapping: {part}")
            k, v = kv
            out[k] = _parse_yaml_scalar(v)
        return out
    if _has_unquoted_mapping_colon(val):
        raise ValueError(f"Unexpected nested colon in unquoted YAML scalar: {val}")
    low = val.lower()
    if low == "true":
        return True
    if low == "false":
        return False
    if low in ("null", "~"):
        return None
    if re.fullmatch(r"-?\d+", val):
        return int(val)
    return val


def _split_yaml_kv(text: str) -> tuple[str, str] | None:
    in_single = False
    in_double = False
    escaped = False
    for idx, ch in enumerate(text):
        if escaped:
            escaped = False
            continue
        if ch == "\\" and in_double:
            escaped = True
            continue
        if ch == "'" and not in_double:
            in_single = not in_single
        elif ch == '"' and not in_single:
            in_double = not in_double
        elif ch == ":" and not in_single and not in_double:
            if idx + 1 == len(text) or text[idx + 1].isspace():
                return text[:idx].strip().strip("'\""), text[idx + 1 :].strip()
    return None


def _is_block_scalar_indicator(val_str: str) -> bool:
    return bool(re.fullmatch(r"[|>](?:[+-]?\d?|\d[+-]?)", val_str))


def _fallback_parse_yaml(text: str) -> tuple[dict[str, Any] | list[Any] | None, str | None]:
    """Indentation-aware stdlib YAML subset parser used only when PyYAML is unavailable."""
    raw_lines = text.splitlines()
    n_lines = len(raw_lines)

    def next_structural(pos: int) -> tuple[int, int, str, int] | None:
        while pos < n_lines:
            raw = raw_lines[pos]
            line_no = pos + 1
            if not raw.strip():
                pos += 1
                continue
            leading = raw[: len(raw) - len(raw.lstrip(" \t"))]
            if "\t" in leading:
                raise ValueError(f"YAML tab indentation error at line {line_no}")
            indent = len(leading)
            stripped = _strip_yaml_comment(raw[indent:])
            if not stripped or stripped in ("---", "..."):
                pos += 1
                continue
            return pos, indent, stripped, line_no
        return None

    def read_block_scalar(pos: int, parent_indent: int, indicator: str) -> tuple[str, int]:
        """Read a literal/folded block scalar preserving `#` comments and terminating on dedent."""
        block_indent: int | None = None
        collected: list[str] = []
        pending_blanks: list[str] = []
        while pos < n_lines:
            raw = raw_lines[pos]
            line_no = pos + 1
            if not raw.strip():
                if block_indent is not None:
                    pending_blanks.append("")
                pos += 1
                continue
            leading = raw[: len(raw) - len(raw.lstrip(" \t"))]
            if block_indent is None:
                if "\t" in leading:
                    raise ValueError(f"YAML tab indentation error at line {line_no}")
                line_indent = len(leading)
                if line_indent <= parent_indent:
                    break
                block_indent = line_indent
            else:
                prefix = raw[: min(len(raw), block_indent)]
                if "\t" in prefix:
                    raise ValueError(f"YAML tab indentation error at line {line_no}")
                line_indent = len(raw) - len(raw.lstrip(" "))
                if line_indent < block_indent:
                    break
            if pending_blanks:
                collected.extend(pending_blanks)
                pending_blanks = []
            collected.append(raw[block_indent:])
            pos += 1

        if indicator.startswith(">"):
            out_parts: list[str] = []
            for ln in collected:
                if ln == "":
                    out_parts.append("\n")
                else:
                    if out_parts and out_parts[-1] != "\n":
                        out_parts.append(" ")
                    out_parts.append(ln)
            return "".join(out_parts), pos
        return "\n".join(collected), pos

    def parse_block(pos: int, base_indent: int) -> tuple[Any, int]:
        first = next_structural(pos)
        if first is None:
            return None, n_lines
        pos, _, first_content, _ = first
        is_list = first_content.startswith("- ") or first_content == "-"
        if is_list:
            items: list[Any] = []
            while True:
                cur = next_structural(pos)
                if cur is None:
                    pos = n_lines
                    break
                cur_pos, ind, content, lno = cur
                if ind < base_indent:
                    pos = cur_pos
                    break
                if ind > base_indent:
                    raise ValueError(f"Unexpected indentation at line {lno}")
                if not (content.startswith("- ") or content == "-"):
                    pos = cur_pos
                    break
                after_dash = content[1:]
                rest = after_dash.lstrip(" ")
                item_key_indent = ind + (len(content) - len(rest)) if rest else ind + 2
                pos = cur_pos + 1
                if not rest:
                    nxt = next_structural(pos)
                    if nxt is not None and nxt[1] > ind:
                        child, pos = parse_block(nxt[0], nxt[1])
                        items.append(child)
                    else:
                        items.append(None)
                    continue
                kv = _split_yaml_kv(rest)
                if kv is not None:
                    key, val_str = kv
                    entry: dict[str, Any] = {}
                    if _is_block_scalar_indicator(val_str):
                        block_val, pos = read_block_scalar(pos, item_key_indent, val_str)
                        entry[key] = block_val
                    elif val_str == "":
                        nxt = next_structural(pos)
                        if nxt is not None and (
                            nxt[1] > item_key_indent
                            or (
                                nxt[1] == item_key_indent
                                and (nxt[2].startswith("- ") or nxt[2] == "-")
                            )
                        ):
                            child, pos = parse_block(nxt[0], nxt[1])
                            entry[key] = child
                        else:
                            entry[key] = None
                    else:
                        entry[key] = _parse_yaml_scalar(val_str)
                    # Additional keys aligned inside the list item dict
                    nxt = next_structural(pos)
                    if nxt is not None and nxt[1] > ind:
                        if nxt[1] != item_key_indent:
                            raise ValueError(
                                f"Unexpected indentation at line {nxt[3]}"
                            )
                        if nxt[2].startswith("- ") or nxt[2] == "-":
                            raise ValueError(
                                f"Unexpected sequence item at line {nxt[3]}"
                            )
                        extra, pos = parse_block(nxt[0], item_key_indent)
                        if isinstance(extra, dict):
                            entry.update(extra)
                    items.append(entry)
                else:
                    items.append(_parse_yaml_scalar(rest))
            return items, pos

        mapping: dict[str, Any] = {}
        while True:
            cur = next_structural(pos)
            if cur is None:
                pos = n_lines
                break
            cur_pos, ind, content, lno = cur
            if ind < base_indent:
                pos = cur_pos
                break
            if ind > base_indent:
                raise ValueError(f"Unexpected indentation at line {lno}")
            if content.startswith("- ") or content == "-":
                pos = cur_pos
                break
            kv = _split_yaml_kv(content)
            if kv is None:
                raise ValueError(f"Expected 'key: value' mapping at line {lno}: {content}")
            key, val_str = kv
            pos = cur_pos + 1
            if _is_block_scalar_indicator(val_str):
                block_val, pos = read_block_scalar(pos, ind, val_str)
                mapping[key] = block_val
            elif val_str == "":
                nxt = next_structural(pos)
                if nxt is not None and (
                    nxt[1] > ind
                    or (
                        nxt[1] == ind
                        and (nxt[2].startswith("- ") or nxt[2] == "-")
                    )
                ):
                    child, pos = parse_block(nxt[0], nxt[1])
                    mapping[key] = child
                else:
                    mapping[key] = None
            else:
                mapping[key] = _parse_yaml_scalar(val_str)
        return mapping, pos

    try:
        first = next_structural(0)
        if first is None:
            return {}, None
        parsed, end_pos = parse_block(first[0], first[1])
        leftover = next_structural(end_pos)
        if leftover is not None:
            raise ValueError(
                f"Unexpected trailing YAML content at line {leftover[3]}: {leftover[2]}"
            )
    except ValueError as exc:
        return None, str(exc)
    if not isinstance(parsed, (dict, list)):
        return None, "YAML root must be a mapping or sequence"
    return _normalize_yaml_data(parsed, is_top_level=True), None


def load_yaml_file(path: Path | str) -> tuple[dict[str, Any] | list[Any] | None, str | None]:
    """Load a YAML file with PyYAML, /usr/bin/python3 PyYAML bridge, or stdlib fallback.

    Always normalizes YAML 1.1 top-level `True` / `"true"` -> `"on"` for GitHub Actions.
    """
    yaml_path = Path(path)
    if not yaml_path.is_file():
        return None, f"YAML file not found: {yaml_path}"

    try:
        raw_text = yaml_path.read_text(encoding="utf-8")
    except OSError as exc:
        return None, f"Failed to read YAML file {yaml_path}: {exc}"

    # 1. Try in-process PyYAML
    try:
        import yaml  # type: ignore[import-not-found]

        try:
            loaded = yaml.safe_load(raw_text)
        except Exception as exc:  # noqa: BLE001
            return None, f"PyYAML parse error in {yaml_path.name}: {exc}"
        if loaded is None:
            return {}, None
        if not isinstance(loaded, (dict, list)):
            return None, "YAML root must be a mapping or sequence"
        return _normalize_yaml_data(loaded, is_top_level=True), None
    except ImportError:
        pass

    # 2. Bridge to /usr/bin/python3 (which provides system PyYAML on this VM)
    sys_python = Path("/usr/bin/python3")
    if sys_python.is_file():
        bridge_code = (
            "import sys, json, yaml\n"
            "def sanitize(obj):\n"
            "    if isinstance(obj, dict):\n"
            "        out = {}\n"
            "        for k, v in obj.items():\n"
            "            if isinstance(k, bool):\n"
            "                ks = 'true' if k else 'false'\n"
            "            elif isinstance(k, str):\n"
            "                ks = k\n"
            "            else:\n"
            "                ks = str(k)\n"
            "            out[ks] = sanitize(v)\n"
            "        return out\n"
            "    if isinstance(obj, list):\n"
            "        return [sanitize(i) for i in obj]\n"
            "    return obj\n"
            "with open(sys.argv[1], encoding='utf-8') as f:\n"
            "    data = yaml.safe_load(f)\n"
            "print(json.dumps(sanitize(data), default=str))\n"
        )
        res = run_cmd([str(sys_python), "-c", bridge_code, str(yaml_path)], timeout=30)
        if res.returncode == 0:
            try:
                loaded = json.loads(res.stdout)
            except json.JSONDecodeError as exc:
                return None, f"Bridge JSON decode error for {yaml_path.name}: {exc}"
            if loaded is None:
                return {}, None
            if not isinstance(loaded, (dict, list)):
                return None, "YAML root must be a mapping or sequence"
            return _normalize_yaml_data(loaded, is_top_level=True), None
        if "No module named 'yaml'" not in res.stderr:
            return None, f"PyYAML parse error in {yaml_path.name}: {res.stderr.strip()}"

    # 3. Stdlib fallback parser
    return _fallback_parse_yaml(raw_text)

