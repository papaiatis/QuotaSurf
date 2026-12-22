#!/bin/bash
set -eu
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0

app="target/QuotaSurf.app"
resources="$app/Contents/Resources"
icons=target/QuotaSurf.iconset
mkdir -p "$app/Contents/MacOS" "$resources" "$icons"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Assets/QuotaSurf.png --out "$icons/icon_${size}x${size}.png" >/dev/null
  double=$((size*2))
  sips -z "$double" "$double" Assets/QuotaSurf.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$resources/QuotaSurf.icns"
cp "$icons/icon_128x128.png" "$resources/Brand.png"
sources=(Widget.swift Usage.swift Preferences.swift Share.swift)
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
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIconFile</key><string>QuotaSurf.icns</string>
<key>CFBundleDisplayName</key><string>QuotaSurf</string>
<key>CFBundleName</key><string>QuotaSurf</string>
<key>CFBundleIdentifier</key><string>local.ai-usage.widget</string>
<key>CFBundleExecutable</key><string>QuotaSurf</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
identity="${SIGN_IDENTITY:--}"
options=(--force --options runtime --sign "$identity")
if [[ "$identity" != "-" ]]; then options+=(--timestamp); fi
codesign "${options[@]}" "$app/Contents/MacOS/collector"
codesign "${options[@]}" "$app"
codesign --verify --deep --strict "$app"
