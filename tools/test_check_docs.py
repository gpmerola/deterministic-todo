import importlib.util
import tempfile
import unittest
from pathlib import Path


MODULE_PATH = Path(__file__).with_name("check_docs.py")
SPEC = importlib.util.spec_from_file_location("check_docs", MODULE_PATH)
assert SPEC and SPEC.loader
check_docs = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check_docs)


class CheckDocsTest(unittest.TestCase):
    def test_ignores_remote_and_anchor_links(self):
        document = check_docs.ROOT / "docs" / "README.md"
        self.assertIsNone(check_docs.local_target(document, "https://example.com/a"))
        self.assertIsNone(check_docs.local_target(document, "#section"))

    def test_resolves_relative_link_and_fragment(self):
        document = check_docs.ROOT / "docs" / "README.md"
        self.assertEqual(
            check_docs.ROOT / "README.md",
            check_docs.local_target(document, "../README.md#sviluppo"),
        )

    def test_reports_documents_missing_from_the_index(self):
        with tempfile.TemporaryDirectory() as folder:
            docs = Path(folder).resolve() / "docs"
            (docs / "operations").mkdir(parents=True)
            (docs / "operations" / "LISTED.md").write_text("# a\n", encoding="utf-8")
            (docs / "operations" / "ORPHAN.md").write_text("# b\n", encoding="utf-8")
            (docs / "README.md").write_text(
                "[a](operations/LISTED.md#part)\n", encoding="utf-8"
            )
            self.assertEqual(["operations/ORPHAN.md"], check_docs.unindexed(docs))

    def test_repository_index_is_complete(self):
        self.assertEqual([], check_docs.unindexed())


if __name__ == "__main__":
    unittest.main()
