import json
import tempfile
import unittest
from pathlib import Path

from ai_ignore import ROOT, claude_rule, outputs, patterns


class AiIgnoreTest(unittest.TestCase):
    def test_rules(self):
        self.assertEqual(patterns('# x\n\n/a/\n b \n'), ['/a/', 'b'])
        self.assertEqual(claude_rule('/build/'), 'Read(/build/**)')
        self.assertEqual(claude_rule('/pubspec.lock'), 'Read(/pubspec.lock)')
        self.assertEqual(claude_rule('*.g.dart'), 'Read(/**/*.g.dart)')

    def test_copies_follow_the_source(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / '.aiignore').write_text('# c\n/keys/\n/a.lock\n')
            out = {p.name: t for p, t in outputs(root).items()}
            self.assertTrue(out['.geminiignore'].endswith('/keys/\n/a.lock\n'))
            deny = json.loads(out['settings.json'])['permissions']['deny']
            self.assertEqual(deny, ['Read(/keys/**)', 'Read(/a.lock)'])

    def test_secrets_stay_excluded_and_tests_stay_readable(self):
        found = patterns((ROOT / '.aiignore').read_text())
        self.assertIn('/private_release_keys/', found)
        self.assertNotIn('/test/', found)


if __name__ == '__main__':
    unittest.main()
