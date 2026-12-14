"""Keeps the AI ignore lists of Gemini, Claude and Codex equal to .aiignore.

.aiignore (gitignore syntax) is the only source. `write` regenerates
.geminiignore, the Read deny rules in .claude/settings.json and the marked
section of AGENTS.md; `check` (default) fails if any copy is stale.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = '.aiignore'
GEMINI = '.geminiignore'
CLAUDE = '.claude/settings.json'
AGENTS = 'AGENTS.md'
BEGIN = '<!-- ai-ignore:begin (generato da tools/ai_ignore.py, non modificare) -->'
END = '<!-- ai-ignore:end -->'
HEADER = '# Generato da tools/ai_ignore.py da .aiignore: non modificare a mano.\n'


def patterns(root: Path = ROOT) -> list[str]:
    lines = (root / SOURCE).read_text(encoding='utf-8').splitlines()
    return [line.strip() for line in lines if line.strip() and not line.lstrip().startswith('#')]


def claude_rule(pattern: str) -> str:
    # Folders get an explicit /** so every file inside is blocked; an
    # unanchored folder (.dart_tool/) matches at any depth, like in .gitignore.
    if not pattern.endswith('/'):
        return f'Read({pattern})'
    path = pattern.rstrip('/')
    if not path.startswith('/'):
        path = '**/' + path
    return f'Read({path}/**)'


def gemini_text(items: list[str]) -> str:
    return HEADER + ''.join(f'{p}\n' for p in items)


def claude_text(items: list[str], current: str | None) -> str:
    settings = json.loads(current) if current else {}
    permissions = settings.setdefault('permissions', {})
    ours = {claude_rule(p) for p in items}
    old = [r for r in permissions.get('deny', []) if not r.startswith('Read(') or r in ours]
    kept = [r for r in old if not r.startswith('Read(')]
    permissions['deny'] = kept + [claude_rule(p) for p in items]
    return json.dumps(settings, indent=2, ensure_ascii=False) + '\n'


def agents_text(items: list[str], current: str) -> str:
    block = (
        f'{BEGIN}\n'
        'Non leggere né indicizzare questi percorsi (fonte unica `.aiignore`; '
        'Gemini e Claude li bloccano già con `.geminiignore` e `.claude/settings.json`, '
        'Codex non ha un file di esclusione e segue questa lista). Si leggono solo '
        'se il compito li riguarda direttamente, per esempio una migrazione dello schema.\n\n'
        + ''.join(f'- `{p}`\n' for p in items)
        + f'{END}'
    )
    if BEGIN in current and END in current:
        head, rest = current.split(BEGIN, 1)
        return head + block + rest.split(END, 1)[1]
    return current.rstrip('\n') + '\n\n## File esclusi dagli assistenti AI\n\n' + block + '\n'


def expected(root: Path = ROOT) -> dict[str, str]:
    items = patterns(root)
    claude = root / CLAUDE
    return {
        GEMINI: gemini_text(items),
        CLAUDE: claude_text(items, claude.read_text(encoding='utf-8') if claude.exists() else None),
        AGENTS: agents_text(items, (root / AGENTS).read_text(encoding='utf-8')),
    }


def stale(root: Path = ROOT) -> list[str]:
    out = []
    for name, text in expected(root).items():
        path = root / name
        if not path.exists() or path.read_text(encoding='utf-8') != text:
            out.append(name)
    return out


def write(root: Path = ROOT) -> None:
    for name, text in expected(root).items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding='utf-8')


def main(argv: list[str]) -> int:
    if argv[1:] == ['write']:
        write()
        return 0
    bad = stale()
    if bad:
        print('Copie di .aiignore non aggiornate: ' + ', '.join(bad))
        print('Esegui: python3 tools/ai_ignore.py write')
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
