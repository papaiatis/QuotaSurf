#!/bin/bash
# Downloads the pinned Sparkle release once, checks it, and prints its folder.
# To update Sparkle, change both values. The checksum is on its GitHub release page.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.1
checksum=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98

folder="target/sparkle-$version"
if [[ ! -d "$folder" ]]; then
  mkdir -p target
  work=$(mktemp -d target/sparkle-download.XXXXXX)
  trap 'rm -rf "$work"' EXIT
  curl -fsSL --retry 3 -o "$work/sparkle.tar.xz" \
    "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz"
  echo "$checksum  $work/sparkle.tar.xz" | shasum -a 256 --check --status ||
    { echo "The Sparkle download does not match its checksum" >&2; exit 1; }
  mkdir "$work/files"
  tar -xf "$work/sparkle.tar.xz" -C "$work/files"
  mv "$work/files" "$folder"
fi
echo "$PWD/$folder"
