"""Verify candidate artifact identity and bytes without extracting or running it."""
import argparse
import hashlib
import json
import re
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


def verify(directory: Path, version: str, source_sha: str) -> None:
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


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--source-sha", required=True)
    args = parser.parse_args()
    verify(args.directory, args.version, args.source_sha)
    print("Candidate identity and archive digest verified (not release approval).")


if __name__ == "__main__":
    main()
