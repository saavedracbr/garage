#!/usr/bin/env python3
"""Strictly read-only live GCP, Firebase, Cloud Run, and GitHub verifier (CLOUD-01..CLOUD-11).

Executes zero mutating gcloud or gh commands, enforces exact `--billing-project`
discipline, never reads local OAuth token files, and emits `metadata.primaryCloudRunUrl`
plus `metadata.cloudRunUrls` for downstream Playwright live smoke verification.
"""

from __future__ import annotations

import argparse
import base64
import json
import re
import sys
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
    is_open_allow_condition,
    render_markdown,
    resolve_repo_root,
    run_cmd,
    strip_c_style_comments,
    strip_string_literals,
    utc_now_iso,
    write_reports,
)
from check_privacy import scan_text_for_pii  # noqa: E402

CLOUD_PII_RULE_IDS = {
    "PII-EMAIL",
    "PII-VIN-KIA",
    "PII-ENGINE-SERIAL",
    "PII-PARTIDA",
    "PII-SECRET-MATERIAL",
    "PII-UPLOAD-REF",
}
_LIVE_RULES_VERBS_PAT = (
    r"(?:read|write|get|list|create|update|delete)"
    r"(?:\s*,\s*(?:read|write|get|list|create|update|delete))*"
)


def _as_dict(val: Any) -> dict[str, Any]:
    return val if isinstance(val, dict) else {}


def _as_list(val: Any) -> list[Any]:
    return val if isinstance(val, list) else []


def _normalize_lines(text: str) -> str:
    return "\n".join(line.rstrip() for line in text.replace("\r\n", "\n").replace("\r", "\n").splitlines()).strip()


def _http_get(url: str, timeout: float = 20.0) -> tuple[int, dict[str, str], str, str | None]:
    req = urllib.request.Request(url, headers={"User-Agent": "GarageLiveCloudE2E/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            headers = {k.lower(): v for k, v in resp.headers.items()}
            body = resp.read().decode("utf-8", errors="replace")
            return int(resp.status), headers, body, None
    except urllib.error.HTTPError as exc:
        return int(exc.code), {}, "", f"HTTP {exc.code}: {exc.reason}"
    except Exception as exc:  # noqa: BLE001
        return 0, {}, "", str(exc)


def _select_cloud_run_service(
    services: list[Any], service_name: str | None
) -> dict[str, Any] | None:
    dict_services = [svc for svc in services if isinstance(svc, dict)]
    if service_name:
        for svc in dict_services:
            meta = _as_dict(svc.get("metadata"))
            if meta.get("name") == service_name:
                return svc
        return None
    for svc in dict_services:
        meta = _as_dict(svc.get("metadata"))
        if meta.get("name") == "garage-web":
            return svc
    for svc in dict_services:
        meta = _as_dict(svc.get("metadata"))
        labels = _as_dict(meta.get("labels"))
        if labels.get("managed-by") == "antigravity":
            return svc
    return None


def _extract_cloud_run_urls(svc: dict[str, Any]) -> tuple[str | None, list[str]]:
    status = _as_dict(svc.get("status"))
    raw_primary = status.get("url")
    primary = (
        raw_primary.strip()
        if isinstance(raw_primary, str) and raw_primary.strip()
        else None
    )
    urls: list[str] = []

    def _add_url(candidate: str) -> None:
        cleaned = candidate.strip()
        if cleaned and cleaned.startswith(("http://", "https://")) and cleaned not in urls:
            urls.append(cleaned)

    if primary:
        _add_url(primary)

    meta = _as_dict(svc.get("metadata"))
    ann = _as_dict(meta.get("annotations"))
    raw_urls = ann.get("run.googleapis.com/urls")

    def _ingest_string_urls(text: str) -> None:
        stripped = text.strip()
        if not stripped:
            return
        parsed: Any = None
        try:
            parsed = json.loads(stripped)
        except json.JSONDecodeError:
            parsed = None
        if isinstance(parsed, list):
            for item in parsed:
                if isinstance(item, str):
                    _add_url(item)
            return
        if isinstance(parsed, str):
            for tok in re.split(r"[\s,]+", parsed.strip()):
                _add_url(tok)
            return
        for tok in re.split(r"[\s,]+", stripped):
            _add_url(tok)

    if isinstance(raw_urls, str):
        _ingest_string_urls(raw_urls)
    elif isinstance(raw_urls, list):
        for item in raw_urls:
            if isinstance(item, str):
                _add_url(item)

    if not primary and urls:
        primary = urls[0]
    return primary, urls


def run_live_cloud_checks(
    repo_root: Path,
    *,
    service_name: str | None = None,
    strict_pages: bool = False,
) -> SuiteReport:
    started = utc_now_iso()
    t0 = time.monotonic()
    results: list[CheckResult] = []

    project_id: str | None = None
    web_app_id: str | None = None
    region = "us-east1"
    primary_url: str | None = None
    all_urls: list[str] = []
    authorized_domains: set[str] = set()

    # CLOUD-01: Read .firebaserc & firebase-applet-config.json
    c1_t0 = time.monotonic()
    c1_errors: list[str] = []
    rc_path = repo_root / ".firebaserc"
    cfg_path = repo_root / "firebase-applet-config.json"
    rc_project: str | None = None
    cfg_project: str | None = None

    if not rc_path.is_file():
        c1_errors.append("Missing .firebaserc")
    else:
        try:
            rc_data = json.loads(rc_path.read_text(encoding="utf-8"))
            rc_project = (
                rc_data.get("projects", {}).get("default")
                if isinstance(rc_data, dict) and isinstance(rc_data.get("projects"), dict)
                else None
            )
            if not isinstance(rc_project, str) or not rc_project.strip():
                c1_errors.append(".firebaserc missing non-empty projects.default")
        except (OSError, json.JSONDecodeError) as exc:
            c1_errors.append(f"Invalid .firebaserc: {exc}")

    if not cfg_path.is_file():
        c1_errors.append("Missing firebase-applet-config.json")
    else:
        try:
            cfg_data = json.loads(cfg_path.read_text(encoding="utf-8"))
            if not isinstance(cfg_data, dict):
                c1_errors.append("firebase-applet-config.json must be a JSON object")
            else:
                cfg_project = cfg_data.get("projectId")
                raw_app_id = cfg_data.get("appId")
                if isinstance(raw_app_id, str) and raw_app_id.strip():
                    web_app_id = raw_app_id.strip()
                else:
                    c1_errors.append("firebase-applet-config.json missing non-empty appId")
                if not isinstance(cfg_project, str) or not cfg_project.strip():
                    c1_errors.append("firebase-applet-config.json missing non-empty projectId")
        except (OSError, json.JSONDecodeError) as exc:
            c1_errors.append(f"Invalid firebase-applet-config.json: {exc}")

    if isinstance(rc_project, str) and rc_project.strip() and isinstance(cfg_project, str) and cfg_project.strip():
        if rc_project.strip() != cfg_project.strip():
            c1_errors.append(
                f".firebaserc default ({rc_project}) != firebase-applet-config.json projectId ({cfg_project})"
            )
        else:
            project_id = cfg_project.strip()

    results.append(
        CheckResult(
            id="CLOUD-01",
            feature_ids=["F-02"],
            name="Local .firebaserc & firebase-applet-config.json project binding",
            status="FAIL" if c1_errors else "PASS",
            duration_ms=int((time.monotonic() - c1_t0) * 1000),
            details="; ".join(c1_errors) if c1_errors else f"Bound to GCP project '{project_id}'",
        )
    )

    # Helper for blocked checks if project_id is missing
    def _fail_missing_project(cid: str, feats: list[str], name: str) -> None:
        results.append(
            CheckResult(
                id=cid,
                feature_ids=feats,
                name=name,
                status="FAIL",
                duration_ms=0,
                details="Skipped/failed because CLOUD-01 did not resolve a valid projectId.",
            )
        )

    # CLOUD-02: Starter Tier tag OR Standard/BYOP billingEnabled (OMIT --billing-project!)
    is_starter_tier = False
    billing_enabled = False
    if not project_id:
        _fail_missing_project("CLOUD-02", ["F-02"], "GCP project tier (Starter Tier or Standard/BYOP)")
        _fail_missing_project("CLOUD-03", ["F-02"], "GCP canonical region resolution")
        _fail_missing_project("CLOUD-04", ["F-03"], "Firebase Web & Android apps registration")
        _fail_missing_project("CLOUD-05", ["F-04"], "Firestore Enterprise garage-db configuration")
        _fail_missing_project("CLOUD-06", ["F-08"], "Live Firestore ruleset release & local parity")
        _fail_missing_project("CLOUD-07", ["F-39"], "Cloud Run service Ready status & URLs")
        _fail_missing_project("CLOUD-08", ["F-39", "F-10"], "Cloud Run HTTP 200, COOP, SPA & zero-PII probe")
        _fail_missing_project("CLOUD-09", ["F-05"], "Firebase Auth authorized domains sync")
        _fail_missing_project("CLOUD-12", ["F-08", "F-10"], "Firebase Storage bucket, CORS & live ruleset parity")
    else:
        # CLOUD-02 (OMIT --billing-project)
        cmd2 = [
            "gcloud",
            "resource-manager",
            "tags",
            "bindings",
            "list",
            f"--parent=//cloudresourcemanager.googleapis.com/projects/{project_id}",
            "--effective",
            "--filter=namespacedTagValue=google/system:managedBy/GCP-SaaS",
            "--format=value(namespacedTagValue)",
            "--limit=50",
            "--quiet",
        ]
        res2 = run_cmd(cmd2, cwd=repo_root, timeout=60)
        c2_dur = res2.duration_ms
        if res2.returncode == 0 and "google/system:managedBy/GCP-SaaS" in res2.stdout:
            is_starter_tier = True
            ok2 = True
            c2_detail = "Confirmed effective tag google/system:managedBy/GCP-SaaS (Starter Tier)"
        else:
            cmd2b = [
                "gcloud",
                "billing",
                "projects",
                "describe",
                project_id,
                "--format=json",
                "--quiet",
            ]
            res2b = run_cmd(cmd2b, cwd=repo_root, timeout=60)
            c2_dur += res2b.duration_ms
            ok2 = False
            c2_detail = f"tag exit={res2.returncode}; billing exit={res2b.returncode}; stderr={res2b.stderr.strip()[:200]}"
            if res2b.returncode == 0:
                try:
                    binfo = json.loads(res2b.stdout or "{}")
                    if isinstance(binfo, dict) and binfo.get("billingEnabled") is True:
                        billing_enabled = True
                        ok2 = True
                        c2_detail = "Confirmed Standard/BYOP project with billingEnabled=true"
                    else:
                        c2_detail = f"Starter Tier tag absent and billingEnabled={binfo.get('billingEnabled')!r}"
                except json.JSONDecodeError as exc:
                    c2_detail = f"Invalid JSON from billing describe: {exc}"
        results.append(
            CheckResult(
                id="CLOUD-02",
                feature_ids=["F-02"],
                name="GCP project tier (Starter Tier or Standard/BYOP)",
                status="PASS" if ok2 else "FAIL",
                duration_ms=c2_dur,
                details=c2_detail,
            )
        )

        # CLOUD-03 (OMIT --billing-project on tags list; fallback to garage-db locationId)
        cmd3 = [
            "gcloud",
            "resource-manager",
            "tags",
            "bindings",
            "list",
            f"--parent=//cloudresourcemanager.googleapis.com/projects/{project_id}",
            "--effective",
            "--filter=namespacedTagValue~preferred-region",
            "--format=value(namespacedTagValue)",
            "--limit=50",
            "--quiet",
        ]
        res3 = run_cmd(cmd3, cwd=repo_root, timeout=60)
        c3_dur = res3.duration_ms
        if res3.returncode == 0:
            lines3 = [ln.strip() for ln in res3.stdout.splitlines() if ln.strip()]
            if lines3:
                region = lines3[0].rsplit("/", 1)[-1].strip() or "us-west2"
                c3_detail = f"Resolved canonical preferred-region '{region}' from {lines3[0]}"
                c3_ok = True
            else:
                cmd3b = [
                    "gcloud",
                    "firestore",
                    "databases",
                    "describe",
                    "--database=garage-db",
                    f"--project={project_id}",
                    f"--billing-project={project_id}",
                    "--format=value(locationId)",
                    "--quiet",
                ]
                res3b = run_cmd(cmd3b, cwd=repo_root, timeout=60)
                c3_dur += res3b.duration_ms
                detected = res3b.stdout.strip() if res3b.returncode == 0 else ""
                if detected:
                    region = detected
                    c3_ok = True
                    c3_detail = f"No preferred-region tag returned; resolved region '{region}' from Firestore garage-db"
                else:
                    region = "us-east1"
                    c3_ok = True
                    c3_detail = "No preferred-region tag or Firestore locationId returned; defaulted to 'us-east1'"
            results.append(
                CheckResult(
                    id="CLOUD-03",
                    feature_ids=["F-02"],
                    name="GCP canonical region resolution",
                    status="PASS" if c3_ok else "FAIL",
                    duration_ms=c3_dur,
                    details=c3_detail,
                )
            )
        else:
            results.append(
                CheckResult(
                    id="CLOUD-03",
                    feature_ids=["F-02"],
                    name="GCP canonical region resolution",
                    status="FAIL",
                    duration_ms=c3_dur,
                    details=f"exit={res3.returncode}; stderr={res3.stderr.strip()[:240]}",
                )
            )

        # CLOUD-04: Firebase Web + Android apps (PASS --billing-project)
        cmd4 = [
            "gcloud",
            "alpha",
            "firebase",
            "apps",
            "list",
            f"--project={project_id}",
            f"--billing-project={project_id}",
            "--limit=50",
            "--format=json",
            "--quiet",
        ]
        res4 = run_cmd(cmd4, cwd=repo_root, timeout=60)
        c4_errors: list[str] = []
        if res4.returncode != 0:
            c4_errors.append(f"exit={res4.returncode}: {res4.stderr.strip()[:240]}")
        else:
            try:
                apps = json.loads(res4.stdout or "[]")
                if not isinstance(apps, list):
                    c4_errors.append("Expected JSON list from firebase apps list")
                else:
                    if not web_app_id:
                        c4_errors.append(
                            "Missing non-empty web appId from firebase-applet-config.json"
                        )
                    else:
                        web_ok = any(
                            isinstance(a, dict)
                            and str(a.get("platform", "")).upper() == "WEB"
                            and a.get("appId") == web_app_id
                            for a in apps
                        )
                        if not web_ok:
                            c4_errors.append(
                                f"Missing Firebase WEB app matching appId '{web_app_id}'"
                            )
                    android_ok = any(
                        isinstance(a, dict)
                        and str(a.get("platform", "")).upper() == "ANDROID"
                        and a.get("namespace") == "com.saavedracbr.garage"
                        for a in apps
                    )
                    if not android_ok:
                        c4_errors.append(
                            "Missing Firebase ANDROID app with namespace 'com.saavedracbr.garage'"
                        )
            except json.JSONDecodeError as exc:
                c4_errors.append(f"Invalid JSON from firebase apps list: {exc}")
        results.append(
            CheckResult(
                id="CLOUD-04",
                feature_ids=["F-03"],
                name="Firebase Web & Android apps registration",
                status="FAIL" if c4_errors else "PASS",
                duration_ms=res4.duration_ms,
                details=(
                    "; ".join(c4_errors)
                    if c4_errors
                    else "Verified WEB appId and ANDROID namespace com.saavedracbr.garage"
                ),
            )
        )

        # CLOUD-05: Firestore Enterprise garage-db (PASS --billing-project)
        cmd5 = [
            "gcloud",
            "firestore",
            "databases",
            "describe",
            "--database=garage-db",
            f"--project={project_id}",
            f"--billing-project={project_id}",
            "--format=json",
            "--quiet",
        ]
        res5 = run_cmd(cmd5, cwd=repo_root, timeout=60)
        c5_errors: list[str] = []
        if res5.returncode != 0:
            c5_errors.append(f"exit={res5.returncode}: {res5.stderr.strip()[:240]}")
        else:
            try:
                db = json.loads(res5.stdout or "{}")
                if not isinstance(db, dict):
                    c5_errors.append("Expected JSON object from firestore describe")
                else:
                    if not str(db.get("name", "")).endswith("/databases/garage-db"):
                        c5_errors.append(f"Unexpected database name: {db.get('name')!r}")
                    if db.get("databaseEdition") != "ENTERPRISE":
                        c5_errors.append(
                            f"Expected databaseEdition=ENTERPRISE, got {db.get('databaseEdition')!r}"
                        )
                    if db.get("firestoreDataAccessMode") != "DATA_ACCESS_MODE_ENABLED":
                        c5_errors.append(
                            f"Expected firestoreDataAccessMode=DATA_ACCESS_MODE_ENABLED, got {db.get('firestoreDataAccessMode')!r}"
                        )
                    if db.get("realtimeUpdatesMode") != "REALTIME_UPDATES_MODE_ENABLED":
                        c5_errors.append(
                            f"Expected realtimeUpdatesMode=REALTIME_UPDATES_MODE_ENABLED, got {db.get('realtimeUpdatesMode')!r}"
                        )
                    if (is_starter_tier or not billing_enabled) and not (
                        db.get("freeTierLimited") is True or db.get("freeTier") is True
                    ):
                        c5_errors.append(
                            f"Expected freeTier/freeTierLimited=true on Starter Tier, got freeTier={db.get('freeTier')!r}, freeTierLimited={db.get('freeTierLimited')!r}"
                        )
                    if db.get("locationId") != region:
                        c5_errors.append(
                            f"Expected locationId={region!r}, got {db.get('locationId')!r}"
                        )
            except json.JSONDecodeError as exc:
                c5_errors.append(f"Invalid JSON from firestore describe: {exc}")
        results.append(
            CheckResult(
                id="CLOUD-05",
                feature_ids=["F-04"],
                name="Firestore Enterprise garage-db configuration",
                status="FAIL" if c5_errors else "PASS",
                duration_ms=res5.duration_ms,
                details=(
                    "; ".join(c5_errors)
                    if c5_errors
                    else f"garage-db is ENTERPRISE, data+realtime enabled, location={region}"
                ),
            )
        )

        # CLOUD-06: Live Firestore ruleset release & parity (PASS --billing-project)
        c6_t0 = time.monotonic()
        c6_errors: list[str] = []
        cmd6a = [
            "gcloud",
            "alpha",
            "firebase",
            "security-rules",
            "get",
            "cloud.firestore/garage-db",
            f"--project={project_id}",
            f"--billing-project={project_id}",
            "--format=json",
            "--quiet",
        ]
        res6a = run_cmd(cmd6a, cwd=repo_root, timeout=60)
        ruleset_name = ""
        if res6a.returncode != 0:
            c6_errors.append(f"release get failed (exit={res6a.returncode}): {res6a.stderr.strip()[:200]}")
        else:
            try:
                rel_obj = json.loads(res6a.stdout or "{}")
                if not isinstance(rel_obj, dict):
                    c6_errors.append("Expected JSON object from security-rules release get")
                else:
                    if rel_obj.get("disabled") is True:
                        c6_errors.append("Security rules release cloud.firestore/garage-db is disabled")
                    raw_rs = rel_obj.get("rulesetName")
                    ruleset_name = raw_rs.strip() if isinstance(raw_rs, str) else ""
                    if not ruleset_name:
                        c6_errors.append("Release missing rulesetName")
            except json.JSONDecodeError as exc:
                c6_errors.append(f"Invalid JSON from release get: {exc}")

        if ruleset_name and not c6_errors:
            cmd6b = [
                "gcloud",
                "alpha",
                "firebase",
                "security-rules",
                "get",
                ruleset_name,
                "--ruleset",
                f"--project={project_id}",
                f"--billing-project={project_id}",
                "--format=json",
                "--quiet",
            ]
            res6b = run_cmd(cmd6b, cwd=repo_root, timeout=60)
            if res6b.returncode != 0:
                c6_errors.append(
                    f"ruleset get failed (exit={res6b.returncode}): {res6b.stderr.strip()[:200]}"
                )
            else:
                try:
                    rs_obj = json.loads(res6b.stdout or "{}")
                    if not isinstance(rs_obj, dict):
                        c6_errors.append("Expected JSON object from security-rules ruleset get")
                    else:
                        files = _as_list(_as_dict(rs_obj.get("source")).get("files"))
                        if not files or not isinstance(files[0], dict):
                            c6_errors.append("Fetched ruleset missing source.files[0].content")
                        else:
                            live_content = str(files[0].get("content", ""))
                            live_code = strip_c_style_comments(live_content)
                            live_no_strings = strip_string_literals(live_code)
                            if not re.search(r"rules_version\s*=\s*['\"]2['\"]\s*;", live_code):
                                c6_errors.append("Live ruleset missing `rules_version = '2';`")
                            for allow_m in re.finditer(
                                rf"\ballow\s+({_LIVE_RULES_VERBS_PAT})(?:\s*:\s*if\s+([^;]+))?\s*;",
                                live_no_strings,
                            ):
                                cond_raw = allow_m.group(2)
                                if cond_raw is None or is_open_allow_condition(cond_raw):
                                    c6_errors.append(
                                        "Live ruleset contains forbidden open `allow` rule"
                                    )
                                    break
                            pii = scan_text_for_pii(
                                live_content,
                                "live/firestore.rules",
                                source_type="live_rules",
                                rule_ids=CLOUD_PII_RULE_IDS,
                            )
                            if pii:
                                c6_errors.append(
                                    f"Live ruleset contains PII/secret ({len(pii)} findings)"
                                )
                            local_rules = repo_root / "firestore.rules"
                            if not local_rules.is_file():
                                c6_errors.append("Local firestore.rules missing for parity check")
                            else:
                                local_content = local_rules.read_text(
                                    encoding="utf-8", errors="replace"
                                )
                                if _normalize_lines(live_content) != _normalize_lines(local_content):
                                    c6_errors.append(
                                        "Live released ruleset content does not match local firestore.rules"
                                    )
                except json.JSONDecodeError as exc:
                    c6_errors.append(f"Invalid JSON from ruleset get: {exc}")

        results.append(
            CheckResult(
                id="CLOUD-06",
                feature_ids=["F-08", "F-10"],
                name="Live Firestore ruleset release & local parity",
                status="FAIL" if c6_errors else "PASS",
                duration_ms=int((time.monotonic() - c6_t0) * 1000),
                details=(
                    "; ".join(c6_errors)
                    if c6_errors
                    else f"Active ruleset {ruleset_name} matches local firestore.rules with 0 PII"
                ),
            )
        )

        # CLOUD-07: Cloud Run service Ready & URLs (PASS --billing-project)
        cmd7 = [
            "gcloud",
            "run",
            "services",
            "list",
            f"--project={project_id}",
            f"--billing-project={project_id}",
            f"--region={region}",
            "--limit=20",
            "--format=json",
            "--quiet",
        ]
        res7 = run_cmd(cmd7, cwd=repo_root, timeout=60)
        c7_errors: list[str] = []
        chosen_name = ""
        if res7.returncode != 0:
            c7_errors.append(f"exit={res7.returncode}: {res7.stderr.strip()[:240]}")
        else:
            try:
                svcs = json.loads(res7.stdout or "[]")
                if not isinstance(svcs, list):
                    c7_errors.append("Expected JSON list from gcloud run services list")
                else:
                    svc = _select_cloud_run_service(svcs, service_name)
                    if svc is None:
                        c7_errors.append(
                            f"No matching Cloud Run service found in region '{region}' (service_name={service_name!r})"
                        )
                    else:
                        svc_meta = _as_dict(svc.get("metadata"))
                        chosen_name = str(svc_meta.get("name", ""))
                        svc_status = _as_dict(svc.get("status"))
                        conds = _as_list(svc_status.get("conditions"))
                        ready_ok = any(
                            isinstance(c, dict)
                            and c.get("type") == "Ready"
                            and str(c.get("status", "")).lower() == "true"
                            for c in conds
                        )
                        if not ready_ok:
                            c7_errors.append(f"Cloud Run service '{chosen_name}' Ready condition is not True")

                        primary_url, all_urls = _extract_cloud_run_urls(svc)
                        if not primary_url or not all_urls:
                            c7_errors.append(
                                f"Cloud Run service '{chosen_name}' missing status.url or run.googleapis.com/urls"
                            )

                        # Check maxScale annotation == "1" only on Starter Tier
                        svc_ann = _as_dict(svc_meta.get("annotations"))
                        tpl_ann = _as_dict(
                            _as_dict(
                                _as_dict(_as_dict(svc.get("spec")).get("template")).get("metadata")
                            ).get("annotations")
                        )
                        max_scale = tpl_ann.get("autoscaling.knative.dev/maxScale") or svc_ann.get(
                            "autoscaling.knative.dev/maxScale"
                        )
                        if is_starter_tier and max_scale is not None and str(max_scale) != "1":
                            c7_errors.append(
                                f"Expected maxScale annotation '1' on Starter Tier, got {max_scale!r}"
                            )
            except json.JSONDecodeError as exc:
                c7_errors.append(f"Invalid JSON from gcloud run services list: {exc}")

        results.append(
            CheckResult(
                id="CLOUD-07",
                feature_ids=["F-39"],
                name="Cloud Run service Ready status & URLs",
                status="FAIL" if c7_errors else "PASS",
                duration_ms=res7.duration_ms,
                details=(
                    "; ".join(c7_errors)
                    if c7_errors
                    else f"Service '{chosen_name}' Ready=True; {len(all_urls)} URL(s), primary={primary_url}"
                ),
            )
        )

        # CLOUD-08: HTTP probe of every Cloud Run URL + SPA fallback + COOP + zero-PII
        c8_t0 = time.monotonic()
        c8_errors: list[str] = []
        if not all_urls or not primary_url:
            c8_errors.append("No Cloud Run URLs available from CLOUD-07")
        else:
            for url in all_urls:
                st, hdrs, body, err = _http_get(url, timeout=20.0)
                if err:
                    c8_errors.append(f"GET {url} failed: {err}")
                    continue
                if st != 200:
                    c8_errors.append(f"GET {url} returned HTTP {st} != 200")
                coop = hdrs.get("cross-origin-opener-policy", "")
                if coop.lower() != "same-origin-allow-popups":
                    c8_errors.append(
                        f"{url} COOP header={coop!r}, expected 'same-origin-allow-popups'"
                    )
                if not any(
                    tok in body
                    for tok in ("flutter_bootstrap.js", "flutter.js", "main.dart.js")
                ):
                    c8_errors.append(f"{url} HTML body missing Flutter bootstrap reference")
                pii = scan_text_for_pii(
                    body,
                    f"cloudrun/{urllib.parse.urlparse(url).hostname}",
                    source_type="cloudrun_http",
                    rule_ids=CLOUD_PII_RULE_IDS,
                )
                if pii:
                    c8_errors.append(f"{url} HTML body has {len(pii)} PII finding(s)")

            spa_url = primary_url.rstrip("/") + "/e2e-spa-check"
            st_spa, hdrs_spa, _, err_spa = _http_get(spa_url, timeout=20.0)
            if err_spa:
                c8_errors.append(f"GET {spa_url} failed: {err_spa}")
            elif st_spa != 200 or "text/html" not in hdrs_spa.get("content-type", "").lower():
                c8_errors.append(
                    f"SPA check {spa_url} returned HTTP {st_spa} ({hdrs_spa.get('content-type', '')})"
                )

        results.append(
            CheckResult(
                id="CLOUD-08",
                feature_ids=["F-39", "F-10"],
                name="Cloud Run HTTP 200, COOP, SPA & zero-PII probe",
                status="FAIL" if c8_errors else "PASS",
                duration_ms=int((time.monotonic() - c8_t0) * 1000),
                details=(
                    "; ".join(c8_errors)
                    if c8_errors
                    else f"All {len(all_urls)} Cloud Run URL(s) + SPA route returned HTTP 200, COOP OK, 0 PII"
                ),
            )
        )

        # CLOUD-09: Firebase Auth authorized domains (PASS --billing-project)
        cmd9 = [
            "gcloud",
            "alpha",
            "firebase",
            "auth",
            "domains",
            "list",
            f"--project={project_id}",
            f"--billing-project={project_id}",
            "--limit=100",
            "--format=value(domain)",
            "--quiet",
        ]
        res9 = run_cmd(cmd9, cwd=repo_root, timeout=60)
        c9_errors: list[str] = []
        if res9.returncode != 0:
            c9_errors.append(f"exit={res9.returncode}: {res9.stderr.strip()[:240]}")
        else:
            authorized_domains = {
                ln.strip().lower() for ln in res9.stdout.splitlines() if ln.strip()
            }
            if not all_urls:
                c9_errors.append(
                    "No Cloud Run URLs from CLOUD-07 available to verify in Firebase Auth authorized domains"
                )
            required_domains = {"localhost", "garage.saavedracbr.com"}
            for u in all_urls:
                host = urllib.parse.urlparse(u).hostname
                if host:
                    required_domains.add(host.lower())
            missing_doms = sorted(required_domains - authorized_domains)
            if missing_doms:
                c9_errors.append(f"Missing Firebase Auth authorized domains: {missing_doms}")
        results.append(
            CheckResult(
                id="CLOUD-09",
                feature_ids=["F-05"],
                name="Firebase Auth authorized domains sync",
                status="FAIL" if c9_errors else "PASS",
                duration_ms=res9.duration_ms,
                details=(
                    "; ".join(c9_errors)
                    if c9_errors
                    else f"Verified {len(authorized_domains)} authorized domains (includes localhost, garage.saavedracbr.com & all Cloud Run hosts)"
                ),
            )
        )

        # CLOUD-12: Firebase Storage bucket, CORS & live storage.rules parity
        c12_t0 = time.monotonic()
        c12_errors: list[str] = []
        bucket_name = f"{project_id}.firebasestorage.app"
        cmd12a = [
            "gcloud",
            "storage",
            "buckets",
            "describe",
            f"gs://{bucket_name}",
            f"--project={project_id}",
            f"--billing-project={project_id}",
            "--format=json",
            "--quiet",
        ]
        res12a = run_cmd(cmd12a, cwd=repo_root, timeout=60)
        if res12a.returncode != 0:
            c12_errors.append(
                f"bucket describe failed (exit={res12a.returncode}): {res12a.stderr.strip()[:200]}"
            )
        else:
            try:
                bobj = json.loads(res12a.stdout or "{}")
                if not isinstance(bobj, dict):
                    c12_errors.append("Expected JSON object from storage buckets describe")
                else:
                    blocation = str(bobj.get("location", ""))
                    if blocation.lower() != region.lower():
                        c12_errors.append(
                            f"Bucket location {blocation!r} != expected region {region!r}"
                        )
                    cors_entries = _as_list(bobj.get("cors_config") or bobj.get("cors"))
                    cors_ok = False
                    for entry in cors_entries:
                        if not isinstance(entry, dict):
                            continue
                        origins = {str(o) for o in _as_list(entry.get("origin"))}
                        methods = {str(m).upper() for m in _as_list(entry.get("method"))}
                        if "https://garage.saavedracbr.com" in origins and {
                            "GET",
                            "PUT",
                            "POST",
                            "DELETE",
                        }.issubset(methods):
                            cors_ok = True
                            break
                    if not cors_ok:
                        c12_errors.append(
                            "Bucket CORS missing entry allowing https://garage.saavedracbr.com with GET/PUT/POST/DELETE"
                        )
            except json.JSONDecodeError as exc:
                c12_errors.append(f"Invalid JSON from storage buckets describe: {exc}")

        cmd12b = [
            "gcloud",
            "alpha",
            "firebase",
            "security-rules",
            "get",
            f"firebase.storage/{bucket_name}",
            f"--project={project_id}",
            f"--billing-project={project_id}",
            "--format=json",
            "--quiet",
        ]
        res12b = run_cmd(cmd12b, cwd=repo_root, timeout=60)
        storage_ruleset_name = ""
        if res12b.returncode != 0:
            c12_errors.append(
                f"storage release get failed (exit={res12b.returncode}): {res12b.stderr.strip()[:200]}"
            )
        else:
            try:
                srel = json.loads(res12b.stdout or "{}")
                if not isinstance(srel, dict):
                    c12_errors.append("Expected JSON object from storage security-rules get")
                else:
                    if srel.get("disabled") is True:
                        c12_errors.append(
                            f"Security rules release firebase.storage/{bucket_name} is disabled"
                        )
                    raw_srs = srel.get("rulesetName")
                    storage_ruleset_name = raw_srs.strip() if isinstance(raw_srs, str) else ""
                    if not storage_ruleset_name:
                        c12_errors.append("Storage release missing rulesetName")
            except json.JSONDecodeError as exc:
                c12_errors.append(f"Invalid JSON from storage release get: {exc}")

        if storage_ruleset_name:
            cmd12c = [
                "gcloud",
                "alpha",
                "firebase",
                "security-rules",
                "get",
                storage_ruleset_name,
                "--ruleset",
                f"--project={project_id}",
                f"--billing-project={project_id}",
                "--format=json",
                "--quiet",
            ]
            res12c = run_cmd(cmd12c, cwd=repo_root, timeout=60)
            if res12c.returncode != 0:
                c12_errors.append(
                    f"storage ruleset get failed (exit={res12c.returncode}): {res12c.stderr.strip()[:200]}"
                )
            else:
                try:
                    srs_obj = json.loads(res12c.stdout or "{}")
                    files = _as_list(_as_dict(_as_dict(srs_obj).get("source")).get("files"))
                    if not files or not isinstance(files[0], dict):
                        c12_errors.append("Storage ruleset missing source.files[0].content")
                    else:
                        live_sr = str(files[0].get("content", ""))
                        live_sr_code = strip_c_style_comments(live_sr)
                        live_sr_no_str = strip_string_literals(live_sr_code)
                        if not re.search(r"rules_version\s*=\s*['\"]2['\"]\s*;", live_sr_code):
                            c12_errors.append("Live storage.rules missing rules_version = '2';")
                        if "service firebase.storage" not in live_sr_no_str:
                            c12_errors.append("Live storage.rules missing service firebase.storage")
                        for allow_m in re.finditer(
                            rf"\ballow\s+({_LIVE_RULES_VERBS_PAT})(?:\s*:\s*if\s+([^;]+))?\s*;",
                            live_sr_no_str,
                        ):
                            cond_raw = allow_m.group(2)
                            if cond_raw is None or is_open_allow_condition(cond_raw):
                                c12_errors.append(
                                    "Live storage.rules contains forbidden open allow rule"
                                )
                                break
                        pii_sr = scan_text_for_pii(
                            live_sr,
                            "live/storage.rules",
                            source_type="live_rules",
                            rule_ids=CLOUD_PII_RULE_IDS,
                        )
                        if pii_sr:
                            c12_errors.append(
                                f"Live storage.rules contains PII/secret ({len(pii_sr)} findings)"
                            )
                        local_sr = repo_root / "storage.rules"
                        if not local_sr.is_file():
                            c12_errors.append("Local storage.rules missing for parity check")
                        else:
                            if _normalize_lines(live_sr) != _normalize_lines(
                                local_sr.read_text(encoding="utf-8", errors="replace")
                            ):
                                c12_errors.append(
                                    "Live storage ruleset does not match local storage.rules"
                                )
                except json.JSONDecodeError as exc:
                    c12_errors.append(f"Invalid JSON from storage ruleset get: {exc}")

        results.append(
            CheckResult(
                id="CLOUD-12",
                feature_ids=["F-08", "F-10"],
                name="Firebase Storage bucket, CORS & live ruleset parity",
                status="FAIL" if c12_errors else "PASS",
                duration_ms=int((time.monotonic() - c12_t0) * 1000),
                details=(
                    "; ".join(c12_errors)
                    if c12_errors
                    else f"Bucket {bucket_name} ({region}), CORS OK, active ruleset {storage_ruleset_name} matches local storage.rules"
                ),
            )
        )

    # CLOUD-10: Public GitHub repo saavedracbr/garage, README & workflows
    c10_t0 = time.monotonic()
    c10_errors: list[str] = []
    res10_repo = run_cmd(
        [
            "gh",
            "repo",
            "view",
            "saavedracbr/garage",
            "--json",
            "nameWithOwner,visibility,isPrivate,url,defaultBranchRef",
        ],
        cwd=repo_root,
        timeout=60,
    )
    if res10_repo.returncode != 0:
        c10_errors.append(f"gh repo view failed: {res10_repo.stderr.strip()[:200]}")
    else:
        try:
            rinfo = json.loads(res10_repo.stdout or "{}")
            if not isinstance(rinfo, dict):
                c10_errors.append("Expected JSON object from gh repo view")
            elif str(rinfo.get("visibility", "")).upper() != "PUBLIC" or rinfo.get("isPrivate") is not False:
                c10_errors.append(
                    f"Expected public repo, got visibility={rinfo.get('visibility')!r}, isPrivate={rinfo.get('isPrivate')!r}"
                )
        except json.JSONDecodeError as exc:
            c10_errors.append(f"Invalid JSON from gh repo view: {exc}")

    res10_readme = run_cmd(
        ["gh", "api", "repos/saavedracbr/garage/readme", "--jq", ".content"],
        cwd=repo_root,
        timeout=60,
    )
    if res10_readme.returncode != 0:
        c10_errors.append(f"gh api readme failed: {res10_readme.stderr.strip()[:160]}")
    else:
        try:
            decoded_readme = base64.b64decode(res10_readme.stdout.strip()).decode(
                "utf-8", errors="replace"
            )
            for marker in ("garage.saavedracbr.com", "CNAME", "saavedracbr.github.io"):
                if marker not in decoded_readme:
                    c10_errors.append(f"Remote README.md missing '{marker}'")
        except Exception as exc:  # noqa: BLE001
            c10_errors.append(f"Failed to decode remote README.md: {exc}")

    res10_wf = run_cmd(
        [
            "gh",
            "api",
            "repos/saavedracbr/garage/contents/.github/workflows",
            "--jq",
            ".[] .name",
        ],
        cwd=repo_root,
        timeout=60,
    )
    if res10_wf.returncode != 0:
        c10_errors.append(f"gh api workflows failed: {res10_wf.stderr.strip()[:160]}")
    else:
        wf_names = {ln.strip() for ln in res10_wf.stdout.splitlines() if ln.strip()}
        for expected_wf in ("deploy-pages.yml", "release-android.yml"):
            if expected_wf not in wf_names:
                c10_errors.append(f"Remote .github/workflows missing '{expected_wf}'")

    results.append(
        CheckResult(
            id="CLOUD-10",
            feature_ids=["F-40", "F-41", "F-42"],
            name="Public GitHub repo saavedracbr/garage, README & workflows",
            status="FAIL" if c10_errors else "PASS",
            duration_ms=int((time.monotonic() - c10_t0) * 1000),
            details=(
                "; ".join(c10_errors)
                if c10_errors
                else "Verified PUBLIC saavedracbr/garage repo, remote README DNS CNAME & both workflows"
            ),
        )
    )

    # CLOUD-11: GitHub Pages config (optional / --strict-pages)
    res11 = run_cmd(
        ["gh", "api", "repos/saavedracbr/garage/pages"],
        cwd=repo_root,
        timeout=60,
    )
    if res11.returncode == 0:
        c11_errors: list[str] = []
        try:
            pg = json.loads(res11.stdout or "{}")
            if not isinstance(pg, dict):
                c11_errors.append("Expected JSON object from gh api pages")
            else:
                if pg.get("build_type") != "workflow":
                    c11_errors.append(f"Expected Pages build_type='workflow', got {pg.get('build_type')!r}")
                if pg.get("cname") != "garage.saavedracbr.com":
                    c11_errors.append(f"Expected Pages cname='garage.saavedracbr.com', got {pg.get('cname')!r}")
        except json.JSONDecodeError as exc:
            c11_errors.append(f"Invalid JSON from gh api pages: {exc}")
        results.append(
            CheckResult(
                id="CLOUD-11",
                feature_ids=["F-41"],
                name="GitHub Pages workflow & custom domain CNAME",
                status="FAIL" if c11_errors else "PASS",
                duration_ms=res11.duration_ms,
                details=(
                    "; ".join(c11_errors)
                    if c11_errors
                    else "GitHub Pages build_type=workflow, cname=garage.saavedracbr.com"
                ),
            )
        )
    else:
        combined_err = (res11.stderr + " " + res11.stdout).strip()
        is_403_404 = bool(re.search(r"\b(403|404)\b", combined_err))
        status_11 = "FAIL" if (strict_pages or not is_403_404) else "WARN"
        results.append(
            CheckResult(
                id="CLOUD-11",
                feature_ids=["F-41"],
                name="GitHub Pages workflow & custom domain CNAME",
                status=status_11,
                duration_ms=res11.duration_ms,
                details=(
                    f"GitHub Pages API returned HTTP 403/404 (token scope or Pages not yet enabled; pass --strict-pages to fail): {combined_err[:180]}"
                    if is_403_404
                    else f"gh api pages failed: {combined_err[:200]}"
                ),
            )
        )

    return SuiteReport(
        suite="check_live_cloud",
        started_at_utc=started,
        duration_ms=int((time.monotonic() - t0) * 1000),
        repo_root=str(repo_root),
        results=results,
        metadata={
            "projectId": project_id,
            "region": region,
            "primaryCloudRunUrl": primary_url,
            "cloudRunUrls": all_urls,
            "authorizedDomainsCount": len(authorized_domains),
        },
    )


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Strictly read-only verifier for live GCP Starter Tier, Firebase, Cloud Run, and GitHub resources."
    )
    parser.add_argument(
        "--repo-root",
        default=None,
        help="Path to the garage repository root (default: auto-detected).",
    )
    parser.add_argument(
        "--service-name",
        default=None,
        help="Optional Cloud Run service name override (default: garage-web or managed-by=antigravity).",
    )
    parser.add_argument(
        "--strict-pages",
        action="store_true",
        help="Fail CLOUD-11 if GitHub Pages API returns HTTP 403/404 instead of WARN.",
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
        report = run_live_cloud_checks(
            repo_root,
            service_name=args.service_name,
            strict_pages=args.strict_pages,
        )
    except Exception as exc:  # noqa: BLE001
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    print(render_markdown(report))
    write_reports(report, args.json_out, args.md_out)
    return 0 if report.overall_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())
