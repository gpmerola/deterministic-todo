"""One list of paths AI assistants do not read, copied where each tool looks.

`.aiignore` is the source. Gemini CLI reads `.geminiignore` (same syntax);
Claude Code reads the `Read(...)` deny rules of `.claude/settings.json`;
Codex has no ignore file and follows the line in AGENTS.md.

    python3 tools/ai_ignore.py write   # regenerate both copies
    python3 tools/ai_ignore.py check   # fail if a copy is stale
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HEADER = '# Generato da tools/ai_ignore.py a partire da .aiignore: non modificare.\n'


def patterns(text: str) -> list[str]:
    return [
        line.strip()
        for line in text.splitlines()
        if line.strip() and not line.lstrip().startswith('#')
    ]


def claude_rule(pattern: str) -> str:
    # In project settings a leading "/" is the project root.
    path = pattern if pattern.startswith('/') else '/**/' + pattern
    return f'Read({path}**)' if path.endswith('/') else f'Read({path})'


def outputs(root: Path = ROOT) -> dict[Path, str]:
    found = patterns((root / '.aiignore').read_text(encoding='utf-8'))
    settings = {'permissions': {'deny': [claude_rule(p) for p in found]}}
    return {
        root / '.geminiignore': HEADER + '\n'.join(found) + '\n',
        root / '.claude' / 'settings.json': json.dumps(settings, indent=2) + '\n',
    }


def main(argv: list[str]) -> int:
    command = argv[1] if len(argv) > 1 else 'check'
    stale = []
    for path, text in outputs().items():
        if command == 'write':
            path.parent.mkdir(exist_ok=True)
            path.write_text(text, encoding='utf-8')
        elif not path.is_file() or path.read_text(encoding='utf-8') != text:
            stale.append(path.relative_to(ROOT).as_posix())
    if stale:
        print('Copie di .aiignore non aggiornate: ' + ', '.join(stale))
        print('Eseguire: python3 tools/ai_ignore.py write')
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
