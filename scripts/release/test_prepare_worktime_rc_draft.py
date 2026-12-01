"""Fail-closed RC registration regressions using synthetic Actions ZIPs."""
import hashlib
import json
from pathlib import Path
import stat
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from prepare_worktime_rc_draft import prepare, verify_release  # noqa: E402
from build_worktime_bundle import APP_NAME, BUNDLE_ID  # noqa: E402

SHA = "a" * 40
VERSION = "1.0.0"
NAME = f"{APP_NAME}-{VERSION}-macos-arm64-adhoc.zip"
TAG = "v1.0.0-rc.1.1"


class DraftTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.archive = self.root / "outer.zip"
        self.output = self.root / "assets"
        payload = b"synthetic inner app zip"
        digest = hashlib.sha256(payload).hexdigest()
        self.members = {
            NAME: payload,
            "candidate.json": json.dumps({
                "schema_version": 1, "source_sha": SHA, "app_version": VERSION,
                "bundle_id": BUNDLE_ID, "architecture": "arm64", "minimum_macos": "15.0",
                "signing": "ad-hoc", "notarized": False, "archive": NAME, "sha256": digest,
            }).encode(),
            "SHA256SUMS": f"{digest}  {NAME}\n".encode(),
        }

    def pack(self, members=None):
        with zipfile.ZipFile(self.archive, "w") as zipped:
            for name, value in (self.members if members is None else members).items():
                zipped.writestr(name, value)
        return {
            "sizeInBytes": self.archive.stat().st_size,
            "artifactDigest": "sha256:" + hashlib.sha256(self.archive.read_bytes()).hexdigest(),
            "sourceSHA": SHA,
        }

    def extract(self, identity):
        prepare(self.archive, identity, self.output, VERSION, SHA)

    def test_exact_artifact_and_draft(self):
        self.extract(self.pack())
        release = {
            "isDraft": True, "isPrerelease": True, "targetCommitish": SHA, "tagName": TAG,
            "assets": [{"name": name, "size": len(data)} for name, data in self.members.items()],
        }
        verify_release(release, self.output, VERSION, SHA, TAG)
        for key, value in [
            ("isDraft", False), ("isPrerelease", False), ("targetCommitish", "b" * 40),
            ("tagName", "v1.0.0"), ("assets", []),
        ]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                verify_release({**release, key: value}, self.output, VERSION, SHA, TAG)

    def test_wrong_artifact_identity(self):
        identity = self.pack()
        for key, value in [("artifactDigest", "sha256:" + "b" * 64),
                           ("sourceSHA", "b" * 40), ("sizeInBytes", 1)]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.extract({**identity, key: value})
        self.assertFalse(self.output.exists())

    def test_path_traversal_or_extra_file(self):
        for name in ("../SHA256SUMS", "extra"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                self.extract(self.pack({**self.members, name: b"x"}))
        self.assertFalse(self.output.exists())

    def test_symlink_member(self):
        with zipfile.ZipFile(self.archive, "w") as zipped:
            for name, value in self.members.items():
                member = zipfile.ZipInfo(name)
                if name == NAME:
                    member.create_system = 3
                    member.external_attr = (stat.S_IFLNK | 0o777) << 16
                zipped.writestr(member, value)
        identity = {"sizeInBytes": self.archive.stat().st_size, "sourceSHA": SHA,
                    "artifactDigest": "sha256:" + hashlib.sha256(self.archive.read_bytes()).hexdigest()}
        with self.assertRaises(ValueError):
            self.extract(identity)

    def test_inner_archive_mismatch(self):
        with self.assertRaises(ValueError):
            self.extract(self.pack({**self.members, NAME: b"wrong bytes"}))

    def test_existing_output_not_overwritten(self):
        self.output.mkdir()
        sentinel = self.output / "keep"
        sentinel.write_text("keep")
        with self.assertRaises(FileExistsError):
            self.extract(self.pack())
        self.assertEqual(sentinel.read_text(), "keep")


if __name__ == "__main__":
    unittest.main()
