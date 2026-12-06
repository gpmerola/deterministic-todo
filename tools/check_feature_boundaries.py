#!/usr/bin/env python3
"""Isolated features are reached only through their one public file.

A feature lives in `lib/features/<name>/` and exposes `<name>.dart`. Code
outside the folder may import that file and nothing else from it, so what
the rest of the app depends on is exactly what the file lists. Tests are
exempt: they exercise the internals.

    python3 tools/check_feature_boundaries.py
"""

from __future__ import annotations

import posixpath
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = "package:deterministic_todo/"
DIRECTIVE = re.compile(
    r"^\s*(?:import|export|part)\s+'([^']+)'|^\s+if\s*\(dart\.library\.\w+\)\s*'([^']+)'",
    re.M,
)


def features(root: Path) -> list[str]:
    base = root / "lib" / "features"
    if not base.is_dir():
        return []
    return sorted(
        path.name
        for path in base.iterdir()
        if path.is_dir() and (path / f"{path.name}.dart").is_file()
    )


def resolve(source: str, uri: str) -> str | None:
    """Repository-relative path of an imported project file, or None."""
    if uri.startswith(PACKAGE):
        return "lib/" + uri[len(PACKAGE) :]
    if ":" in uri:
        return None
    return posixpath.normpath(posixpath.join(posixpath.dirname(source), uri))


def violations(root: Path = ROOT) -> list[str]:
    names = features(root)
    found: list[str] = []
    for path in sorted((root / "lib").rglob("*.dart")):
        source = path.relative_to(root).as_posix()
        text = path.read_text(encoding="utf-8")
        for match in DIRECTIVE.finditer(text):
            target = resolve(source, match.group(1) or match.group(2))
            if target is None:
                continue
            for name in names:
                folder = f"lib/features/{name}/"
                if (
                    target.startswith(folder)
                    and not source.startswith(folder)
                    and target != f"{folder}{name}.dart"
                ):
                    line = text.count("\n", 0, match.start(1 if match.group(1) else 2)) + 1
                    found.append(
                        f"{source}:{line}: import {folder}{name}.dart, not {target}"
                    )
    return found


def main() -> int:
    found = violations()
    for item in found:
        print(item)
    if found:
        return 1
    print(f"feature boundaries OK ({', '.join(features(ROOT))})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
