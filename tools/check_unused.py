#!/usr/bin/env python3
"""Top-level code nobody uses (build 380).

Lists top-level classes, enums, typedefs, extensions, functions, getters and
variables of `lib/` whose name appears nowhere else in `lib/` or `test/`.
Named extensions are applied implicitly and are not listed. A name used only
by tests (a reference implementation, a cache probe) is printed as a note
and does not fail the check. Generated files are skipped. Run by
`make check`:

    python3 tools/check_unused.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

# Entry points called by the platform, not by Dart code, and names that
# only look like declarations (a GraphQL operation inside a string).
ALLOWED = {
    "main",
    "agendaBackgroundMain",
    "SembleAvailability",
}

DECLARATION = re.compile(
    r"^(?:abstract\s+|final\s+|base\s+|sealed\s+|interface\s+|mixin\s+)*"
    r"(?:class|enum|typedef|mixin)\s+([A-Za-z]\w*)"
    r"|^(?:(?:const|final|late\s+final|var)\s+)?"
    r"(?:[A-Za-z_][\w<>?, ]*\s+)?(?:get\s+)?([A-Za-z]\w*)\s*(?:\(|=>|=|;)",
    re.M,
)
KEYWORDS = {
    "import", "export", "part", "library", "return", "if", "for", "while",
    "switch", "await", "yield", "throw", "assert", "void", "dynamic",
}


def sources(root: Path, folder: str) -> dict[str, str]:
    return {
        path.relative_to(root).as_posix(): path.read_text(encoding="utf-8")
        for path in sorted((root / folder).rglob("*.dart"))
        if not path.name.endswith((".g.dart", ".freezed.dart"))
    }


def declarations(text: str) -> list[str]:
    names = []
    for match in DECLARATION.finditer(text):
        name = match.group(1) or match.group(2)
        if name and not name.startswith("_") and name not in KEYWORDS:
            names.append(name)
    return names


def unused(root: Path = ROOT, notes: list[str] | None = None) -> list[str]:
    """Names declared in lib/ and used nowhere; test-only names go to notes."""
    if notes is None:
        notes = []
    lib = sources(root, "lib")
    tests = sources(root, "test") if (root / "test").is_dir() else {}
    found: list[str] = []
    for path, text in lib.items():
        for name in sorted(set(declarations(text))):
            if name in ALLOWED:
                continue
            word = re.compile(rf"\b{re.escape(name)}\b")
            own = len(word.findall(text))
            elsewhere = sum(
                len(word.findall(other)) for p, other in lib.items() if p != path
            )
            if own > 1 or elsewhere:
                continue
            if any(word.search(other) for other in tests.values()):
                notes.append(f"{path}: {name} (solo test)")
            else:
                found.append(f"{path}: {name}")
    return found


def main() -> int:
    notes: list[str] = []
    found = unused(notes=notes)
    for item in notes:
        print(f"nota: {item}")
    for item in found:
        print(item)
    if found:
        print(f"check_unused: {len(found)} simboli inutilizzati")
        return 1
    print("check_unused: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
