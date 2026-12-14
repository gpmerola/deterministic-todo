import json
import shutil
import tempfile
import unittest
from pathlib import Path

import ai_ignore


class AiIgnoreTest(unittest.TestCase):
    def _tree(self) -> Path:
        root = Path(tempfile.mkdtemp())
        self.addCleanup(lambda: shutil.rmtree(root))
        (root / '.aiignore').write_text('# nota\n/build/\n*.g.dart\n.dart_tool/\n/supabase/config.json\n\n', encoding='utf-8')
        (root / 'AGENTS.md').write_text('# Regole\n', encoding='utf-8')
        return root

    def test_write_makes_every_copy_current(self):
        root = self._tree()
        self.assertEqual(ai_ignore.stale(root), ['.geminiignore', '.claude/settings.json', 'AGENTS.md'])
        ai_ignore.write(root)
        self.assertEqual(ai_ignore.stale(root), [])
        self.assertIn('/build/\n*.g.dart\n.dart_tool/\n', (root / '.geminiignore').read_text())
        deny = json.loads((root / '.claude/settings.json').read_text())['permissions']['deny']
        self.assertEqual(deny, ['Read(/build/**)', 'Read(*.g.dart)', 'Read(**/.dart_tool/**)', 'Read(/supabase/config.json)'])
        self.assertIn('- `*.g.dart`', (root / 'AGENTS.md').read_text())

    def test_changed_source_is_detected_and_other_settings_kept(self):
        root = self._tree()
        (root / '.claude').mkdir()
        (root / '.claude/settings.json').write_text(
            json.dumps({'permissions': {'deny': ['Bash(rm:*)', 'Read(/old/**)']}, 'model': 'x'}))
        ai_ignore.write(root)
        (root / '.aiignore').write_text('/build/\n', encoding='utf-8')
        self.assertEqual(ai_ignore.stale(root), ['.geminiignore', '.claude/settings.json', 'AGENTS.md'])
        ai_ignore.write(root)
        settings = json.loads((root / '.claude/settings.json').read_text())
        self.assertEqual(settings['model'], 'x')
        self.assertEqual(settings['permissions']['deny'], ['Bash(rm:*)', 'Read(/build/**)'])
        self.assertEqual((root / 'AGENTS.md').read_text().count('ai-ignore:begin'), 1)


if __name__ == '__main__':
    unittest.main()
