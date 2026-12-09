#!/usr/bin/env bash
# Builds the screen recorder used for App Review recordings.
#
# It is a real .app bundle on purpose: TCC grants Screen Recording to a bundle
# identity, not to a bare Mach-O, so the recorder must have an Info.plist and be
# signed — with the same identity every time, or the grant is lost on rebuild.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Recorder/AirScanRecorder.app"
mkdir -p "$APP/Contents/MacOS"
cp Tools/Recorder/Info.plist "$APP/Contents/Info.plist"

swiftc -O -target arm64-apple-macos14.0 \
  Tools/Recorder/main.swift \
  -o "$APP/Contents/MacOS/AirScanRecorder" \
  -framework AVFoundation -framework AppKit

IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
  | awk '/"Apple Development:/{print $2; exit}')}"
if [[ -n "$IDENTITY" ]]; then
  codesign --force --sign "$IDENTITY" --timestamp=none "$APP" 2>&1 | sed 's/^/  /'
else
  echo "  ! no signing identity, using ad-hoc (TCC grant will not survive rebuilds)"
  codesign --force --sign - "$APP"
fi

echo "▸ $APP"
codesign -dv "$APP" 2>&1 | grep -E "Identifier|Authority" | sed 's/^/  /'
