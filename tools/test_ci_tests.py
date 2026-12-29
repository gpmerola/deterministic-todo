import unittest
from unittest.mock import patch

from ci_tests import changes, documentation, partition, selection


class SelectionTest(unittest.TestCase):
    def setUp(self):
        self.files = {
            "lib/feature.dart": "part 'leaf.dart';",
            "lib/leaf.dart": "part of 'feature.dart';",
            "lib/orphan.dart": "",
            "test/helper.dart": "import 'package:deterministic_todo/feature.dart';",
            "test/example_test.dart": "import 'helper.dart';",
            "test/unrelated_test.dart": "",
            "test/sync_service_test.dart": "",
            "test/migrations/schema_history_test.dart": "",
        }

    def test_docs_only_is_narrow_and_mixed_changes_still_test(self):
        self.assertTrue(documentation("docs/operations/RELEASE.md"))
        self.assertTrue(documentation("README.md"))
        self.assertFalse(documentation("assets/readme.md"))
        self.assertFalse(documentation("docs/tool.py"))
        self.assertEqual(selection(self.files, {"docs/a.md", "lib/leaf.dart"}), [
            "test/example_test.dart", "test/migrations/schema_history_test.dart",
            "test/sync_service_test.dart",
        ])

    def test_direct_test_and_transitive_imports(self):
        for path in ("test/example_test.dart", "lib/feature.dart", "test/helper.dart"):
            cases = selection(self.files, {path})
            self.assertIn("test/example_test.dart", cases)
            self.assertIn("test/sync_service_test.dart", cases)
            self.assertNotIn("test/unrelated_test.dart", cases)

    def test_infrastructure_missing_files_and_unknown_coverage_run_everything(self):
        for paths in (set(), {"Makefile"}, {"lib/deleted.dart"}, {"lib/orphan.dart"},
                      {"pubspec.yaml"}, {"lib/leaf.dart", "lib/orphan.dart"}):
            self.assertEqual(len(selection(self.files, paths)), 4)

    def test_shards_complete_disjoint_and_nonempty(self):
        cases = selection(self.files, set())
        self.assertEqual(sorted(p for i in range(3) for p in partition(cases, i, 3)), cases)
        with self.assertRaises(ValueError):
            partition([], 0, 3)

    @patch("ci_tests.git")
    def test_version_bump_only_is_not_a_dependency_change(self, git):
        paths = b"pubspec.yaml\0lib/leaf.dart\0"
        old = b"version: 1.0.0+1\nfoo: bar"
        new = b"version: 1.0.1+2\nfoo: bar"
        git.side_effect = [paths, old, new, paths, old, new + b"2"]
        self.assertNotIn("pubspec.yaml", changes("a" * 40))
        self.assertIn("pubspec.yaml", changes("a" * 40))
