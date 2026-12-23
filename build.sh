#!/bin/bash
set -eu
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
# Raise both for a release.
version=0.2.1
build=3

app="target/QuotaSurf.app"
resources="$app/Contents/Resources"
icons=target/QuotaSurf.iconset
mkdir -p "$app/Contents/MacOS" "$resources" "$icons"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Assets/QuotaSurf.png --out "$icons/icon_${size}x${size}.png" >/dev/null
  double=$((size*2))
  sips -z "$double" "$double" Assets/QuotaSurf.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
cp "$icons/icon_128x128.png" "$resources/Brand.png"
icon_file="QuotaSurf.icns"
icon_name_plist=""
if xcrun --find actool >/dev/null 2>&1; then
  xcassets="target/Assets.xcassets"
  appicon="$xcassets/AppIcon.appiconset"
  rm -rf "$xcassets" "$resources/QuotaSurf.icns"
  mkdir -p "$appicon"
  cp "$icons"/icon_*.png "$appicon/"
  cat > "$appicon/Contents.json" <<'JSON'
{
  "images": [
    { "filename": "icon_16x16.png", "idiom": "mac", "scale": "1x", "size": "16x16" },
    { "filename": "icon_16x16@2x.png", "idiom": "mac", "scale": "2x", "size": "16x16" },
    { "filename": "icon_32x32.png", "idiom": "mac", "scale": "1x", "size": "32x32" },
    { "filename": "icon_32x32@2x.png", "idiom": "mac", "scale": "2x", "size": "32x32" },
    { "filename": "icon_128x128.png", "idiom": "mac", "scale": "1x", "size": "128x128" },
    { "filename": "icon_128x128@2x.png", "idiom": "mac", "scale": "2x", "size": "128x128" },
    { "filename": "icon_256x256.png", "idiom": "mac", "scale": "1x", "size": "256x256" },
    { "filename": "icon_256x256@2x.png", "idiom": "mac", "scale": "2x", "size": "256x256" },
    { "filename": "icon_512x512.png", "idiom": "mac", "scale": "1x", "size": "512x512" },
    { "filename": "icon_512x512@2x.png", "idiom": "mac", "scale": "2x", "size": "512x512" }
  ],
  "info": { "author": "xcode", "version": 1 }
}
JSON
  xcrun actool --compile "$resources" --platform macosx --minimum-deployment-target 14.0 \
    --app-icon AppIcon --output-partial-info-plist target/asset-info.plist "$xcassets" >/dev/null
  icon_file="AppIcon"
  icon_name_plist='<key>CFBundleIconName</key><string>AppIcon</string>'
else
  iconutil -c icns "$icons" -o "$resources/QuotaSurf.icns"
fi
sources=(Widget.swift Providers.swift CLISearch.swift Usage.swift Preferences.swift Share.swift)
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  for arch in arm64 x86_64; do
    rustarch="$arch"
    if [[ "$arch" == arm64 ]]; then rustarch=aarch64; fi
    cargo build --locked --release --target "$rustarch-apple-darwin"
    swiftc -target "$arch-apple-macosx14.0" -O -whole-module-optimization -parse-as-library "${sources[@]}" -o "target/QuotaSurf-$arch"
  done
  lipo -create target/{aarch64,x86_64}-apple-darwin/release/ai-usage-widget -output "$app/Contents/MacOS/collector"
  lipo -create target/QuotaSurf-{arm64,x86_64} -output "$app/Contents/MacOS/QuotaSurf"
else
  cargo build --locked --release
  cp target/release/ai-usage-widget "$app/Contents/MacOS/collector"
  swiftc -O -whole-module-optimization -parse-as-library "${sources[@]}" -o "$app/Contents/MacOS/QuotaSurf"
fi
cp LICENSE "$resources/LICENSE.txt"
scripts/notices.sh "$resources"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIconFile</key><string>${icon_file}</string>
${icon_name_plist}
<key>CFBundleDisplayName</key><string>QuotaSurf</string>
<key>CFBundleName</key><string>QuotaSurf</string>
<key>CFBundleIdentifier</key><string>com.papaiatis.quotasurf</string>
<key>CFBundleExecutable</key><string>QuotaSurf</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleVersion</key><string>${build}</string>
<key>CFBundleShortVersionString</key><string>${version}</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
identity="${SIGN_IDENTITY:--}"
options=(--force --options runtime --sign "$identity")
if [[ "$identity" != "-" ]]; then options+=(--timestamp); fi
codesign "${options[@]}" "$app/Contents/MacOS/collector"
codesign "${options[@]}" "$app"
codesign --verify --deep --strict "$app"
