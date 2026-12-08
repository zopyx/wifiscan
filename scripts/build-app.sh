#!/bin/zsh
# Assemble a real .app bundle from the SwiftPM build.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="AirScan"
BUNDLE_ID="de.zopyx.airscan"
VERSION="1.0.0"
BUILD="1"

CONFIG="${1:-release}"
echo "▸ building ($CONFIG)"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/$APP_NAME"

APP="build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [[ ! -f Artwork/AirScan.icns ]]; then
  echo "▸ icon missing — generating"
  swift scripts/make-icon.swift
fi
cp Artwork/AirScan.icns "$APP/Contents/Resources/AirScan.icns"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
chmod +x "$APP/Contents/MacOS/$APP_NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>     <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>      <string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key>      <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>$VERSION</string>
    <key>CFBundleVersion</key>         <string>$BUILD</string>
    <key>CFBundleIconFile</key>        <string>AirScan</string>
    <key>CFBundleInfoDictionaryVersion</key> <string>6.0</string>
    <key>LSMinimumSystemVersion</key>  <string>14.0</string>
    <key>LSApplicationCategoryType</key> <string>public.app-category.utilities</string>
    <key>NSPrincipalClass</key>        <string>NSApplication</string>
    <key>NSHighResolutionCapable</key> <true/>
    <key>NSSupportsAutomaticTermination</key> <false/>
    <key>NSHumanReadableCopyright</key>
    <string>© 2026 Andreas Jung · zopyx</string>
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>AirScan needs Location access so macOS reveals the names (SSID/BSSID) of nearby Wi-Fi networks. Without it the scan still works but every network is listed as hidden.</string>
    <key>NSLocationUsageDescription</key>
    <string>AirScan needs Location access so macOS reveals the names of nearby Wi-Fi networks.</string>
</dict>
</plist>
PLIST

# Prefer a real signing identity: TCC (Location) remembers the app across
# rebuilds only when the signature is stable. Ad-hoc signatures are keyed by
# cdhash, so every rebuild looks like a new app and re-prompts.
IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
  | awk '/"Apple Development:/{print $2; exit}')}"
if [[ -n "$IDENTITY" ]]; then
  echo "▸ signing with: $IDENTITY"
  codesign --force --deep --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP" 2>&1 | sed 's/^/  /'
else
  echo "▸ no signing identity found — ad-hoc signing (Location may re-prompt after rebuilds)"
  codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP" 2>&1 | sed 's/^/  /'
fi
echo "▸ bundle: $APP"
codesign --verify --verbose=1 "$APP" 2>&1 | sed 's/^/  /'
du -sh "$APP"
