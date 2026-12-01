"""Prepare a verified same-run Worktime RC draft without executing archive content."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import stat
import zipfile
from pathlib import Path

from verify_worktime_candidate import verify, unique_object
from build_worktime_bundle import APP_NAME, VERSION_PATTERN

MAX_ARCHIVE = 128 * 1024 * 1024
MAX_METADATA = 16 * 1024


def read_json(path: Path) -> dict:
    if path.stat().st_size > MAX_METADATA:
        raise ValueError("Metadata too large")
    result = json.loads(path.read_bytes(), object_pairs_hook=unique_object)
    if not isinstance(result, dict):
        raise ValueError("Expected JSON object")
    return result


def prepare(archive: Path, identity: dict, directory: Path, version: str, sha: str) -> None:
    if not re.fullmatch(VERSION_PATTERN, version) or not re.fullmatch(r"[0-9a-f]{40}", sha):
        raise ValueError("Invalid candidate identity")
    size = archive.stat().st_size
    if not 0 < size <= MAX_ARCHIVE or identity.get("sizeInBytes") != size:
        raise ValueError("Unexpected artifact size")
    with archive.open("rb") as source:
        digest = "sha256:" + hashlib.file_digest(source, "sha256").hexdigest()
    if identity.get("artifactDigest") != digest or identity.get("sourceSHA") != sha:
        raise ValueError("Artifact identity mismatch")
    names = {f"{APP_NAME}-{version}-macos-{arch}-adhoc.zip" for arch in ("arm64", "x86_64")}
    with zipfile.ZipFile(archive) as zipped:
        members = zipped.infolist()
        actual = {member.filename for member in members}
        if len(members) != 3 or len(actual) != 3 or actual - names != {"candidate.json", "SHA256SUMS"}:
            raise ValueError("Unexpected archive member set")
        for member in members:
            mode = stat.S_IFMT(member.external_attr >> 16)
            limit = MAX_ARCHIVE if member.filename in names else MAX_METADATA
            if member.is_dir() or mode not in (0, stat.S_IFREG) or not 0 < member.file_size <= limit:
                raise ValueError("Unsafe archive member")
        directory.mkdir(mode=0o700, parents=False, exist_ok=False)
        for member in members:
            # Exact filenames above prohibit traversal; no extraction of the inner application ZIP.
            with zipped.open(member) as source, (directory / member.filename).open("xb") as target:
                remaining = member.file_size
                while remaining:
                    chunk = source.read(min(65536, remaining))
                    if not chunk:
                        raise ValueError("Truncated archive member")
                    target.write(chunk)
                    remaining -= len(chunk)
                if source.read(1):
                    raise ValueError("Unexpected archive member length")
    verify(directory, version, sha)


def verify_release(release: dict, directory: Path, version: str, sha: str, tag: str) -> None:
    verify(directory, version, sha)
    if not re.fullmatch(r"v" + re.escape(version) + r"-rc\.[1-9][0-9]*\.[1-9][0-9]*", tag):
        raise ValueError("Invalid RC tag")
    if (release.get("isDraft") is not True or release.get("isPrerelease") is not True
            or release.get("targetCommitish") != sha or release.get("tagName") != tag):
        raise ValueError("Unexpected release identity or publication state")
    assets = release.get("assets")
    expected = {path.name: path.stat().st_size for path in directory.iterdir()}
    if not isinstance(assets, list) or len(assets) != len(expected):
        raise ValueError("Unexpected release asset count")
    found = {}
    for asset in assets:
        if not isinstance(asset, dict) or asset.get("name") in found:
            raise ValueError("Invalid or duplicate release asset")
        found[asset.get("name")] = asset.get("size")
    if found != expected:
        raise ValueError("Release asset size or name mismatch")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--identity", type=Path)
    parser.add_argument("--verify-release", type=Path)
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--source-sha", required=True)
    parser.add_argument("--tag")
    args = parser.parse_args()
    if args.verify_release:
        if not args.tag or args.archive or args.identity:
            parser.error("Expected release metadata and tag only")
        verify_release(read_json(args.verify_release), args.directory, args.version, args.source_sha, args.tag)
        print("RC draft identity and uploaded asset names/sizes verified.")
    else:
        if not args.archive or not args.identity or args.tag:
            parser.error("Expected artifact archive and identity")
        prepare(args.archive, read_json(args.identity), args.directory, args.version, args.source_sha)
        print("Exact RC artifact bytes verified for draft registration.")


if __name__ == "__main__":
    main()
