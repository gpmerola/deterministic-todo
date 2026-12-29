import shutil
import tempfile
import unittest
from pathlib import Path

import check_ci

SHA = "a" * 40
GOOD = f"""jobs:
  build:
    steps:
      - uses: actions/checkout@{SHA} # v5.1.0
      - name: Read Flutter version
        id: flutter_version
        run: echo "version=$(tr -d '[:space:]' < .flutter-version)" >> "$GITHUB_OUTPUT"
      - name: Setup Flutter
        uses: subosito/flutter-action@{SHA} # v2.23.0
        with:
          flutter-version: ${{{{ steps.flutter_version.outputs.version }}}}
"""
DEPENDABOT = """version: 2
updates:
  - package-ecosystem: github-actions
    schedule:
      interval: weekly
    groups:
      all:
        patterns: ["*"]
  - package-ecosystem: pub
    schedule:
      interval: weekly
"""


class CheckCiTest(unittest.TestCase):
    def _tree(self, workflow=GOOD, version="3.44.7\n", dependabot=DEPENDABOT) -> Path:
        root = Path(tempfile.mkdtemp())
        self.addCleanup(lambda: shutil.rmtree(root))
        (root / ".github" / "workflows").mkdir(parents=True)
        (root / ".github" / "workflows" / "verify.yml").write_text(workflow)
        if version is not None:
            (root / ".flutter-version").write_text(version)
        if dependabot is not None:
            (root / ".github" / "dependabot.yml").write_text(dependabot)
        return root

    def test_good_configuration_passes(self):
        self.assertEqual(check_ci.problems(self._tree()), [])

    def test_tag_and_branch_references_are_rejected(self):
        for reference in ("v5", "main", "v5.1.0", "abc1234"):
            workflow = GOOD.replace(f"actions/checkout@{SHA} # v5.1.0", f"actions/checkout@{reference}")
            found = check_ci.problems(self._tree(workflow))
            self.assertEqual(len(found), 1, reference)
            self.assertIn("not pinned to a commit SHA", found[0])

    def test_sha_without_version_comment_is_rejected(self):
        workflow = GOOD.replace(" # v5.1.0", "")
        self.assertIn("lacks a '# vX.Y.Z' comment", check_ci.problems(self._tree(workflow))[0])

    def test_literal_flutter_version_is_rejected(self):
        workflow = GOOD.replace("${{ steps.flutter_version.outputs.version }}", "3.44.7")
        found = check_ci.problems(self._tree(workflow))
        self.assertTrue(any("must come from .flutter-version" in item for item in found))
        self.assertTrue(any("every Flutter setup must read" in item for item in found))

    def test_version_file_must_exist_and_be_exact(self):
        self.assertIn(".flutter-version: missing", check_ci.problems(self._tree(version=None)))
        self.assertIn("is not X.Y.Z", check_ci.problems(self._tree(version="stable\n"))[0])

    def test_dependabot_must_cover_actions_and_pub_weekly_and_grouped(self):
        self.assertIn(".github/dependabot.yml: missing", check_ci.problems(self._tree(dependabot=None)))
        only_actions = DEPENDABOT.split("  - package-ecosystem: pub")[0]
        found = check_ci.problems(self._tree(dependabot=only_actions))
        self.assertIn(".github/dependabot.yml: no pub updates", found)
        self.assertIn(".github/dependabot.yml: updates must be weekly", found)
        ungrouped = DEPENDABOT.replace("    groups:\n      all:\n        patterns: [\"*\"]\n", "")
        self.assertIn(".github/dependabot.yml: updates must be grouped", check_ci.problems(self._tree(dependabot=ungrouped)))

    def test_local_action_is_allowed(self):
        workflow = GOOD + "      - uses: ./.github/actions/local\n"
        self.assertEqual(check_ci.problems(self._tree(workflow)), [])

    def test_separate_build_job_cannot_inherit_another_jobs_flutter(self):
        workflow = GOOD + "  apk:\n    steps:\n      - run: flutter build apk\n"
        self.assertIn("own SDK setup", check_ci.problems(self._tree(workflow))[0])

    def test_repository_is_clean(self):
        self.assertEqual(check_ci.problems(), [])


if __name__ == "__main__":
    unittest.main()
