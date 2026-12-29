import hashlib
import io
import json
import tarfile
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

from release_candidate import PLATFORMS, apk_name, candidates, find_candidate, unpack, verify


class CandidateTest(unittest.TestCase):
    def setUp(self):
        self.run = dict(id=14, head_sha="abc", head_branch="main", event="push",
                        head_repository={"full_name": "example/repo"},
                        path=".github/workflows/publish-android-release.yml",
                        conclusion="success", run_attempt=1)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)

    def test_accept_only_trusted_successful_main_builds(self):
        def ids(**changes):
            return list(candidates([dict(self.run, **changes)], "example/repo", "abc"))

        self.assertEqual(ids(), [14])
        self.assertEqual(ids(event="workflow_dispatch"), [14])
        for change in (dict(head_branch="other"), dict(head_sha="def"),
                       dict(event="pull_request"), dict(head_repository={"full_name": "fork"}),
                       dict(path="other.yml"), dict(conclusion="failure"), dict(run_attempt=2)):
            self.assertEqual(ids(**change), [])

    @patch("release_candidate.api")
    def test_expired_incomplete_or_skipped_preparations_are_not_reused(self, api):
        jobs = [dict(name=name, conclusion="success")
                for name in ("build-web", "build-android", "verify", "android-tests")]
        outputs = [dict(name=name, digest="sha256:abc", expired=False,
                        workflow_run=dict(id=14, head_sha="abc"))
                   for name in ("github-pages", "android-release-1")]
        def find():
            api.side_effect = [json.dumps({"workflow_runs": [self.run]}),
                               json.dumps({"jobs": jobs}), json.dumps({"artifacts": outputs})]
            return find_candidate("example/repo", "abc", "1")

        self.assertEqual(find(), tuple(outputs))
        outputs[0]["expired"] = True
        self.assertIsNone(find())
        outputs.pop(0)
        self.assertIsNone(find())
        jobs[-1]["conclusion"] = "skipped"
        self.assertIsNone(find())

    def test_artifact_digest_and_exact_file_set(self):
        data = io.BytesIO()
        with zipfile.ZipFile(data, "w") as archive:
            archive.writestr("artifact.tar", b"archive")
        raw = data.getvalue()
        artifact = {"digest": "sha256:" + hashlib.sha256(raw).hexdigest()}
        with self.assertRaises(ValueError):
            unpack(artifact, raw + b"x", self.root / "bad", {"artifact.tar"})
        with self.assertRaises(ValueError):
            unpack(artifact, raw, self.root / "bad", {"other"})
        unpack(artifact, raw, self.root / "pages", {"artifact.tar"})
        self.assertEqual((self.root / "pages/artifact.tar").read_bytes(), b"archive")

    def test_check_web_and_every_android_digest_before_deploy(self):
        identity = dict(version="1", build=7, source_commit="abc")
        assets = self.root / "android"
        assets.mkdir()
        (self.root / "pages").mkdir()
        web = json.dumps(identity).encode()
        with tarfile.open(self.root / "pages/artifact.tar", "w") as tar:
            info = tarfile.TarInfo("./release-info.json")
            info.size = len(web)
            tar.addfile(info, io.BytesIO(web))
        platforms = {}
        for platform in PLATFORMS:
            name = apk_name(platform)
            content = platform.encode()
            (assets / name).write_bytes(content)
            platforms[platform] = dict(
                url=f"https://github.com/gpmerola/deterministic-todo-releases/releases/download/v1/{name}",
                sha256=hashlib.sha256(content).hexdigest())
        manifest = assets / "manifest.json"
        manifest.write_text(json.dumps(dict(identity, platforms=platforms)))
        verify(self.root, "1", 7, "abc")
        for args in (("2", 7, "abc"), ("1", 8, "abc"), ("1", 7, "wrong")):
            with self.assertRaises(ValueError):
                verify(self.root, *args)
        (assets / apk_name("android-arm64-v8a")).write_bytes(b"changed")
        with self.assertRaises(ValueError):
            verify(self.root, "1", 7, "abc")
