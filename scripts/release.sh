#!/bin/bash
# Builds, signs, notarizes and packages the app and its update feed in target/dist.
# It does not publish anything. Write the release notes in target/release-notes.md first.
#
#   scripts/release.sh             full release build, needs a clean tree and a new version
#   scripts/release.sh --dry-run   the same without notarization, for a test
#
# The version comes from build.sh. Store the notary credentials once:
#   xcrun notarytool store-credentials QuotaSurf
# The private update key is in the login keychain, under the account name QuotaSurf.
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
notes=target/release-notes.md
sparkle=$(scripts/sparkle.sh)
[[ "$("$sparkle/bin/generate_keys" --account QuotaSurf -p)" == "$(sed -n 's/^update_key=//p' build.sh)" ]] ||
  fail "The update key in the keychain does not match update_key in build.sh"
app=target/QuotaSurf.app
scripts/not-running.sh "$app"
if [[ $dry == 0 ]]; then
  [[ -s "$notes" ]] || fail "Write the release notes in $notes first"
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
output=target/dist
dmg=$output/QuotaSurf.dmg
rm -rf "$app" "$output"
mkdir -p "$output"
UNIVERSAL=1 SIGN_IDENTITY="$identity" ./build.sh
# macOS 28 no longer opens apps that have only Intel code.
for binary in MacOS/QuotaSurf MacOS/collector Frameworks/Sparkle.framework/Sparkle; do
  for arch in arm64 x86_64; do
    lipo "$app/Contents/$binary" -verify_arch "$arch" || fail "$binary has no $arch code"
  done
done

for file in LICENSE.txt ThirdPartyNotices.txt RustLibraryNotices.html; do
  [[ -s "$app/Contents/Resources/$file" ]] || fail "$file is missing. For the Rust notices, run: rustup component add rust-docs"
done

if grep -rqF "$HOME" "$app"; then fail "The app contains the path of your home folder"; fi

step "Disk image"
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
ditto "$app" "$folder/QuotaSurf.app"
ln -s /Applications "$folder/Applications"
hdiutil create -quiet -volname QuotaSurf -srcfolder "$folder" -fs HFS+ -format UDZO "$dmg"
codesign --force --timestamp --sign "$identity" "$dmg"

if [[ $dry == 0 ]]; then
  step "Notarization, usually a few minutes"
  xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature -v "$dmg"
fi

# After notarization, because the ticket changes the disk image and so its signature.
step "Update feed"
if [[ -s "$notes" ]]; then cp "$notes" "$output/QuotaSurf.md"; fi
"$sparkle/bin/generate_appcast" --account QuotaSurf --embed-release-notes --maximum-deltas 0 \
  --download-url-prefix "https://github.com/papaiatis/QuotaSurf/releases/download/v$version/" \
  --link "https://github.com/papaiatis/QuotaSurf/releases/latest" "$output"
grep -q "sparkle:edSignature" "$output/appcast.xml" || fail "The update is not signed"

if [[ $dry == 1 ]]; then
  echo "Dry run: $dmg is signed but not notarized. Do not publish it."
  exit
fi
sha256=$(shasum -a 256 "$dmg" | cut -d' ' -f1)
printf '\n### SHA-256 for QuotaSurf.dmg\n\n```text\n%s\n```\n' "$sha256" >>"$output/QuotaSurf.md"

step "Ready: $output"
cat <<TEXT
To publish the update for all users, run:
  gh release create v$version $dmg $output/appcast.xml --target $(git rev-parse HEAD) --title "QuotaSurf v$version" --notes-file $output/QuotaSurf.md

Then set these lines in Casks/quotasurf.rb of papaiatis/homebrew-tap:
  version "$version"
  sha256 "$sha256"
TEXT
