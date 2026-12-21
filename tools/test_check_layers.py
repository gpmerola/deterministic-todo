import tempfile
import unittest
from pathlib import Path

import check_layers
import check_unused


def write(root: Path, path: str, text: str) -> None:
    file = root / path
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_text(text, encoding="utf-8")


class CheckLayersTest(unittest.TestCase):
    def test_rules(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write(root, "lib/domain/a.dart", "import 'package:flutter/material.dart';\nimport '../data/x.dart';\nimport 'b.dart';\n")
            write(root, "lib/data/x.dart", "import '../ui/y.dart';\nimport '../services/s.dart';\n")
            write(root, "lib/ui/y.dart", "import 'package:supabase_flutter/supabase_flutter.dart';\nimport 'views/agenda_view.dart';\n")
            write(root, "lib/ui/optional_settings.dart", "import '../services/agenda_service.dart';\n")
            write(root, "lib/services/s.dart", "import 'package:supabase/supabase.dart';\n")
            found = check_layers.violations(root)
            self.assertEqual(
                [item.split(":")[0] + ":" + item.split(":")[1] for item in found],
                [
                    "lib/data/x.dart:1",
                    "lib/data/x.dart:2",
                    "lib/domain/a.dart:1",
                    "lib/domain/a.dart:2",
                    "lib/ui/y.dart:1",
                    "lib/ui/y.dart:2",
                ],
            )

    def test_repository_is_clean(self):
        self.assertEqual(check_layers.violations(), [])


class CheckUnusedTest(unittest.TestCase):
    def test_unused_and_test_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write(root, "lib/a.dart", "String used() => '';\nString dead() => '';\nint probe = 0;\nclass _Private {}\n")
            write(root, "lib/b.dart", "final x = used();\n")
            write(root, "test/a_test.dart", "void t() => probe;\n")
            notes: list[str] = []
            self.assertEqual(
                check_unused.unused(root, notes=notes),
                ["lib/a.dart: dead", "lib/b.dart: x"],
            )
            self.assertEqual(notes, ["lib/a.dart: probe (solo test)"])

    def test_repository_has_no_unused_code(self):
        self.assertEqual(check_unused.unused(), [])


if __name__ == "__main__":
    unittest.main()
