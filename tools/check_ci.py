#!/usr/bin/env python3
"""Keep the CI configuration reproducible.

* `.flutter-version` is the only place that names the Flutter version: every
  workflow reads it, and `--local` compares it with the installed Flutter.
* Every action is pinned to a full commit SHA followed by a `# vX.Y.Z`
  comment, so a moved tag cannot change what runs. Dependabot proposes the
  updates (`.github/dependabot.yml`); nothing is merged automatically.
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VERSION = re.compile(r"^\d+\.\d+\.\d+$")
USES = re.compile(r"^\s*(?:-\s+)?uses:\s*(\S+)(?:\s+#\s*(\S+))?\s*$")
PINNED = re.compile(r"^[\w.-]+/[\w./-]+@[0-9a-f]{40}$")
LITERAL_FLUTTER = re.compile(r"flutter-version:\s*['\"]?\d")
READ_FLUTTER = "flutter-version: ${{ steps.flutter_version.outputs.version }}"


def flutter_version(root: Path = ROOT) -> str:
    return (root / ".flutter-version").read_text(encoding="utf-8").strip()


def problems(root: Path = ROOT) -> list[str]:
    found: list[str] = []
    try:
        version = flutter_version(root)
        if not VERSION.match(version):
            found.append(f".flutter-version: '{version}' is not X.Y.Z")
    except FileNotFoundError:
        found.append(".flutter-version: missing")

    workflows = sorted((root / ".github" / "workflows").glob("*.y*ml"))
    if not workflows:
        found.append(".github/workflows: no workflow found")
    for path in workflows:
        name = f".github/workflows/{path.name}"
        text = path.read_text(encoding="utf-8")
        for number, line in enumerate(text.split("\n"), start=1):
            if LITERAL_FLUTTER.search(line):
                found.append(f"{name}:{number}: Flutter version must come from .flutter-version")
            match = USES.match(line)
            if not match:
                continue
            action, comment = match.groups()
            if action.startswith("./"):
                continue  # A local action is versioned with the repository.
            if not PINNED.match(action):
                found.append(f"{name}:{number}: {action} is not pinned to a commit SHA")
            elif not comment or not re.match(r"^v\d", comment):
                found.append(f"{name}:{number}: {action} lacks a '# vX.Y.Z' comment")
        for job in re.split(r"^  [\w-]+:\s*$", text.partition("jobs:")[2], flags=re.M):
            if re.search(r"\bflutter (?:build|analyze|test|pub)\b", job) and "subosito/flutter-action@" not in job:
                found.append(f"{name}: each Flutter job needs its own SDK setup")
        if "subosito/flutter-action@" in text:
            setups = text.count("subosito/flutter-action@")
            if text.count(READ_FLUTTER) != setups or text.count("< .flutter-version") != setups:
                found.append(f"{name}: every Flutter setup must read .flutter-version")

    dependabot = root / ".github" / "dependabot.yml"
    if not dependabot.is_file():
        found.append(".github/dependabot.yml: missing")
    else:
        text = dependabot.read_text(encoding="utf-8")
        for ecosystem in ("github-actions", "pub"):
            if not re.search(rf"package-ecosystem:\s*{ecosystem}\b", text):
                found.append(f".github/dependabot.yml: no {ecosystem} updates")
        if text.count("interval: weekly") < 2:
            found.append(".github/dependabot.yml: updates must be weekly")
        if "groups:" not in text:
            found.append(".github/dependabot.yml: updates must be grouped")
    return found


def local_problem(root: Path = ROOT) -> str | None:
    """The installed Flutter differs from the pinned one."""
    wanted = flutter_version(root)
    output = subprocess.run(
        ["flutter", "--version"], capture_output=True, text=True, check=True
    ).stdout
    match = re.search(r"Flutter (\d+\.\d+\.\d+)", output)
    installed = match.group(1) if match else "unknown"
    if installed != wanted:
        return (
            f"Flutter {installed} is installed but .flutter-version asks for "
            f"{wanted}: install that version or update the file in its own commit"
        )
    return None


def main(argv: list[str]) -> int:
    found = problems()
    if "--local" in argv and not found:
        problem = local_problem()
        if problem:
            found.append(problem)
    for item in found:
        print(item)
    if found:
        return 1
    print("check_ci: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
