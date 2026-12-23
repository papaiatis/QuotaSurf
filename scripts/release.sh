#!/bin/bash
# Builds, signs, notarizes and packages target/QuotaSurf.dmg. It does not publish anything.
#
#   scripts/release.sh             full release build, needs a clean tree and a new version
#   scripts/release.sh --dry-run   the same without notarization, for a test
#
# The version comes from build.sh. Store the notary credentials once:
#   xcrun notarytool store-credentials QuotaSurf
set -euo pipefail
cd "$(dirname "$0")/.."
profile="${NOTARY_PROFILE:-QuotaSurf}"
dry=0
case "${1:-}" in
  "") ;;
  --dry-run) dry=1 ;;
  *) echo "Usage: $0 [--dry-run]" >&2; exit 2 ;;
esac
fail() { echo "Error: $*" >&2; exit 1; }
step() { echo "== $*"; }

version=$(sed -n 's/^version=//p' build.sh)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "No valid version in build.sh"
identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
[[ -n "$identity" ]] || fail "No Developer ID Application certificate found"
if [[ $dry == 0 ]]; then
  [[ -z "$(git status --porcelain)" ]] || fail "Commit your changes first"
  git fetch --quiet --tags origin
  if git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then
    fail "v$version is already released. Raise version and build in build.sh"
  fi
  xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 ||
    fail "No notary credentials. Run: xcrun notarytool store-credentials $profile"
fi

step "Checks"
scripts/check.sh

step "Universal build $version"
app=target/QuotaSurf.app
dmg=target/QuotaSurf.dmg
rm -rf "$app"
UNIVERSAL=1 SIGN_IDENTITY="$identity" ./build.sh
# macOS 28 no longer opens apps that have only Intel code.
for binary in QuotaSurf collector; do
  for arch in arm64 x86_64; do
    lipo "$app/Contents/MacOS/$binary" -verify_arch "$arch" || fail "$binary has no $arch code"
  done
done

for file in LICENSE.txt ThirdPartyNotices.txt RustLibraryNotices.html; do
  [[ -s "$app/Contents/Resources/$file" ]] || fail "$file is missing. For the Rust notices, run: rustup component add rust-docs"
done

step "Disk image"
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
ditto "$app" "$folder/QuotaSurf.app"
ln -s /Applications "$folder/Applications"
rm -f "$dmg"
hdiutil create -quiet -volname QuotaSurf -srcfolder "$folder" -fs HFS+ -format UDZO "$dmg"
codesign --force --timestamp --sign "$identity" "$dmg"

if [[ $dry == 1 ]]; then
  echo "Dry run: $dmg is signed but not notarized. Do not publish it."
  exit
fi
step "Notarization, usually a few minutes"
xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature -v "$dmg"

step "Ready: $dmg"
shasum -a 256 "$dmg"
cat <<TEXT
To publish, write the release notes in a file, then run:
  gh release create v$version $dmg --target $(git rev-parse HEAD) --title "QuotaSurf v$version" --notes-file NOTES.md
TEXT
