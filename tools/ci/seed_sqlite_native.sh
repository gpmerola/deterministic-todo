#!/usr/bin/env bash
# Pre-downloads the prebuilt SQLite libraries that the sqlite3 package build
# hook would fetch, into the shared hook directory it reuses when the hash
# matches. The hook's own download has no retry and no HTTP status check, so
# a transient GitHub error page shows up as a hash mismatch in CI.
#
# Usage: tools/ci/seed_sqlite_native.sh <asset>...  e.g. libsqlite3.arm64.android.so
# Version and expected hashes come from the sqlite3 package pinned in
# pubspec.lock, so nothing here needs updating on a package upgrade.
set -euo pipefail

version=$(awk '/^  sqlite3:$/{f=1} f && /version:/{gsub(/"/,"",$2); print $2; exit}' pubspec.lock)
hashes="${PUB_CACHE:-$HOME/.pub-cache}/hosted/pub.dev/sqlite3-$version/lib/src/hook/asset_hashes.dart"
test -f "$hashes" || { echo "Missing $hashes (run flutter pub get first)" >&2; exit 1; }
tag=$(sed -n "s/^const String? releaseTag = '\(.*\)';/\1/p" "$hashes")
base=".dart_tool/hooks_runner/shared/sqlite3/build"

sha() { if command -v shasum >/dev/null; then shasum -a 256 "$1"; else sha256sum "$1"; fi | cut -d" " -f1; }

for asset in "$@"; do
  expected=$(sed -n "s/^  '$asset': '\([0-9a-f]*\)',/\1/p" "$hashes")
  test -n "$expected" || { echo "No hash for $asset in sqlite3 $version" >&2; exit 1; }
  dir="$base/download-${expected:0:8}"
  file="$dir/libsqlite3.so"
  if [ -f "$file" ] && [ "$(sha "$file")" = "$expected" ]; then
    echo "$asset: cached"
    continue
  fi
  mkdir -p "$dir"
  for attempt in 1 2 3 4 5; do
    if curl -fsSL --retry 3 --retry-all-errors -o "$file.tmp" \
        "https://github.com/simolus3/sqlite3.dart/releases/download/$tag/$asset" &&
       [ "$(sha "$file.tmp")" = "$expected" ]; then
      mv "$file.tmp" "$file"
      echo "$asset: downloaded"
      continue 2
    fi
    echo "$asset: attempt $attempt failed, retrying" >&2
    sleep $((attempt * 3))
  done
  echo "$asset: could not download a file with the expected hash" >&2
  exit 1
done
