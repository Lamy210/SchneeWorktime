"""Offline contract checks; no GitHub token or network required."""
import unittest

from audit_worktime_release import AuditError
from collect_worktime_evidence import REPO, WORKFLOWS, collect, observe, validate_mapping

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

    def test_mapping_exact_coverage_and_no_auto_pass(self):
        mapping = validate_mapping({"schema_version": 1, "p0": {"AC-01": []}}, {"AC-01"})
        report = collect(SHA, mapping, lambda _: {"total_count": 0, "workflow_runs": []})
        self.assertFalse(report["release_authorized"])
        self.assertEqual(report["unmapped"], ["AC-01"])
        with self.assertRaises(AuditError):
            validate_mapping({"schema_version": 1, "p0": {}}, {"AC-01"})


if __name__ == "__main__":
    unittest.main()
