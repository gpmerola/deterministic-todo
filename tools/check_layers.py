#!/usr/bin/env python3
"""Layers of the app stay apart (build 380).

Rules, checked on the import directives of `lib/`:

* `lib/domain/` is pure Dart: no Flutter, no Supabase, and no import of
  `data/`, `services/` or `ui/`.
* `lib/data/` and `lib/services/` never import `lib/ui/`.
* `lib/data/` never imports `lib/services/` (build 400): it reports events
  through `lib/domain/event_log.dart`.
* Supabase is reached only from `lib/data/sync/`, `lib/services/`,
  `lib/background/`, `lib/main.dart` and the shell's services scope.
* Todo screens (`lib/ui/*.dart`) do not import the Calendar
  (`lib/ui/views/agenda*`, `lib/services/agenda*`); only
  `lib/ui/optional_settings.dart`, the hub of optional integrations, may.

    python3 tools/check_layers.py
"""

from __future__ import annotations

import posixpath
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = "package:deterministic_todo/"
DIRECTIVE = re.compile(
    r"^\s*(?:import|export)\s+'([^']+)'|^\s+if\s*\(dart\.library\.\w+\)\s*'([^']+)'",
    re.M,
)
SUPABASE_ALLOWED = (
    "lib/data/sync/",
    "lib/services/",
    "lib/background/",
    "lib/main.dart",
    "lib/ui/shell/app_services_scope.dart",
)
CALENDAR_HUB = {"lib/ui/optional_settings.dart"}


def resolve(source: str, uri: str) -> str:
    if uri.startswith(PACKAGE):
        return "lib/" + uri[len(PACKAGE) :]
    if ":" in uri:
        return uri
    return posixpath.normpath(posixpath.join(posixpath.dirname(source), uri))


def rule(source: str, target: str) -> str | None:
    """Why [source] may not import [target], or None."""
    if source.startswith("lib/domain/"):
        if target.startswith("package:flutter/"):
            return "domain is pure Dart"
        if target.startswith("lib/") and not target.startswith("lib/domain/"):
            return "domain imports only domain"
    if (
        source.startswith(("lib/data/", "lib/services/"))
        and target.startswith("lib/ui/")
    ):
        return "data and services never import the UI"
    if source.startswith("lib/data/") and target.startswith("lib/services/"):
        return "data does not depend on services"
    if target.startswith(("package:supabase", "package:supabase_flutter")) and not (
        source.startswith(SUPABASE_ALLOWED)
    ):
        return "Supabase only behind data/sync and services"
    if (
        re.fullmatch(r"lib/ui/[^/]+\.dart", source)
        and source not in CALENDAR_HUB
        and re.match(r"lib/(ui/views|services)/agenda", target)
    ):
        return "Todo screens do not import the Calendar"
    return None


def violations(root: Path = ROOT) -> list[str]:
    found: list[str] = []
    for path in sorted((root / "lib").rglob("*.dart")):
        source = path.relative_to(root).as_posix()
        text = path.read_text(encoding="utf-8")
        for match in DIRECTIVE.finditer(text):
            uri = match.group(1) or match.group(2)
            why = rule(source, resolve(source, uri))
            if why:
                line = text.count("\n", 0, match.start()) + 1
                found.append(f"{source}:{line}: {uri} ({why})")
    return found


def main() -> int:
    found = violations()
    for item in found:
        print(item)
    if found:
        return 1
    print("check_layers: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
