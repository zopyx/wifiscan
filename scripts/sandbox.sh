#!/bin/zsh
# Create (or refresh) one isolated build sandbox per parallel workstream.
# Idempotent: rerunning re-syncs the shared contracts into every sandbox.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"

STREAMS=(inspector about tests icon)

SHARED=(
  Package.swift
  Sources/AirScanCore
  Sources/AirScan/Theme.swift
  Sources/AirScan/AppModel.swift
  Sources/AirScan/SidebarView.swift
  Sources/AirScan/RootView.swift
  Sources/AirScan/NetworksView.swift
  Sources/AirScan/ChannelsView.swift
  Sources/AirScan/AboutView.swift
  Sources/AirScan/InspectorView.swift
  Sources/AirScan/Snapshot.swift
  Sources/AirScan/AirScanApp.swift
  Tests/AirScanCoreTests
  scripts
)

for stream in "${STREAMS[@]}"; do
  dir="$ROOT/work/$stream"
  mkdir -p "$dir"
  for item in "${SHARED[@]}"; do
    src="$ROOT/$item"
    [[ -e "$src" ]] || continue
    mkdir -p "$dir/$(dirname "$item")"
    rsync -a --delete "$src" "$dir/$(dirname "$item")/"
  done
  # Each stream also gets the two files that only it owns.
  case "$stream" in
    inspector) cp "$ROOT/Sources/AirScan/InspectorView.swift" "$dir/Sources/AirScan/InspectorView.swift" ;;
    about)     cp "$ROOT/Sources/AirScan/AboutView.swift"     "$dir/Sources/AirScan/AboutView.swift" ;;
  esac
  mkdir -p "$dir/shots"
  echo "sandbox ready: $dir"
done

# Icon stream needs no Swift package at all.
echo "done"
