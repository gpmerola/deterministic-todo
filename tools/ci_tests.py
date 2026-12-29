"""Plan PR checks from the merge diff. Unknown inputs always get the full suite."""
from __future__ import annotations

import argparse
import os
import re
import subprocess

from context import ROOT, graph, reachable

CRITICAL = re.compile(
    r"sync|outbox|convergence|database|migration|schema|backup|recurr|integrity|"
    r"fingerprint|update_service|web_release|clock|daily_reschedule|startup_budget"
)
CIVIL = re.compile(
    r"clock|date|recurr|daily_reschedule|task_planning|quick_add_parser|"
    r"agenda_(overlap|reminders|occurrence|today|creation)|calendar_service|"
    r"backup_schedule|semble_time|display_dates|evening_routine"
)
ZONES = ("Europe/London", "America/New_York", "Australia/Sydney")


def documentation(path: str) -> bool:
    return path.endswith(".md") and ("/" not in path or path.startswith("docs/"))


def git(*args: str) -> bytes:
    return subprocess.check_output(["git", *args], cwd=ROOT)


def changes(base: str | None) -> set[str]:
    if not base:
        return set()
    if not re.fullmatch("[0-9a-f]{40}", base):
        raise ValueError("Invalid base SHA")
    raw = git("diff", "--no-renames", "--name-only", "-z", base, "HEAD")
    paths = {os.fsdecode(p) for p in raw.split(b"\0") if p}
    if "pubspec.yaml" in paths:
        def without_version(ref: str) -> bytes:
            return re.sub(rb"^version: \d+\.\d+\.\d+\+\d+$", b"",
                          git("show", ref + ":pubspec.yaml"), flags=re.M)

        if without_version(base) == without_version("HEAD"):
            paths.remove("pubspec.yaml")
            paths.add("pubspec.yaml:version")
    return paths


def selection(files: dict[str, str], changed: set[str]) -> list[str]:
    tests = {p for p in files if p.startswith("test/") and p.endswith("_test.dart")}
    code = {p for p in changed if not documentation(p) and p != "pubspec.yaml:version"}
    if not code or not code <= files.keys():
        return sorted(tests)
    reverse = {p: set() for p in files}
    for path, imports in graph(files).items():
        for target in imports:
            reverse[target].add(path)
    affected = set()
    for path in code:
        covered = tests.intersection(reachable(reverse, [path]))
        if not covered:
            return sorted(tests)
        affected.update(covered)
    return sorted(affected | {p for p in tests if CRITICAL.search(p)})


def partition(tests: list[str], index: int, count: int) -> list[str]:
    if not 0 <= index < count:
        raise ValueError("Invalid shard")
    subset = tests[index::count]
    if not subset:
        raise ValueError("Empty test selection")
    return subset


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--base")
    parser.add_argument("--plan", action="store_true")
    parser.add_argument("--zone", choices=ZONES)
    parser.add_argument("--shard", type=int, default=0)
    parser.add_argument("--count", type=int, default=1)
    args = parser.parse_args()
    changed = changes(args.base)
    if args.plan:
        docs = bool(changed) and all(map(documentation, changed))
        print(f"docs={str(docs).lower()}")
        return
    files = {
        p.relative_to(ROOT).as_posix(): p.read_text(encoding="utf-8")
        for folder in ("lib", "test") for p in (ROOT / folder).rglob("*.dart")
        if not p.name.endswith((".g.dart", ".freezed.dart"))
        and "generated_migrations" not in p.parts
    }
    if args.zone:
        tests = sorted(p for p in files if p.startswith("test/")
                       and p.endswith("_test.dart") and CIVIL.search(p))
    else:
        tests = selection(files, changed)
    subset = partition(tests, args.shard, args.count)
    print(f"Flutter: {len(subset)} of {len(tests)} selected files", flush=True)
    env = os.environ.copy()
    if args.zone:
        env["TZ"] = args.zone
    subprocess.run(["flutter", "test", "--no-pub", *subset], cwd=ROOT,
                   check=True, env=env)


if __name__ == "__main__":
    main()
