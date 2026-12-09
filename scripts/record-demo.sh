#!/usr/bin/env bash
# Records the App Review walkthrough: launches the recorder, then AirScan in
# demo-flow mode, and stops when the recorder exits.
#
#   ./scripts/record-demo.sh [output.mov]
#
# Needs a Screen Recording grant for build/Recorder/AirScanRecorder.app once.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${1:-build/airscan-demo.mov}"
[[ "$OUT" = /* ]] || OUT="$PWD/$OUT"

if pgrep -f "AirScan.app/Contents/MacOS/AirScan" >/dev/null; then
  echo "▸ closing the running AirScan instance so the video starts with a launch"
  osascript -e 'tell application "AirScan" to quit' 2>/dev/null || pkill -f "AirScan.app/Contents/MacOS/AirScan"
  sleep 2
fi

./scripts/build-app.sh release 2>&1 | tail -2

echo "▸ recording to $OUT"
open -a "$PWD/build/Recorder/AirScanRecorder.app" --args \
  --out "$OUT" --seconds 84 --delay 6 \
  --app "$PWD/build/AirScan.app" --args demo-flow

while pgrep -f "AirScanRecorder.app/Contents/MacOS/AirScanRecorder" >/dev/null; do
  sleep 2
done

if [[ ! -s "$OUT" ]]; then
  echo "✗ no recording written — is Screen Recording granted to AirScanRecorder?"
  echo "  System Settings → Privacy & Security → Screen Recording → enable AirScanRecorder"
  exit 1
fi

ffprobe -v error -show_entries format=duration,size:stream=width,height,codec_name \
  -of default=noprint_wrappers=1 "$OUT"
echo "✓ $OUT"
