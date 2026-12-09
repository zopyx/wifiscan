#!/bin/zsh
# Package the release app into a distributable DMG.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="AirScan"
source scripts/version.sh
VERSION="$APP_VERSION"
APP="build/$APP_NAME.app"

[[ -d "$APP" ]] || ./scripts/build-app.sh release

STAGE="build/dmg-stage"
DMG="build/$APP_NAME-$VERSION.dmg"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$DMG" >/dev/null
echo "▸ $DMG"
shasum -a 256 "$DMG"
du -h "$DMG"

echo "▸ verifying mount"
hdiutil attach "$DMG" -readonly -nobrowse -mountpoint "/Volumes/$APP_NAME-check" >/dev/null
ls -la "/Volumes/$APP_NAME-check"
hdiutil detach "/Volumes/$APP_NAME-check" >/dev/null
