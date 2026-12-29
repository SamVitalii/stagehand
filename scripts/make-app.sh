#!/bin/bash
# Builds "Live Set Builder.app" from the Swift package.
#
#   scripts/make-app.sh                 # ad-hoc signed, runs on this Mac
#   SIGN_IDENTITY="Developer ID Application: …" scripts/make-app.sh
#                                       # signed for distribution (then notarize, see README)
#
# Output: build/Live Set Builder.app
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="Live Set Builder"
BUNDLE_ID="${BUNDLE_ID:-local.livesetbuilder.app}"
VERSION="${VERSION:-0.1.0}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"   # "-" = ad-hoc
APP="build/$APP_NAME.app"

echo "Building (release, Apple Silicon + Intel)…"
swift build -c release --product LiveSetBuilderApp --arch arm64 --arch x86_64
BIN="$(swift build -c release --product LiveSetBuilderApp --arch arm64 --arch x86_64 --show-bin-path)/LiveSetBuilderApp"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>                 <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>          <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>           <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>           <string>$BUNDLE_ID</string>
    <key>CFBundlePackageType</key>          <string>APPL</string>
    <key>CFBundleShortVersionString</key>   <string>$VERSION</string>
    <key>CFBundleVersion</key>              <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>       <string>13.0</string>
    <key>LSApplicationCategoryType</key>    <string>public.app-category.music</string>
    <key>NSHighResolutionCapable</key>      <true/>
    <key>NSPrincipalClass</key>             <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "Signing with: $SIGN_IDENTITY"
codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" "$APP" 2>/dev/null \
  || codesign --force --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict "$APP"

echo "Done: $APP"
