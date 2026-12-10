#!/usr/bin/env python3
"""Collect review inputs, never PASS an AC or authorize a release.

Requires authenticated gh CLI with actions:read. Run from a reviewed checkout.
Raw API observations are not independent proof of test semantics or artifact bytes.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

from audit_worktime_release import AuditError, MATRIX, ROOT, SHA, matrix_p0, parse_evidence

REPO = "Lamy210/SchneeWorktime"
MAPPING = ROOT / "docs/SchneeWorktime/ACCEPTANCE_TEST_MAPPING.json"
# Workflow path is pinned as well as display name. Required steps may not be skipped.
WORKFLOWS = {
    "Tests": ("tests.yml", {"Worktime Domain": ["Run Worktime Domain tests",
                                               "Test and assemble local Worktime app bundle"],
                            "Tests / Required Gate": ["Require Worktime Domain tests"]}),
    "Quality": ("quality.yml", {"Repository hygiene": ["Worktime OpenSpec strict validation",
                                                       "Worktime P0 release evidence inventory"],
                                "Required gate": ["Require all foundation checks"]}),
    "Swift Quality": ("swift-quality.yml", {"swift-quality / Swift quality": ["SwiftFormat check",
                                                                             "SwiftLint conventions and correctness"]}),
    "Secure File Identity": ("secure-file-final-node-tdd.yml",
                             {"Secure file identity regressions": ["Secure file identity regressions"]}),
    "Release Isolation TDD": ("release-isolation-tdd.yml",
                              {"Release provenance contract": ["Release provenance tests"],
                               "Verified release handoff consumer": ["Require exact release artifact payload"]}),
    "Worktime Release Candidate": ("worktime-release-candidate.yml",
                                   {"Build ad-hoc macOS candidate": ["Test and build",
                                                                    "Package and verify candidate",
                                                                    "Upload verified candidate"],
                                    "Register verified RC draft": ["Verify exact same-run artifact and register draft"]}),
}


def validate_mapping(mapping, p0):
    if (not isinstance(mapping, dict) or set(mapping) != {"schema_version", "p0"}
            or type(mapping["schema_version"]) is not int or mapping["schema_version"] != 1):
        raise AuditError("invalid mapping schema")
    entries = mapping["p0"]
    if not isinstance(entries, dict) or set(entries) != p0:
        raise AuditError("mapping must cover exact P0 IDs")
    for ac, tests in entries.items():
        if not isinstance(tests, list):
            raise AuditError(f"{ac}: expected candidate list")
        seen = set()
        for item in tests:
            if (not isinstance(item, dict) or set(item) != {"suite", "test"}
                    or any(not isinstance(v, str) or not v.strip() for v in item.values())):
                raise AuditError(f"{ac}: malformed test candidate")
            pair = (item["suite"], item["test"])
            if pair in seen:
                raise AuditError(f"{ac}: duplicate candidate")
            seen.add(pair)
    return entries


def verify_candidate_sources(mapping, tests_root):
    """Textual declaration check, not a Swift parser or test execution proof."""
    suites = {}
    for ac, candidates in mapping.items():
        for item in candidates:
            suite, name = item["suite"], item["test"]
            if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", suite):
                raise AuditError(f"{ac}: invalid Swift suite identifier")
            if suite not in suites:
                paths = sorted(tests_root.rglob(f"{suite}.swift"))
                if len(paths) != 1:
                    raise AuditError(f"{ac}: missing or ambiguous suite {suite}")
                source = paths[0].read_text(encoding="utf-8")
                if not re.search(r"\b(?:struct|class|enum|actor)\s+" + re.escape(suite) + r"\b", source):
                    raise AuditError(f"{ac}: suite declaration not found: {suite}")
                suites[suite] = set(re.findall(r"\bfunc\s+`([^`\r\n]+)`\s*\(", source))
            if name not in suites[suite]:
                raise AuditError(f"{ac}: candidate declaration not found: {suite}/{name}")


def require_clean_source(sha):
    if not SHA.fullmatch(sha):
        raise AuditError("expected exact lowercase source SHA")
    head = subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"],
                                   text=True, timeout=15).strip()
    if head != sha:
        raise AuditError("checkout HEAD does not match requested source SHA")
    status = subprocess.check_output(
        ["git", "-C", str(ROOT), "status", "--porcelain", "--untracked-files=all", "--",
         "docs/SchneeWorktime", "Packages/WorktimeDomain/Tests", "scripts/release",
         ".github/workflows"], text=True, timeout=15)
    if status.strip():
        raise AuditError("review inputs differ from committed source; use a clean checkout")


def api(path):
    return json.loads(subprocess.check_output(["gh", "api", f"repos/{REPO}/{path}"],
                                              text=True, timeout=60))


def complete_page(payload, key):
    rows = payload[key]
    if not isinstance(rows, list) or payload["total_count"] != len(rows):
        raise AuditError(f"incomplete API page: {key}; refusing partial evidence")
    return rows


def matching_run(run, name, sha):
    filename, _ = WORKFLOWS[name]
    events = {"push", "workflow_dispatch"} if name == "Worktime Release Candidate" else {"push"}
    return (run.get("name") == name and run.get("path") == f".github/workflows/{filename}"
            and run.get("head_sha") == sha and run.get("head_branch") == "main"
            and run.get("event") in events
            and (run.get("repository") or {}).get("full_name") == REPO
            and (run.get("head_repository") or {}).get("full_name") == REPO)


def observe(name, sha, runs, fetch=api):
    candidates = [run for run in runs if matching_run(run, name, sha)]
    if not candidates:
        return {"status": "missing"}
    # Never pick an earlier successful run over a newer incomplete/failed one.
    run = max(candidates, key=lambda row: row["id"])
    run_id, attempt = run["id"], run["run_attempt"]
    if (type(run_id) is not int or run_id <= 0 or type(attempt) is not int or attempt <= 0):
        raise AuditError("invalid run identity")
    result = {"run_id": run_id, "attempt": attempt,
              "url": f"https://github.com/{REPO}/actions/runs/{run_id}/attempts/{attempt}",
              "status": "not_successful", "conclusion": run.get("conclusion")}
    if run.get("status") != "completed" or run.get("conclusion") != "success":
        return result
    jobs = complete_page(fetch(f"actions/runs/{run_id}/attempts/{attempt}/jobs?per_page=100"), "jobs")
    result["jobs"] = []
    for job_name, step_names in WORKFLOWS[name][1].items():
        matches = [job for job in jobs if job.get("name") == job_name]
        if len(matches) != 1:
            return result
        job = matches[0]
        if (job.get("run_id") != run_id or job.get("run_attempt") != attempt
                or job.get("head_sha") != sha or job.get("status") != "completed"
                or job.get("conclusion") != "success"):
            return result
        steps = job.get("steps", [])
        for step_name in step_names:
            found = [step for step in steps if step.get("name") == step_name]
            if len(found) != 1 or found[0].get("conclusion") != "success":
                return result
        result["jobs"].append({"id": job["id"], "name": job_name, "steps": step_names})
    result["status"] = "observed_success"
    return result


def collect(sha, mapping, fetch=api):
    if not SHA.fullmatch(sha):
        raise AuditError("expected exact lowercase source SHA")
    runs = complete_page(fetch(f"actions/runs?head_sha={sha}&per_page=100"), "workflow_runs")
    return {"source_sha": sha, "repository": REPO,
            "workflow_observations": {name: observe(name, sha, runs, fetch) for name in WORKFLOWS},
            "candidate_mapping": mapping,
            "unmapped": sorted(ac for ac, tests in mapping.items() if not tests),
            "independent_approval_required": True,
            "release_authorized": False,
            "note": "Candidate links only; no individual test result or AC PASS inferred."}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-sha", required=True)
    args = parser.parse_args()
    try:
        require_clean_source(args.source_sha)
        mapping = validate_mapping(parse_evidence(MAPPING.read_text(encoding="utf-8")),
                                   matrix_p0(MATRIX.read_text(encoding="utf-8")))
        verify_candidate_sources(mapping, ROOT / "Packages/WorktimeDomain/Tests")
        report = collect(args.source_sha, mapping)
        print(json.dumps(report, ensure_ascii=False, indent=2))
    except (OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError) as exc:
        print(f"Evidence collection blocked: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
