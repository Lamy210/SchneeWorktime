#!/usr/bin/env python3
"""Run actual SIGKILL against a synthetic child using the production recovery API."""
from __future__ import annotations

import hashlib
import signal
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PACKAGE = ROOT / "Packages/WorktimeDomain"


def snapshot(root: Path) -> dict[str, str]:
    files = sorted((root / "live").rglob("*")) + [root / "backup.json"]
    return {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in files if p.is_file()}


def run_probe(binary: Path, mode: str) -> None:
    with tempfile.TemporaryDirectory(prefix="worktime-fault-probe-") as directory:
        root = Path(directory)
        subprocess.run([str(binary), "prepare", directory], check=True, timeout=30)
        original = snapshot(root)
        child = subprocess.run([str(binary), mode, directory], check=False, timeout=30)
        if child.returncode != -signal.SIGKILL:
            raise RuntimeError(f"{mode}: expected SIGKILL, got {child.returncode}")
        if snapshot(root) != original:
            raise RuntimeError(f"{mode}: live original or archive changed")
        subprocess.run([str(binary), f"verify-{mode}", directory], check=True, timeout=30)
        if snapshot(root) != original:
            raise RuntimeError(f"{mode}: verification changed the original")
        print(f"{mode}: SIGKILL observed; isolated candidate state and original hashes verified")


def main() -> None:
    command = ["swift", "build", "--package-path", str(PACKAGE), "-c", "release",
               "--product", "WorktimeFaultProbe"]
    subprocess.run(command, check=True, timeout=600)
    bin_path = subprocess.check_output(
        ["swift", "build", "--package-path", str(PACKAGE), "-c", "release", "--show-bin-path"],
        text=True, timeout=60).strip()
    binary = Path(bin_path) / "WorktimeFaultProbe"
    for mode in ("before", "after"):
        run_probe(binary, mode)


if __name__ == "__main__":
    main()
