#!/usr/bin/env bash
set -euo pipefail
project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
output_dir="${OUTPUT_DIR:-$project_dir/dist}"
if command -v flatpak-builder >/dev/null; then
  builder=(flatpak-builder)
elif flatpak info --user org.flatpak.Builder >/dev/null 2>&1; then
  builder=(flatpak run --filesystem="$project_dir" --filesystem="$output_dir" org.flatpak.Builder)
else
  printf 'Missing flatpak-builder. Install it with your distribution package manager, or: flatpak install --user flathub org.flatpak.Builder\n' >&2
  exit 1
fi
flatpak --user remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak install --user -y --noninteractive flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08 org.freedesktop.Sdk.Extension.llvm21//25.08
"$project_dir/scripts/prepare-flatpak.sh"
mkdir -p "$output_dir"
cd "$project_dir"
if ! "${builder[@]}" --user --force-clean --disable-rofiles-fuse --repo=flatpak/repo flatpak/build flatpak/io.github.t3ns4ki.SchoolHub.json; then
  # Only packaging metadata reports, never user directories or application data.
  find flatpak/build .flatpak-builder -type f -name '*issues*.yaml' -exec cat -- {} + 2>/dev/null || true
  find flatpak/build .flatpak-builder -type f -name '*issues*.json' -exec cat -- {} + 2>/dev/null || true
  exit 1
fi
flatpak build-bundle flatpak/repo "$output_dir/SchoolHub-x86_64.flatpak" io.github.t3ns4ki.SchoolHub --arch=x86_64 --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo
cd "$output_dir"
sha256sum SchoolHub-x86_64.flatpak > SchoolHub-x86_64.flatpak.sha256
printf 'Built %s/SchoolHub-x86_64.flatpak\n' "$output_dir"
