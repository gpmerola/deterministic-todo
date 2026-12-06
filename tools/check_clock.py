#!/usr/bin/env python3
"""Fail when app code reads the system time outside the injectable clock.

`lib/domain/clock.dart` (`AppClock`) is the only file allowed to call
`DateTime.now`. Everything else uses `AppClock.now()`, `AppClock.nowUtc()`
or a `DateTime Function()` parameter defaulting to them, so tests can pin
daylight saving changes, leap days and time zones.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ALLOWED = {"lib/domain/clock.dart"}
# DateTime.now(), the DateTime.now tear-off and DateTime.timestamp().
FORBIDDEN = re.compile(r"\bDateTime\s*\.\s*(now|timestamp)\b")


def strip_comments(source: str) -> str:
    """Blank out comments and string literals, keeping line numbers.

    A small scanner is enough here: it understands `//`, `/* */` (nested, as
    in Dart) and single, double and triple quoted strings, raw or not.
    """
    out: list[str] = []
    i, n = 0, len(source)
    while i < n:
        two = source[i : i + 2]
        if two == "//":
            end = source.find("\n", i)
            end = n if end == -1 else end
            out.append(" " * (end - i))
            i = end
        elif two == "/*":
            depth, j = 1, i + 2
            while j < n and depth:
                if source[j : j + 2] == "/*":
                    depth, j = depth + 1, j + 2
                elif source[j : j + 2] == "*/":
                    depth, j = depth - 1, j + 2
                else:
                    j += 1
            out.append("".join("\n" if c == "\n" else " " for c in source[i:j]))
            i = j
        elif source[i] in "'\"":
            raw = i > 0 and source[i - 1] == "r"
            quote = source[i] * 3 if source[i : i + 3] == source[i] * 3 else source[i]
            j = i + len(quote)
            while j < n and source[j : j + len(quote)] != quote:
                j += 2 if source[j] == "\\" and not raw else 1
            j = min(n, j + len(quote))
            literal = source[i:j]
            if not raw and "${" in literal:
                # Interpolated code is still code: keep it, to be checked.
                out.append(literal)
            else:
                out.append("".join("\n" if c == "\n" else " " for c in literal))
            i = j
        else:
            out.append(source[i])
            i += 1
    return "".join(out)


def violations(root: Path = ROOT) -> list[str]:
    found: list[str] = []
    for path in sorted((root / "lib").rglob("*.dart")):
        relative = path.relative_to(root).as_posix()
        if relative in ALLOWED:
            continue
        code = strip_comments(path.read_text(encoding="utf-8"))
        for number, line in enumerate(code.split("\n"), start=1):
            if FORBIDDEN.search(line):
                found.append(f"{relative}:{number}")
    return found


def main() -> int:
    found = violations()
    for item in found:
        print(f"{item}: use AppClock (lib/domain/clock.dart), not DateTime.now")
    if found:
        return 1
    print("check_clock: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
