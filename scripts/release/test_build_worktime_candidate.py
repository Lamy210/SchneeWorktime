"""Portable checks of candidate validation; macOS CI exercises the actual packaging."""
import json
import plistlib
import subprocess
import sys
import zipfile
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_worktime_candidate import digest, package  # noqa: E402
from verify_worktime_candidate import verify, verify_extracted_bundle  # noqa: E402


class WorktimeCandidateTests(unittest.TestCase):
    def test_invalid_version_and_source_rejected_before_output(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for version, sha in [("01.0.0", "a" * 40), ("0.1.0", "bad")]:
                with self.subTest(version=version, sha=sha):
                    with self.assertRaises(ValueError):
                        package(root / "binary", root / "out", version, sha)
                    self.assertFalse((root / "out").exists())

    def test_existing_output_is_never_replaced(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            binary = root / "binary"
            binary.write_bytes(b"fixture")
            output = root / "out"
            output.mkdir()
            marker = output / "keep"
            marker.write_bytes(b"original")
            with patch("build_worktime_candidate.subprocess.check_output", return_value="arm64\n"):
                with self.assertRaises(FileExistsError):
                    package(binary, output, "0.1.0", "a" * 40)
            self.assertEqual(marker.read_bytes(), b"original")

    def test_digest_uses_exact_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture"
            path.write_bytes(b"abc")
            self.assertEqual(digest(path), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")


class WorktimeCandidateVerificationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.sha = "a" * 40
        self.version = "1.0.0"
        self.archive = self.root / "SchneeWorktime-1.0.0-macos-arm64-adhoc.zip"
        self.archive.write_bytes(b"synthetic artifact bytes")
        self.metadata = {
            "schema_version": 1, "source_sha": self.sha, "app_version": self.version,
            "bundle_id": "uk.lamysnow.schneeworktime", "architecture": "arm64",
            "minimum_macos": "15.0", "signing": "ad-hoc", "notarized": False,
            "archive": self.archive.name, "sha256": digest(self.archive),
        }
        self.manifest = self.root / "candidate.json"
        self.manifest.write_text(json.dumps(self.metadata))
        self.sums = self.root / "SHA256SUMS"
        self.sums.write_text(f"{self.metadata['sha256']}  {self.archive.name}\n")

    def verify(self):
        verify(self.root, self.version, self.sha)

    def test_exact_candidate(self):
        self.verify()

    def test_independent_digest_rejects_self_consistent_substitution(self):
        pinned = self.metadata["sha256"]
        self.archive.write_bytes(b"substituted artifact")
        self.metadata["sha256"] = digest(self.archive)
        self.manifest.write_text(json.dumps(self.metadata))
        self.sums.write_text(f"{self.metadata['sha256']}  {self.archive.name}\n")
        self.verify()
        with self.assertRaisesRegex(ValueError, "independently pinned"):
            verify(self.root, self.version, self.sha, pinned)
        with self.assertRaises(ValueError):
            verify(self.root, self.version, self.sha, "wrong")
        verify(self.root, self.version, self.sha, self.metadata["sha256"])

    def test_extracted_bundle_verifies_bytes_before_invoking_system_tools(self):
        with tempfile.TemporaryDirectory() as outside:
            bundle = Path(outside) / "SchneeWorktime.app"
            binary = bundle / "Contents/MacOS/SchneeWorktime"
            binary.parent.mkdir(parents=True)
            binary.write_bytes(b"synthetic executable")
            plist = bundle / "Contents/Info.plist"
            plist.write_bytes(plistlib.dumps({
                "CFBundleIdentifier": self.metadata["bundle_id"],
                "CFBundleExecutable": "SchneeWorktime",
                "CFBundleShortVersionString": self.version,
                "CFBundleVersion": self.version,
                "LSMinimumSystemVersion": "15.0",
                "CFBundlePackageType": "APPL",
            }))
            with zipfile.ZipFile(self.archive, "w") as archive:
                for path in (plist, binary):
                    archive.write(path, f"{bundle.name}/{path.relative_to(bundle).as_posix()}")
            with patch("verify_worktime_candidate.sys.platform", "darwin"), \
                 patch("verify_worktime_candidate.subprocess.check_output", return_value="arm64\n"), \
                 patch("verify_worktime_candidate.subprocess.run") as run:
                run.return_value = subprocess.CompletedProcess([], 0, "", "Signature=adhoc\n")
                verify_extracted_bundle(self.root, bundle, self.metadata)
                self.assertEqual(run.call_count, 2)
                run.reset_mock()
                unexpected = bundle / "Contents/PlugIns"
                unexpected.mkdir()
                with self.assertRaisesRegex(ValueError, "Unexpected bundle member"):
                    verify_extracted_bundle(self.root, bundle, self.metadata)
                run.assert_not_called()
                unexpected.rmdir()
                with zipfile.ZipFile(self.archive, "a") as archive:
                    archive.writestr("SchneeWorktime.app/Contents/PlugIns/PoC.appex", b"unexpected")
                with self.assertRaisesRegex(ValueError, "Unexpected archived bundle member"):
                    verify_extracted_bundle(self.root, bundle, self.metadata)
                run.assert_not_called()
                with zipfile.ZipFile(self.archive, "w") as archive:
                    for path in (plist, binary):
                        archive.write(path, f"{bundle.name}/{path.relative_to(bundle).as_posix()}")
                for alias in ("schneeworktime.app/Contents/Info.plist", "SchneeWorktime.app"):
                    with self.subTest(alias=alias):
                        with zipfile.ZipFile(self.archive, "w") as archive:
                            for path in (plist, binary):
                                archive.write(path, f"{bundle.name}/{path.relative_to(bundle).as_posix()}")
                            archive.writestr(alias, b"unexpected")
                        with self.assertRaisesRegex(ValueError, "Unexpected archived bundle root"):
                            verify_extracted_bundle(self.root, bundle, self.metadata)
                        run.assert_not_called()
                with zipfile.ZipFile(self.archive, "w") as archive:
                    for path in (plist, binary):
                        archive.write(path, f"{bundle.name}/{path.relative_to(bundle).as_posix()}")
                    archive.writestr(f"{bundle.name}/Contents/", b"")
                    with self.assertWarns(UserWarning):
                        archive.writestr(f"{bundle.name}/Contents/", b"")
                with self.assertRaisesRegex(ValueError, "Duplicate archived bundle directory"):
                    verify_extracted_bundle(self.root, bundle, self.metadata)
                run.assert_not_called()
                with zipfile.ZipFile(self.archive, "w") as archive:
                    for path in (plist, binary):
                        archive.write(path, f"{bundle.name}/{path.relative_to(bundle).as_posix()}")
                binary.write_bytes(b"tampered executable!")
                with self.assertRaisesRegex(ValueError, "bundle"):
                    verify_extracted_bundle(self.root, bundle, self.metadata)
                run.assert_not_called()

    def test_stale_source_or_wrong_version(self):
        for version, sha in [("1.0.1", self.sha), (self.version, "b" * 40)]:
            with self.subTest(version=version, sha=sha), self.assertRaises(ValueError):
                verify(self.root, version, sha)

    def test_manifest_identity_and_types(self):
        for key, value in [
            ("archive", "../escape.zip"), ("notarized", 0), ("schema_version", True),
            ("architecture", "universal"), ("signing", "Developer ID"),
            ("bundle_id", "wrong"), ("minimum_macos", "14.0"),
        ]:
            with self.subTest(key=key):
                self.manifest.write_text(json.dumps({**self.metadata, key: value}))
                with self.assertRaises(ValueError):
                    self.verify()

    def test_duplicate_manifest_key(self):
        self.manifest.write_text(json.dumps(self.metadata)[:-1] + ', "source_sha": "' + self.sha + '"}')
        with self.assertRaises(ValueError):
            self.verify()

    def test_checksum_and_archive_tampering(self):
        original = self.sums.read_bytes()
        self.sums.write_bytes(original + b"extra\n")
        with self.assertRaises(ValueError):
            self.verify()
        self.sums.write_bytes(original)
        self.archive.write_bytes(b"modified artifact bytes")
        with self.assertRaises(ValueError):
            self.verify()

    def test_extra_file_or_symlink(self):
        extra = self.root / "extra"
        extra.write_bytes(b"unexpected")
        with self.assertRaises(ValueError):
            self.verify()
        extra.unlink()
        self.archive.rename(extra)
        self.archive.symlink_to(extra)
        # Move the target outside the candidate directory so name-set validation alone cannot detect it.
        with tempfile.TemporaryDirectory() as outside:
            target = Path(outside) / "target"
            extra.rename(target)
            self.archive.unlink()
            self.archive.symlink_to(target)
            with self.assertRaises(ValueError):
                self.verify()

    def test_archive_size_bound(self):
        with self.archive.open("wb") as output:
            output.truncate(128 * 1024 * 1024 + 1)
        with self.assertRaises(ValueError):
            self.verify()

    def test_oversized_metadata(self):
        self.manifest.write_bytes(b" " * (16 * 1024 + 1))
        with self.assertRaises(ValueError):
            self.verify()


if __name__ == "__main__":
    unittest.main()
