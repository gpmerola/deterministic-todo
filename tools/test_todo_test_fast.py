import unittest

import subprocess
import tempfile
from pathlib import Path

from todo_test_fast import (
    choose_device, deliver, make_manifest, read_version, signing_key_dir,
)


class TodoTestFastTest(unittest.TestCase):
    def test_gradle_releases_build_memory_and_keeps_disk_cache(self):
        path = Path(__file__).resolve().parents[1] / "android" / "gradle.properties"
        settings = dict(line.strip().split("=", 1)
                        for line in path.read_text(encoding="utf-8").splitlines()
                        if line.strip() and not line.lstrip().startswith("#"))
        self.assertEqual(settings["org.gradle.daemon"], "false")
        self.assertEqual(settings["org.gradle.caching"], "true")
        self.assertEqual(settings["kotlin.compiler.execution.strategy"], "in-process")
        self.assertLessEqual(int(settings["org.gradle.workers.max"]), 3)
        self.assertIn("-Xmx3G", settings["org.gradle.jvmargs"].split())

    def test_reads_pubspec_version_and_dev_code_is_separate(self):
        self.assertEqual(read_version("name: x\nversion: 2.26.7+130\n"), ("2.26.7", 130))

    def test_prefers_usb_and_honours_explicit_serial(self):
        devices = "List of devices attached\n100.1.2.3:5555\tdevice\nUSB123\tdevice\n"
        self.assertEqual(choose_device(devices), "USB123")
        self.assertEqual(choose_device(devices, "100.1.2.3:5555"), "100.1.2.3:5555")

    def test_manifest_has_only_dev_platforms_and_declares_version_code(self):
        result = make_manifest("2.26.7", 130, "abc", "todo.apk", "0" * 64)
        self.assertEqual(result["android_version_code"], 2130)
        self.assertEqual(set(result["platforms"]), {"android-dev", "android-dev-arm64-v8a"})

    def test_auto_mode_publishes_when_adb_install_fails(self):
        calls = []

        def failing_install(serial):
            calls.append(("install", serial))
            raise subprocess.CalledProcessError(1, ["adb", "install"])

        deliver("auto", "phone:5555", failing_install, lambda: calls.append(("publish",)))
        self.assertEqual(calls, [("install", "phone:5555"), ("publish",)])

    def test_adb_mode_does_not_fall_back_to_publishing(self):
        def failing_install(serial):
            raise subprocess.CalledProcessError(1, ["adb", "install"])

        with self.assertRaises(subprocess.CalledProcessError):
            deliver("adb", "phone:5555", failing_install, lambda: self.fail("published"))

    def test_successful_install_does_not_publish(self):
        deliver("auto", "phone:5555", lambda serial: None, lambda: self.fail("published"))


    def test_worktree_finds_keys_in_main_checkout(self):
        with tempfile.TemporaryDirectory() as tmp:
            main = Path(tmp) / "TodoApp"
            (main / "private_release_keys").mkdir(parents=True)
            worktree = Path(tmp) / "TodoApp-check"
            worktree.mkdir()
            found = signing_key_dir(worktree, {}, main / ".git")
            self.assertEqual(found, (main / "private_release_keys").resolve())

    def test_local_keys_and_explicit_folder_win(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "private_release_keys").mkdir()
            self.assertEqual(signing_key_dir(root, {}, None), root / "private_release_keys")
            self.assertEqual(
                signing_key_dir(root, {"TODO_TEST_KEY_DIR": "/k"}, None), Path("/k"))


if __name__ == "__main__":
    unittest.main()

    def test_rolling_option_delivers_exactly_once_with_or_without_adb(self):
        for serial in ("phone", None):
            calls = []
            deliver("auto", serial, lambda device: calls.append(device),
                    lambda: calls.append("rolling"), rolling=True)
            self.assertEqual(calls, ["phone", "rolling"] if serial else ["rolling"])

    def test_rolling_reuse_requires_matching_identity_and_digests(self):
        from todo_test_fast import matches

        name = "TodoTest-1.0.0-7-Android-arm64-v8a.apk"
        manifest = make_manifest("1.0.0", 7, "commit", name, "a" * 64)
        assets = {name: "sha256:" + "a" * 64}
        self.assertTrue(matches(manifest, assets, "1.0.0", 7, "commit"))
        self.assertFalse(matches(manifest, assets, "1.0.1", 8, "other"))
        manifest.pop("android_version_code")
        self.assertTrue(matches(manifest, assets, "1.0.0", 7, "commit"))
        for changes in ({"build": 8}, {"source_commit": "other"},
                        {"channel": "direct"}, {"android_version_code": 7}):
            with self.assertRaises(ValueError):
                matches(dict(manifest, **changes), assets, "1.0.0", 7, "commit")
        with self.assertRaises(ValueError):
            matches(manifest, {name: "sha256:" + "b" * 64}, "1.0.0", 7, "commit")
