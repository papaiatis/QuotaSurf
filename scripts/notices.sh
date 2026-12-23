#!/bin/bash
# Writes the license notices of the bundled libraries to the given folder.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$1"
registry="${CARGO_HOME:-$HOME/.cargo}/registry/src"
packages=$(cargo tree --locked --prefix none -e normal --format '{p}' | awk 'NR > 1 { print $1, substr($2, 2) }' | sort -u)
{
  echo "QuotaSurf includes these open source libraries."
  while read -r name version; do
    file=$(find "$registry" -maxdepth 3 \( -path "*/$name-$version/LICENSE-MIT" -o -path "*/$name-$version/LICENSE.txt" \) | sort | head -1)
    [[ -n "$file" ]] || { echo "No license file found for $name $version" >&2; exit 1; }
    printf '\n%s\n%s %s\n\n' "------------------------------------------------------------" "$name" "$version"
    cat "$file"
  done <<<"$packages"
  sparkle=$(scripts/sparkle.sh)
  printf '\n%s\n%s\n\n' "------------------------------------------------------------" "$(basename "$sparkle")"
  cat "$sparkle/LICENSE"
} >"$out/ThirdPartyNotices.txt"

# The Rust standard library is part of the helper too. Its notices come with rustup's rust-docs.
library="$(rustc --print sysroot)/share/doc/rust/COPYRIGHT-library.html"
if [[ -f "$library" ]]; then cp "$library" "$out/RustLibraryNotices.html"; fi
