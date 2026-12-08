#!/bin/zsh
# Rebuild and render every UI scene to shots/*.png.
# Pass --live to include one render of real hardware data.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build
rm -rf shots
./.build/debug/AirScan --snapshot shots "$@"
ls -la shots
