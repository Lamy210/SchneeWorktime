"""Registration must be draft-only and isolated from untrusted PRs."""
from pathlib import Path
import unittest

WORKFLOW = Path(__file__).resolve().parents[2] / ".github/workflows/worktime-release-candidate.yml"


class WorktimeDraftWorkflowTests(unittest.TestCase):
    def test_read_only_build_and_draft_only_registration(self):
        text = WORKFLOW.read_text()
        build, publish = text.split("  register-draft:\n", 1)
        self.assertIn("permissions:\n  contents: read", build)
        self.assertNotIn("contents: write", build)
        self.assertNotIn("pull_request", text)
        self.assertIn("needs: candidate", publish)
        self.assertIn("github.ref == 'refs/heads/main'", publish)
        self.assertIn("github.event_name == 'push'", publish)
        self.assertIn("ref: ${{ github.sha }}", publish)
        self.assertIn("persist-credentials: false", publish)
        self.assertIn("--draft --prerelease --latest=false", publish)
        self.assertIn('--target "$GITHUB_SHA"', publish)
        self.assertNotIn("gh release edit", publish)
        self.assertNotIn("--clobber", publish)
        self.assertNotIn("git push", publish)
        self.assertNotIn("secrets.", publish)

    def test_exact_artifact_identity_precedes_registration(self):
        text = WORKFLOW.read_text().split("  register-draft:\n", 1)[1]
        for token in (
            "needs.candidate.outputs.artifact_id", "needs.candidate.outputs.artifact_digest",
            "current_run_artifact_identity.py", "--source-sha", "--repository-id",
            "prepare_worktime_rc_draft.py", "--verify-release", "GITHUB_RUN_ATTEMPT",
        ):
            self.assertIn(token, text)
        self.assertLess(text.index("current_run_artifact_identity.py"), text.index("gh release create"))
        self.assertLess(text.index("prepare_worktime_rc_draft.py"), text.index("gh release create"))
        self.assertGreater(text.index("--verify-release"), text.index("gh release create"))


if __name__ == "__main__":
    unittest.main()
