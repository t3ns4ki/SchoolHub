#!/usr/bin/env bash
set -euo pipefail
project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
stage_dir="$project_dir/flatpak/stage"
flutter_version=3.50.1
flutter_sha=4ad17fc8462fbcef2ba19ff4a78c0a16b7147fde1add8578e267ea62cdb92678
mkdir -p "$stage_dir"
archive_path="$stage_dir/flutter-sdk.tar.xz"
if [[ ! -f "$archive_path" ]]; then
  if [[ -n "${FLUTTER_ARCHIVE:-}" ]]; then
    cp --reflink=auto -- "$FLUTTER_ARCHIVE" "$archive_path"
  else
    curl --fail --location --retry 3 "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${flutter_version}-stable.tar.xz" -o "$archive_path.partial"
    mv -- "$archive_path.partial" "$archive_path"
  fi
fi
printf '%s  %s\n' "$flutter_sha" "$archive_path" | sha256sum --check
if [[ ! -x "$stage_dir/toolchain/flutter/bin/flutter" ]]; then
  mkdir -p "$stage_dir/toolchain"
  tar -xf "$archive_path" -C "$stage_dir/toolchain"
fi
flutter_bin="$stage_dir/toolchain/flutter/bin/flutter"
export PUB_CACHE="$stage_dir/pub-cache"
"$flutter_bin" --disable-analytics
cd "$project_dir"
"$flutter_bin" pub get --enforce-lockfile
# Cache the Flutter tool's own dependencies as well, for first startup offline.
"$stage_dir/toolchain/flutter/bin/dart" pub get --directory "$stage_dir/toolchain/flutter/packages/flutter_tools"
python3 - "$project_dir" "$stage_dir/project" <<'PY'
import pathlib, shutil, sys
source, dest = map(pathlib.Path, sys.argv[1:])
if dest.exists(): shutil.rmtree(dest)
dest.mkdir(parents=True)
for name in ['lib', 'linux', 'assets', 'test', 'integration_test']:
    path = source / name
    if path.exists(): shutil.copytree(path, dest / name, ignore=shutil.ignore_patterns('ephemeral', '.DS_Store'))
for name in ['pubspec.yaml', 'pubspec.lock', 'analysis_options.yaml', 'LICENSE', 'README.md', 'CHANGELOG.md']:
    shutil.copy2(source / name, dest / name)
(dest / 'flatpak').mkdir()
for path in (source / 'flatpak').iterdir():
    if path.is_file() and path.suffix != '.json': shutil.copy2(path, dest / 'flatpak' / path.name)
PY
printf 'Prepared offline Flatpak sources in %s\n' "$stage_dir"
