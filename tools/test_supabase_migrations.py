import hashlib
import shutil
import tempfile
import unittest
from pathlib import Path

import supabase_migrations as tool

REGISTRY_BODY = "create table public.schema_migrations (name text);\n"


class SupabaseMigrationsTest(unittest.TestCase):
    def _dir(self, files: dict[str, str]) -> Path:
        root = Path(tempfile.mkdtemp())
        self.addCleanup(lambda: shutil.rmtree(root))
        for name, text in files.items():
            (root / name).write_text(text, encoding="utf-8")
        return root

    def test_a_file_without_footer_hashes_as_the_whole_file(self):
        text = "create table a ();\n"
        self.assertEqual(tool.body(text), text)
        self.assertEqual(
            tool.body_sha256(text), hashlib.sha256(text.encode()).hexdigest()
        )

    def test_stamp_is_idempotent_and_keeps_the_body_hash(self):
        once = tool.stamped(tool.REGISTRY, REGISTRY_BODY)
        self.assertEqual(tool.stamped(tool.REGISTRY, once), once)
        self.assertEqual(tool.body_sha256(once), tool.body_sha256(tool.body(once)))
        self.assertIn(tool.body_sha256(once), once)
        self.assertTrue(once.startswith(REGISTRY_BODY))

    def test_a_clean_directory_has_no_problems(self):
        root = self._dir(
            {
                "202608040001_initial.sql": "create table a ();\n",
                tool.REGISTRY: tool.stamped(tool.REGISTRY, REGISTRY_BODY),
            }
        )
        self.assertEqual(tool.problems(root), [])
        self.assertEqual(
            [name for name, _ in tool.entries(root)],
            ["202608040001_initial.sql", tool.REGISTRY],
        )

    def test_new_migrations_must_register_themselves(self):
        root = self._dir(
            {
                tool.REGISTRY: tool.stamped(tool.REGISTRY, REGISTRY_BODY),
                "202701010001_next.sql": "create table b ();\n",
                "bad-name.sql": "select 1;\n",
            }
        )
        found = tool.problems(root)
        self.assertEqual(len(found), 3, found)
        self.assertTrue(any("202701010001_next.sql: no registration" in f for f in found))
        self.assertTrue(any("bad-name.sql: name must be" in f for f in found))

    def test_stale_or_foreign_footers_are_rejected(self):
        stamped = tool.stamped(tool.REGISTRY, REGISTRY_BODY)
        edited = stamped.replace("name text", "name text, sha256 text")
        other = "202701010001_next.sql"
        root = self._dir(
            {
                tool.REGISTRY: edited,
                other: tool.stamped("202701010002_other.sql", "select 1;\n"),
                "202701010003_extra.sql": tool.stamped(
                    "202701010003_extra.sql", "select 1;\n"
                )
                + "drop table a;\n",
            }
        )
        found = tool.problems(root)
        self.assertEqual(len(found), 3, found)
        self.assertIn(f"{tool.REGISTRY}: the footer hash is stale (run stamp)", found)
        self.assertIn(f"{other}: the footer registers 202701010002_other.sql", found)
        self.assertIn(
            "202701010003_extra.sql: the footer must be only the registration call",
            found,
        )

    def test_compare_reports_missing_different_and_unknown(self):
        items = [("a.sql", "1"), ("b.sql", "2"), ("c.sql", "3")]
        rows = [
            {"name": "a.sql", "sha256": "1"},
            {"name": "b.sql", "sha256": "x"},
            {"name": "z.sql", "sha256": "9"},
        ]
        self.assertEqual(
            tool.compare(rows, items),
            {"missing": ["c.sql"], "different": ["b.sql"], "unknown": ["z.sql"]},
        )
        agree = [{"name": n, "sha256": h} for n, h in items]
        self.assertFalse(any(tool.compare(agree, items).values()))

    def test_the_repository_is_current(self):
        self.assertEqual(tool.problems(), [])
        self.assertEqual(
            tool.MANIFEST.read_text(encoding="utf-8"), tool.manifest(tool.entries())
        )


if __name__ == "__main__":
    unittest.main()
