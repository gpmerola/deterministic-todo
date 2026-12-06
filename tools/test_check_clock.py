import tempfile
import unittest
from pathlib import Path

import check_clock


class CheckClockTest(unittest.TestCase):
    def _tree(self, files: dict[str, str]) -> Path:
        root = Path(tempfile.mkdtemp())
        self.addCleanup(lambda: __import__("shutil").rmtree(root))
        for name, text in files.items():
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
        return root

    def test_call_tearoff_and_timestamp_are_rejected(self):
        root = self._tree(
            {
                "lib/a.dart": "final a = DateTime.now();\n",
                "lib/sub/b.dart": "f({DateTime Function() now = DateTime.now}) {}\n",
                "lib/c.dart": "\n\nfinal c = DateTime\n    .timestamp();\nfinal d = DateTime . now ();\n",
            }
        )
        self.assertEqual(
            check_clock.violations(root),
            ["lib/a.dart:1", "lib/c.dart:5", "lib/sub/b.dart:1"],
        )

    def test_clock_file_comments_and_strings_are_allowed(self):
        root = self._tree(
            {
                "lib/domain/clock.dart": "DateTime now() => DateTime.now();\n",
                "lib/a.dart": (
                    "// like DateTime.now()\n"
                    "/* DateTime.now() /* nested */ DateTime.now() */\n"
                    "/// [DateTime.now]\n"
                    "final a = 'DateTime.now()';\n"
                    'final b = "it\'s DateTime.now()";\n'
                    "final c = '''\nDateTime.now()\n''';\n"
                    "final d = r'\\DateTime.now()';\n"
                    "final e = AppClock.now();\n"
                    "final f = myDateTime.nowish;\n"
                ),
                "test/a_test.dart": "final t = DateTime.now();\n",
            }
        )
        self.assertEqual(check_clock.violations(root), [])

    def test_code_after_a_string_or_comment_is_still_checked(self):
        root = self._tree(
            {
                "lib/a.dart": "final a = 'x'; final b = DateTime.now(); // ok\n"
                "/* c */ final c = DateTime.now();\n"
            }
        )
        self.assertEqual(check_clock.violations(root), ["lib/a.dart:1", "lib/a.dart:2"])

    def test_interpolated_code_is_checked(self):
        root = self._tree({"lib/a.dart": "final a = 'at ${DateTime.now()}';\n"})
        self.assertEqual(check_clock.violations(root), ["lib/a.dart:1"])

    def test_repository_is_clean(self):
        self.assertEqual(check_clock.violations(), [])


if __name__ == "__main__":
    unittest.main()
