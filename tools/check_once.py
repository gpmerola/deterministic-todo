"""Runs `make check` only when the code changed since the last green run.

The release flow used to repeat the full local check right before
publishing even when nothing had changed since it last passed (build 354).
The key is the commit plus the uncommitted diff and untracked files, so any
change, staged or not, runs the check again. The stamp lives in build/,
which is ignored by Git.
"""

from __future__ import annotations

import hashlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STAMP = ROOT / "build" / ".last_green_check"


def _git(*args: str) -> bytes:
    return subprocess.run(
        ["git", *args], cwd=ROOT, check=True, capture_output=True
    ).stdout


def tree_key(head: bytes, diff: bytes, untracked: bytes) -> str:
    digest = hashlib.sha256()
    for part in (head, diff, untracked):
        digest.update(len(part).to_bytes(8, "big"))
        digest.update(part)
    return digest.hexdigest()


def current_key() -> str:
    return tree_key(
        _git("rev-parse", "HEAD"),
        _git("diff", "HEAD", "--binary"),
        _git("ls-files", "--others", "--exclude-standard"),
    )


def main() -> int:
    key = current_key()
    if STAMP.is_file() and STAMP.read_text(encoding="utf-8").strip() == key:
        print("make check already green for this exact tree: skipped.")
        return 0
    result = subprocess.run(["make", "check"], cwd=ROOT)
    if result.returncode == 0:
        STAMP.parent.mkdir(parents=True, exist_ok=True)
        STAMP.write_text(key + "\n", encoding="utf-8")
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
