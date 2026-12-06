"""Verify candidate artifact identity and bytes; optionally inspect an extracted bundle without launching it."""
import argparse
import hashlib
import json
import plistlib
import re
import subprocess
import sys
import zipfile
from pathlib import Path

from build_worktime_bundle import APP_NAME, BUNDLE_ID, VERSION_PATTERN

MAX_METADATA = 16 * 1024


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate candidate manifest key")
        result[key] = value
    return result


def read_small(path: Path) -> bytes:
    if path.is_symlink() or not path.is_file():
        raise ValueError("Expected a regular metadata file")
    with path.open("rb") as source:
        data = source.read(MAX_METADATA + 1)
    if len(data) > MAX_METADATA:
        raise ValueError("Candidate metadata exceeds size bound")
    return data


def verify(directory: Path, version: str, source_sha: str, expected_sha256: str | None = None) -> dict:
    if expected_sha256 is not None and not re.fullmatch(r"[0-9a-f]{64}", expected_sha256):
        raise ValueError("Expected an independently obtained SHA256 digest")
    if not re.fullmatch(VERSION_PATTERN, version) or not re.fullmatch(r"[0-9a-f]{40}", source_sha):
        raise ValueError("Expected canonical version and source SHA")
    if directory.is_symlink() or not directory.is_dir():
        raise ValueError("Expected a candidate directory")
    manifest = json.loads(read_small(directory / "candidate.json"), object_pairs_hook=unique_object)
    if not isinstance(manifest, dict):
        raise ValueError("Expected candidate manifest object")
    arch = manifest.get("architecture")
    checksum = manifest.get("sha256")
    if arch not in ("arm64", "x86_64") or not isinstance(checksum, str) or not re.fullmatch(r"[0-9a-f]{64}", checksum):
        raise ValueError("Invalid architecture or digest")
    name = f"{APP_NAME}-{version}-macos-{arch}-adhoc.zip"
    expected = {
        "schema_version": 1,
        "source_sha": source_sha,
        "app_version": version,
        "bundle_id": BUNDLE_ID,
        "architecture": arch,
        "minimum_macos": "15.0",
        "signing": "ad-hoc",
        "notarized": False,
        "archive": name,
        "sha256": checksum,
    }
    if manifest != expected or type(manifest["schema_version"]) is not int or manifest["notarized"] is not False:
        raise ValueError("Candidate manifest identity mismatch")
    if {item.name for item in directory.iterdir()} != {name, "candidate.json", "SHA256SUMS"}:
        raise ValueError("Unexpected or missing candidate files")
    expected_sums = f"{checksum}  {name}\n".encode("ascii")
    if read_small(directory / "SHA256SUMS") != expected_sums:
        raise ValueError("Candidate checksum file mismatch")
    archive = directory / name
    if archive.is_symlink() or not archive.is_file() or archive.stat().st_size == 0:
        raise ValueError("Expected nonempty regular archive")
    with archive.open("rb") as source:
        actual = hashlib.file_digest(source, "sha256").hexdigest()
    if actual != checksum:
        raise ValueError("Candidate archive digest mismatch")
    if expected_sha256 is not None and actual != expected_sha256:
        raise ValueError("Candidate differs from independently pinned archive digest")
    return manifest


def verify_extracted_bundle(directory: Path, bundle: Path, manifest: dict) -> None:
    """Validate an already extracted bundle without launching or modifying it."""
    if sys.platform != "darwin":
        raise ValueError("Extracted bundle verification requires macOS")
    if bundle.name != f"{APP_NAME}.app" or bundle.is_symlink() or not bundle.is_dir():
        raise ValueError("Expected a regular SchneeWorktime.app directory")
    contents = bundle / "Contents"
    macos = contents / "MacOS"
    if any(path.is_symlink() or not path.is_dir() for path in (contents, macos)):
        raise ValueError("Unexpected bundle directory or symlink")
    plist = contents / "Info.plist"
    binary = macos / APP_NAME
    if any(path.is_symlink() or not path.is_file() for path in (plist, binary)):
        raise ValueError("Expected regular bundle metadata and executable")
    metadata = plistlib.loads(read_small(plist))
    expected = {
        "CFBundleIdentifier": BUNDLE_ID,
        "CFBundleExecutable": APP_NAME,
        "CFBundleShortVersionString": manifest["app_version"],
        "CFBundleVersion": manifest["app_version"],
        "LSMinimumSystemVersion": manifest["minimum_macos"],
        "CFBundlePackageType": "APPL",
    }
    if not isinstance(metadata, dict) or any(metadata.get(k) != v for k, v in expected.items()):
        raise ValueError("Extracted bundle metadata mismatch")
    # Compare exact bytes against the verified ZIP, not just its plist version.
    with zipfile.ZipFile(directory / manifest["archive"]) as archive:
        for path in (plist, binary):
            name = f"{bundle.name}/{path.relative_to(bundle).as_posix()}"
            members = [member for member in archive.infolist() if member.filename == name]
            if len(members) != 1 or members[0].file_size != path.stat().st_size:
                raise ValueError("Extracted bundle member mismatch")
            with archive.open(members[0]) as archived, path.open("rb") as local:
                if hashlib.file_digest(archived, "sha256").digest() != hashlib.file_digest(local, "sha256").digest():
                    raise ValueError("Extracted bundle bytes differ from candidate")
    arch = subprocess.check_output(["/usr/bin/lipo", "-archs", str(binary.resolve())], text=True).strip()
    if arch != manifest["architecture"]:
        raise ValueError("Extracted architecture mismatch")
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--verbose=2", str(bundle.resolve())], check=True)
    signature = subprocess.run(
        ["/usr/bin/codesign", "--display", "--verbose=4", str(bundle.resolve())],
        check=True, capture_output=True, text=True,
    )
    if "Signature=adhoc" not in signature.stderr.splitlines():
        raise ValueError("Expected an ad-hoc signature")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--source-sha", required=True)
    parser.add_argument("--expected-archive-sha256", help="independent trusted archive SHA256 (64 lowercase hex)")
    parser.add_argument("--bundle", type=Path, help="already extracted .app; requires independent archive digest")
    args = parser.parse_args()
    if args.bundle is not None and args.expected_archive_sha256 is None:
        parser.error("--bundle requires --expected-archive-sha256")
    manifest = verify(args.directory, args.version, args.source_sha, args.expected_archive_sha256)
    print("Candidate identity and archive digest verified (not release approval).")
    if args.bundle is not None:
        verify_extracted_bundle(args.directory, args.bundle, manifest)
        print("Extracted metadata, executable, architecture and ad-hoc signature verified; app not launched.")


if __name__ == "__main__":
    main()
