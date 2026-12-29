#!/usr/bin/env python3
"""Build and deliver Todo Test by the fastest safe available route."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


PACKAGE = "app.deterministic.todo.deterministic_todo.dev"
RELEASE_REPOSITORY = "gpmerola/deterministic-todo-releases"
RELEASE_TAG = "todo-test-latest"
DEV_BUILD_OFFSET = 2000


def read_version(pubspec: str) -> tuple[str, int]:
    match = re.search(r"^version:\s*([^+\s]+)\+(\d+)\s*$", pubspec, re.MULTILINE)
    if match is None:
        raise ValueError("pubspec version missing or invalid")
    return match.group(1), int(match.group(2))


def choose_device(adb_output: str, preferred: str | None = None) -> str | None:
    devices = []
    for line in adb_output.splitlines()[1:]:
        fields = line.split()
        if len(fields) >= 2 and fields[1] == "device":
            devices.append(fields[0])
    if preferred and preferred in devices:
        return preferred
    # Prefer USB over a duplicate TCP transport of the same physical phone.
    return next((serial for serial in devices if ":" not in serial), devices[0] if devices else None)


def make_manifest(version: str, build: int, commit: str, asset: str, digest: str) -> dict:
    url = (
        f"https://github.com/{RELEASE_REPOSITORY}/releases/download/"
        f"{RELEASE_TAG}/{asset}"
    )
    platform = {"url": url, "sha256": digest}
    return {
        "schema_version": 1,
        "version": version,
        "build": build,
        "android_version_code": DEV_BUILD_OFFSET + build,
        "source_commit": commit,
        "channel": "dev",
        "platforms": {
            "android-dev": platform,
            "android-dev-arm64-v8a": platform,
        },
    }


def run(command: list[str], *, cwd: Path, env: dict[str, str] | None = None,
        capture: bool = False) -> str:
    result = subprocess.run(
        command, cwd=cwd, env=env, check=True,
        text=True, capture_output=capture,
    )
    return result.stdout if capture else ""


def signing_key_dir(root: Path, environ: dict[str, str] | None = None,
                    common_dir: Path | None = None) -> Path:
    """Where the private signing keys live.

    A separate git worktree (`git worktree add`) has no copy of
    `private_release_keys/`: the folder is never committed and stays only in
    the main checkout. Look there too, so `make todo-test` works from any
    worktree without links or copies (build 382).
    """
    environ = os.environ if environ is None else environ
    explicit = environ.get("TODO_TEST_KEY_DIR")
    if explicit:
        return Path(explicit)
    local = root / "private_release_keys"
    if local.is_dir() or common_dir is None:
        return local
    main_checkout = common_dir.resolve().parent / "private_release_keys"
    return main_checkout if main_checkout.is_dir() else local


def git_common_dir(root: Path) -> Path | None:
    try:
        output = run(["git", "rev-parse", "--git-common-dir"], cwd=root, capture=True)
    except (OSError, subprocess.CalledProcessError):
        return None
    path = Path(output.strip())
    return path if path.is_absolute() else root / path


def signing_environment(root: Path) -> dict[str, str]:
    key_dir = signing_key_dir(root, common_dir=git_common_dir(root))
    password_file = key_dir / "android-keystore-password.txt"
    keystore = key_dir / "deterministic-todo-release.jks"
    if not password_file.is_file() or not keystore.is_file():
        raise RuntimeError("private Android signing material is unavailable")
    password = password_file.read_text(encoding="utf-8").strip()
    if not password:
        raise RuntimeError("Android signing password is empty")
    environment = os.environ.copy()
    environment.update({
        "JAVA_HOME": environment.get(
            "TODO_TEST_JAVA_HOME",
            "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home",
        ),
        "ANDROID_KEYSTORE_PATH": str(keystore),
        "ANDROID_KEYSTORE_PASSWORD": password,
        "ANDROID_KEY_ALIAS": "deterministic-todo",
        "ANDROID_KEY_PASSWORD": password,
    })
    return environment


def build(root: Path, version: str, build_number: int) -> Path:
    print(f"Building Todo Test {version}, versionCode {DEV_BUILD_OFFSET + build_number}…")
    run([
        "flutter", "build", "apk", "--release", "--flavor", "dev",
        "--target-platform", "android-arm64",
        "--build-number", str(DEV_BUILD_OFFSET + build_number),
        "--dart-define=DISTRIBUTION_CHANNEL=dev",
        "--dart-define-from-file=supabase/config.json",
        # Same as CI: Dart symbols stay on the Mac (build/ is not committed),
        # about 1 MB less to send to the phone.
        "--split-debug-info=build/private-symbols/dev-arm64",
    ], cwd=root, env=signing_environment(root))
    apk = root / "build/app/outputs/flutter-apk/app-dev-release.apk"
    if not apk.is_file() or apk.stat().st_size == 0:
        raise RuntimeError("Todo Test APK was not produced")
    # Same size budget as CI and the stable release (build 380).
    run([sys.executable, "tools/check_release_budgets.py", str(apk)], cwd=root)
    return apk


def verify_apk(root: Path, apk: Path, expected_code: int) -> None:
    analyzer = Path(
        "/opt/homebrew/share/android-commandlinetools/cmdline-tools/latest/bin/apkanalyzer"
    )
    if not analyzer.is_file():
        raise RuntimeError("apkanalyzer is required to verify the APK")
    environment = signing_environment(root)
    application_id = run(
        [str(analyzer), "manifest", "application-id", str(apk)],
        cwd=root, env=environment, capture=True,
    ).strip()
    version_code = run(
        [str(analyzer), "manifest", "version-code", str(apk)],
        cwd=root, env=environment, capture=True,
    ).strip()
    if application_id != PACKAGE or version_code != str(expected_code):
        raise RuntimeError(
            f"APK identity mismatch: package={application_id}, versionCode={version_code}"
        )


def adb_device(root: Path) -> str | None:
    if shutil.which("adb") is None:
        return None
    output = run(["adb", "devices"], cwd=root, capture=True)
    return choose_device(output, os.environ.get("TODO_TEST_ADB_SERIAL"))


def install_adb(root: Path, apk: Path, serial: str) -> None:
    print(f"ADB device {serial}: installing in place…")
    try:
        run(["adb", "-s", serial, "install", "-r", str(apk)], cwd=root)
    except subprocess.CalledProcessError:
        # Streamed installs over the high-latency Tailscale link have dropped
        # mid-transfer (builds 267, 275, 276): push the whole file first, once.
        print("Streamed install failed; retrying once with --no-streaming…")
        run(["adb", "-s", serial, "install", "-r", "--no-streaming", str(apk)], cwd=root)
    installed = run([
        "adb", "-s", serial, "shell", "dumpsys", "package", PACKAGE,
    ], cwd=root, capture=True)
    if "versionName=" not in installed:
        raise RuntimeError("Todo Test package was not found after installation")
    run([
        "adb", "-s", serial, "shell", "monkey", "-p", PACKAGE,
        "-c", "android.intent.category.LAUNCHER", "1",
    ], cwd=root)
    print("Todo Test installed and opened; app data was preserved.")


def matches(manifest: dict, digests: dict, version: str, build: int, commit: str) -> bool:
    current = manifest["build"]
    if current < build:
        return False
    if current > build:
        raise ValueError("Refusing to replace a newer Todo Test build")
    name = f"TodoTest-{version}-{build}-Android-arm64-v8a.apk"
    sha = digests.get(name) or ""
    if not re.fullmatch("sha256:[a-f0-9]{64}", sha):
        raise ValueError("Missing Todo Test digest")
    expected = make_manifest(version, build, commit, name, sha[7:])
    # Older Actions manifests omitted the derived Android code.
    if "android_version_code" not in manifest:
        expected.pop("android_version_code")
    if manifest != expected:
        raise ValueError("Todo Test build already used with different metadata")
    return True


def already_published(version: str, build: int, commit: str,
                      expected_digest: str | None = None) -> bool:
    path = f"repos/{RELEASE_REPOSITORY}/releases"
    release = json.loads(subprocess.check_output(
        ["gh", "api", f"{path}/tags/{RELEASE_TAG}"]))
    assets = {a["name"]: a for a in release["assets"]}
    item = assets["manifest.json"]
    raw = subprocess.check_output([
        "gh", "api", "-H", "Accept: application/octet-stream",
        f"{path}/assets/{item['id']}",
    ])
    if "sha256:" + hashlib.sha256(raw).hexdigest() != item["digest"]:
        raise ValueError("Todo Test manifest digest mismatch")
    manifest = json.loads(raw)
    found = matches(manifest, {n: a.get("digest") for n, a in assets.items()},
                    version, build, commit)
    if found and expected_digest and manifest["platforms"]["android-dev"]["sha256"] != expected_digest:
        raise RuntimeError("Published APK digest does not match local APK")
    return found


def clean_commit(root: Path) -> str | None:
    if run(["git", "status", "--porcelain"], cwd=root, capture=True).strip():
        return None
    return run(["git", "rev-parse", "HEAD"], cwd=root, capture=True).strip()


def publish_remote(root: Path, apk: Path, version: str, build_number: int,
                   commit: str | None) -> None:
    if not commit:
        raise RuntimeError("Remote delivery requires a clean commit before building.")
    if shutil.which("gh") is None:
        raise RuntimeError("GitHub CLI is required when no ADB device is connected")
    run(["gh", "auth", "status"], cwd=root, capture=True)
    if clean_commit(root) != commit:
        raise RuntimeError("Sources changed during the build. Commit and rebuild.")
    if already_published(version, build_number, commit):
        print("This Todo Test commit is already available.")
        return
    asset_name = f"TodoTest-{version}-{build_number}-Android-arm64-v8a.apk"
    with tempfile.TemporaryDirectory(prefix="todo-test-fast-") as directory:
        staging = Path(directory)
        staged_apk = staging / asset_name
        shutil.copy2(apk, staged_apk)
        digest = hashlib.sha256(staged_apk.read_bytes()).hexdigest()
        manifest = make_manifest(version, build_number, commit, asset_name, digest)
        manifest_path = staging / "manifest.json"
        manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
        # Publish the APK first so the manifest can never point to a missing asset.
        run([
            "gh", "release", "upload", RELEASE_TAG, str(staged_apk),
            "--repo", RELEASE_REPOSITORY, "--clobber",
        ], cwd=root)
        run([
            "gh", "release", "upload", RELEASE_TAG, str(manifest_path),
            "--repo", RELEASE_REPOSITORY, "--clobber",
        ], cwd=root)
        run([
            "gh", "release", "edit", RELEASE_TAG, "--repo", RELEASE_REPOSITORY,
            "--title", f"Todo Test {version} build {build_number}", "--prerelease",
        ], cwd=root)
        if not already_published(version, build_number, commit, digest):
            raise RuntimeError("Published Todo Test identity mismatch")
    print("Todo Test published; use Check updates on the disconnected phone.")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--mode", choices=("auto", "adb", "remote", "build", "check"), default="auto"
    )
    parser.add_argument("--rolling", action="store_true",
                        help="Also publish the same APK after a successful automatic ADB install")
    args = parser.parse_args()
    if args.rolling and args.mode != "auto":
        parser.error("--rolling requires automatic delivery")
    root = Path(__file__).resolve().parents[1]
    commit = clean_commit(root) if args.mode in ("auto", "remote") else None
    version, build_number = read_version((root / "pubspec.yaml").read_text(encoding="utf-8"))
    if args.mode == "check":
        found = already_published(version, build_number, os.environ["GITHUB_SHA"])
        print(f"reuse={str(found).lower()}")
        return 0
    serial = adb_device(root) if args.mode in ("auto", "adb") else None
    if args.mode == "adb" and serial is None:
        raise RuntimeError("ADB mode requested but no authorized device is connected")
    if (args.rolling or args.mode == "remote" or (args.mode == "auto" and not serial)) and not commit:
        raise RuntimeError("Commit changes before publishing Todo Test.")
    apk = build(root, version, build_number)
    verify_apk(root, apk, DEV_BUILD_OFFSET + build_number)
    if args.mode == "build":
        print(f"Todo Test APK verified locally: {apk}")
        return 0
    deliver(args.mode, serial,
            lambda device: install_adb(root, apk, device),
            lambda: publish_remote(root, apk, version, build_number, commit),
            rolling=args.rolling)
    return 0


def deliver(mode: str, serial: str | None, install, publish, *, rolling=False) -> None:
    if serial is None:
        publish()
        return
    try:
        install(serial)
    except (RuntimeError, subprocess.CalledProcessError) as error:
        if mode == "adb":
            raise
        # Auto mode must still deliver: the in-app updater reads the rolling manifest.
        print(f"ADB delivery failed ({error}); publishing to the rolling manifest instead.")
        publish()
    else:
        if rolling:
            publish()


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (RuntimeError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Todo Test delivery failed: {error}", file=sys.stderr)
        raise SystemExit(1)
