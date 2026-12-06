import shutil
import tempfile
import unittest
from pathlib import Path

import check_feature_boundaries as tool


class FeatureBoundariesTest(unittest.TestCase):
    def _tree(self, files: dict[str, str]) -> Path:
        root = Path(tempfile.mkdtemp())
        self.addCleanup(lambda: shutil.rmtree(root))
        for name, text in files.items():
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
        return root

    BASE = {
        "lib/features/semble/semble.dart": "export 'domain/a.dart' show A;\n",
        "lib/features/semble/domain/a.dart": "import '../../../domain/task.dart';\nclass A {}\n",
        "lib/features/semble/ui/b.dart": "import '../domain/a.dart';\n",
        "lib/domain/task.dart": "class Task {}\n",
    }

    def test_the_public_file_and_internal_imports_are_allowed(self):
        root = self._tree(
            {
                **self.BASE,
                "lib/ui/views/agenda.dart": "import '../../features/semble/semble.dart';\n",
                "lib/main.dart": "import 'package:deterministic_todo/features/semble/semble.dart';\n",
                "test/a_test.dart": "import 'package:deterministic_todo/features/semble/domain/a.dart';\n",
            }
        )
        self.assertEqual(tool.features(root), ["semble"])
        self.assertEqual(tool.violations(root), [])

    def test_relative_package_conditional_and_part_are_rejected(self):
        root = self._tree(
            {
                **self.BASE,
                "lib/ui/views/agenda.dart": (
                    "import 'dart:async';\n"
                    "import '../../features/semble/domain/a.dart' show A;\n"
                ),
                "lib/main.dart": (
                    "import 'package:deterministic_todo/features/semble/ui/b.dart';\n"
                    "import 'x.dart'\n"
                    "    if (dart.library.js_interop) 'features/semble/domain/a.dart';\n"
                    "part 'features/semble/ui/b.dart';\n"
                ),
                "lib/x.dart": "export 'features/semble/domain/a.dart';\n",
            }
        )
        self.assertEqual(
            tool.violations(root),
            [
                "lib/main.dart:1: import lib/features/semble/semble.dart, not lib/features/semble/ui/b.dart",
                "lib/main.dart:3: import lib/features/semble/semble.dart, not lib/features/semble/domain/a.dart",
                "lib/main.dart:4: import lib/features/semble/semble.dart, not lib/features/semble/ui/b.dart",
                "lib/ui/views/agenda.dart:2: import lib/features/semble/semble.dart, not lib/features/semble/domain/a.dart",
                "lib/x.dart:1: import lib/features/semble/semble.dart, not lib/features/semble/domain/a.dart",
            ],
        )

    def test_a_folder_without_its_public_file_is_not_a_feature(self):
        root = self._tree(
            {
                "lib/features/draft/inner.dart": "class X {}\n",
                "lib/main.dart": "import 'features/draft/inner.dart';\n",
            }
        )
        self.assertEqual(tool.features(root), [])
        self.assertEqual(tool.violations(root), [])

    def test_the_repository_respects_its_boundaries(self):
        self.assertIn("semble", tool.features(tool.ROOT))
        self.assertEqual(tool.violations(), [])


if __name__ == "__main__":
    unittest.main()
