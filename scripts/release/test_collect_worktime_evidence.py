"""Offline contract checks; no GitHub token or network required."""
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from audit_worktime_release import AuditError, MATRIX, ROOT, matrix_p0, parse_evidence
from collect_worktime_evidence import (
    MAPPING, REPO, WORKFLOWS, collect, observe, require_clean_source, validate_mapping,
    verify_candidate_sources,
)

SHA = "a" * 40
NAME = "Tests"


def run(**overrides):
    return {"id": 1, "run_attempt": 1, "name": NAME,
            "path": ".github/workflows/tests.yml", "head_sha": SHA,
            "head_branch": "main", "event": "push", "status": "completed",
            "conclusion": "success", "repository": {"full_name": REPO},
            "head_repository": {"full_name": REPO}, **overrides}


def jobs():
    return [{"id": i, "run_id": 1, "run_attempt": 1, "head_sha": SHA,
             "name": name, "status": "completed", "conclusion": "success",
             "steps": [{"name": step, "conclusion": "success"} for step in steps]}
            for i, (name, steps) in enumerate(WORKFLOWS[NAME][1].items(), 10)]


def page(rows):
    return {"total_count": len(rows), "jobs": rows}


class CollectorTests(unittest.TestCase):
    def test_success_is_observation_not_pass(self):
        result = observe(NAME, SHA, [run()], lambda _: page(jobs()))
        self.assertEqual(result["status"], "observed_success")
        self.assertEqual(len(result["jobs"]), 2)

    def test_wrong_sha_branch_event_or_repo_are_ignored(self):
        for change in ({"head_sha": "b" * 40}, {"head_branch": "dev"},
                       {"event": "pull_request"}, {"path": ".github/workflows/other.yml"},
                       {"head_repository": {"full_name": "other/repo"}}):
            with self.subTest(change=change):
                self.assertEqual(observe(NAME, SHA, [run(**change)]), {"status": "missing"})

    def test_latest_failure_not_hidden(self):
        result = observe(NAME, SHA, [run(), run(id=2, conclusion="failure")])
        self.assertEqual(result["run_id"], 2)
        self.assertEqual(result["status"], "not_successful")

    def test_skipped_step_or_wrong_attempt_not_successful(self):
        for change in ({"steps": []}, {"run_attempt": 2}, {"head_sha": "b" * 40},
                       {"conclusion": "skipped"}):
            rows = jobs()
            rows[0].update(change)
            self.assertEqual(observe(NAME, SHA, [run()], lambda _: page(rows))["status"],
                             "not_successful")

    def test_incomplete_page_rejected(self):
        with self.assertRaises(AuditError):
            observe(NAME, SHA, [run()], lambda _: {"total_count": 10, "jobs": jobs()})

    def test_repository_candidate_declarations_exist(self):
        mapping = validate_mapping(parse_evidence(MAPPING.read_text(encoding="utf-8")),
                                   matrix_p0(MATRIX.read_text(encoding="utf-8")))
        verify_candidate_sources(mapping, ROOT / "Packages/WorktimeDomain/Tests")

    def test_missing_and_ambiguous_declarations_fail_closed(self):
        mapping = {"AC-01": [{"suite": "Example", "test": "named test"}]}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with self.assertRaises(AuditError):
                verify_candidate_sources(mapping, root)
            source = root / "Example.swift"
            source.write_text("struct Example { func `different test`() {} }", encoding="utf-8")
            with self.assertRaises(AuditError):
                verify_candidate_sources(mapping, root)
            source.write_text("struct Example { func `named test`() {} }", encoding="utf-8")
            verify_candidate_sources(mapping, root)
            (root / "other").mkdir()
            (root / "other/Example.swift").write_text(source.read_text(encoding="utf-8"), encoding="utf-8")
            with self.assertRaises(AuditError):
                verify_candidate_sources(mapping, root)

    def test_checkout_binding_rejects_mismatch_or_dirty_inputs(self):
        with patch("collect_worktime_evidence.subprocess.check_output", return_value="b" * 40):
            with self.assertRaises(AuditError):
                require_clean_source(SHA)
        with patch("collect_worktime_evidence.subprocess.check_output",
                   side_effect=[SHA + "\n", " M docs/SchneeWorktime/ACCEPTANCE_TEST_MAPPING.json\n"]):
            with self.assertRaises(AuditError):
                require_clean_source(SHA)
        with patch("collect_worktime_evidence.subprocess.check_output", side_effect=[SHA + "\n", ""]):
            require_clean_source(SHA)

    def test_mapping_exact_coverage_and_no_auto_pass(self):
        mapping = validate_mapping({"schema_version": 1, "p0": {"AC-01": []}}, {"AC-01"})
        report = collect(SHA, mapping, lambda _: {"total_count": 0, "workflow_runs": []})
        self.assertFalse(report["release_authorized"])
        self.assertEqual(report["unmapped"], ["AC-01"])
        with self.assertRaises(AuditError):
            validate_mapping({"schema_version": 1, "p0": {}}, {"AC-01"})


if __name__ == "__main__":
    unittest.main()
