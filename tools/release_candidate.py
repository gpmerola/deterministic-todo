"""Restage only verified outputs of this release workflow on the same main SHA."""
from __future__ import annotations

import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import tarfile
import zipfile

WORKFLOW = "publish-android-release.yml"
PLATFORMS = ("android", "android-arm64-v8a", "android-armeabi-v7a", "android-x86_64")


def api(path: str) -> bytes:
    repo = os.environ["GITHUB_REPOSITORY"]
    return subprocess.check_output(["gh", "api", f"repos/{repo}/actions/{path}"])


def candidates(runs: list[dict], repo: str, commit: str):
    for run in runs:
        if (run["head_sha"] == commit and run["head_branch"] == "main"
                and run["event"] in ("push", "workflow_dispatch")
                and run["head_repository"]["full_name"] == repo
                and run["path"] == f".github/workflows/{WORKFLOW}"
                and run["conclusion"] == "success" and run["run_attempt"] == 1):
            yield run["id"]


def find_candidate(repo: str, commit: str, version: str):
    runs = json.loads(api(
        f"workflows/{WORKFLOW}/runs?branch=main&head_sha={commit}&status=success"
    ))["workflow_runs"]
    names = ("github-pages", f"android-release-{version}")
    for run_id in candidates(runs, repo, commit):
        jobs = json.loads(api(f"runs/{run_id}/jobs"))["jobs"]
        green = {j["name"] for j in jobs if j["conclusion"] == "success"}
        if not {"verify", "android-tests", "build-web", "build-android"} <= green:
            continue
        artifacts = json.loads(api(f"runs/{run_id}/artifacts"))["artifacts"]
        outputs = {a["name"]: a for a in artifacts
                   if not a["expired"] and a.get("digest")
                   and a["workflow_run"]["id"] == run_id
                   and a["workflow_run"]["head_sha"] == commit}
        if all(n in outputs for n in names):
            print(f"Verified preparation run {run_id}")
            return tuple(outputs[n] for n in names)
    return None


def unpack(artifact: dict, data: bytes, destination: Path, expected: set[str]):
    if artifact["digest"] != "sha256:" + hashlib.sha256(data).hexdigest():
        raise ValueError("Artifact digest mismatch")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        if sorted(archive.namelist()) != sorted(expected):
            raise ValueError("Unexpected release files")
        destination.mkdir(parents=True, exist_ok=False)
        for name in sorted(expected):
            (destination / name).write_bytes(archive.read(name))


def verify(root: Path, version: str, build: int, commit: str):
    assets = root / "android"
    manifest = json.loads((assets / "manifest.json").read_bytes())
    with tarfile.open(root / "pages" / "artifact.tar", "r:") as archive:
        matches = [item for item in archive if item.name in
                   ("./release-info.json", "release-info.json") and item.isfile()]
        if len(matches) != 1:
            raise ValueError("Missing or ambiguous Web identity")
        web = json.load(archive.extractfile(matches[0]))
    for identity in (web, manifest):
        if (identity["version"], identity["build"], identity["source_commit"]) != (
                version, build, commit):
            raise ValueError("Release identity mismatch")
    if set(manifest["platforms"]) != set(PLATFORMS):
        raise ValueError("Missing release platform")
    for platform, item in manifest["platforms"].items():
        name = apk_name(platform)
        url = ("https://github.com/gpmerola/deterministic-todo-releases/"
               f"releases/download/v{version}/{name}")
        content = (assets / name).read_bytes()
        if (not content or item["url"] != url
                or item["sha256"] != hashlib.sha256(content).hexdigest()):
            raise ValueError(f"Invalid staged APK for {platform}")


def apk_name(platform: str) -> str:
    abi = "universal" if platform == "android" else platform.removeprefix("android-")
    return f"DeterministicTodo-Android-{abi}.apk"


def main() -> None:
    env = os.environ
    commit, version = env["GITHUB_SHA"], env["VERSION"]
    found = find_candidate(env["GITHUB_REPOSITORY"], commit, version)
    if not found:
        print("No matching preparation. Running all checks and builds.")
        return
    root = Path(env["RUNNER_TEMP"]) / "candidate"
    for artifact, folder, names in (
        (found[0], "pages", {"artifact.tar"}),
        (found[1], "android", {"manifest.json", *(apk_name(p) for p in PLATFORMS)}),
    ):
        unpack(artifact, api(f"artifacts/{artifact['id']}/zip"), root / folder, names)
    verify(root, version, int(env["BUILD"]), commit)
    with open(env["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        print("reuse=true", file=output)


if __name__ == "__main__":
    main()
