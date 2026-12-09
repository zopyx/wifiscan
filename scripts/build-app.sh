#!/bin/zsh
# Assemble a real .app bundle from the SwiftPM build.
set -euo pipefail
cd "$(dirname "$0")/.."

# A restrictive umask makes codesign's CodeResources and productbuild's Payload
# directory unreadable for non-root users, which App Store Connect rejects with
# "files that are only readable by the root user".
umask 022

APP_NAME="AirScan"
DISPLAY_NAME="Wifi AirScan"
BUNDLE_ID="de.zopyx.airscan"
TEAM_ID="4PC9Z56E47"
source scripts/version.sh
VERSION="$APP_VERSION"
BUILD="$APP_BUILD"

CONFIG="${1:-release}"
APPSTORE=0
[[ "${2:-}" == "--mas" || "${1:-}" == "--mas" ]] && APPSTORE=1
if [[ "${1:-}" == "--mas" ]]; then CONFIG="release"; fi

echo "▸ building ($CONFIG)"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/$APP_NAME"

APP="build/$APP_NAME.app"
ENTITLEMENTS="Resources/$APP_NAME.entitlements"
if [[ "$APPSTORE" == "1" ]]; then
  APP="build/$APP_NAME-mas.app"
  echo "▸ App Store variant: $APP (sandboxed)"
fi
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
    <key>CFBundleName</key>            <string>$DISPLAY_NAME</string>
    <key>CFBundleDisplayName</key>     <string>$DISPLAY_NAME</string>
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

# Build stamp: which commit and when, so About can identify a shipped binary.
BUILD_COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
BUILD_BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '')"
BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
BUILD_DIRTY="false"
[[ -n "$(git status --porcelain 2>/dev/null || true)" ]] && BUILD_DIRTY="true"
INFOPLIST="$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :AirScanBuildCommit string $BUILD_COMMIT" "$INFOPLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :AirScanBuildCommit $BUILD_COMMIT" "$INFOPLIST"
/usr/libexec/PlistBuddy -c "Add :AirScanBuildBranch string $BUILD_BRANCH" "$INFOPLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :AirScanBuildBranch $BUILD_BRANCH" "$INFOPLIST"
/usr/libexec/PlistBuddy -c "Add :AirScanBuildDate string $BUILD_DATE" "$INFOPLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :AirScanBuildDate $BUILD_DATE" "$INFOPLIST"
/usr/libexec/PlistBuddy -c "Add :AirScanBuildDirty bool $BUILD_DIRTY" "$INFOPLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :AirScanBuildDirty $BUILD_DIRTY" "$INFOPLIST"
echo "▸ build stamp: $BUILD_COMMIT ${BUILD_BRANCH:-detached} $BUILD_DATE dirty=$BUILD_DIRTY"

if [[ "$APPSTORE" == "1" ]]; then
  # Mac App Store builds must also carry the identifiers from the profile;
  # codesign does not add them, Xcode does.
  MAS_ENTITLEMENTS="build/$APP_NAME-mas.entitlements"
  cp "$ENTITLEMENTS" "$MAS_ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $TEAM_ID.$BUNDLE_ID" "$MAS_ENTITLEMENTS" >/dev/null 2>&1 \
    || /usr/libexec/PlistBuddy -c "Set :com.apple.application-identifier $TEAM_ID.$BUNDLE_ID" "$MAS_ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $TEAM_ID" "$MAS_ENTITLEMENTS" >/dev/null 2>&1 \
    || /usr/libexec/PlistBuddy -c "Set :com.apple.developer.team-identifier $TEAM_ID" "$MAS_ENTITLEMENTS"
  ENTITLEMENTS="$MAS_ENTITLEMENTS"
fi

if [[ "$APPSTORE" == "1" ]] && [[ -f "build/$APP_NAME.provisionprofile" ]]; then
  cp "build/$APP_NAME.provisionprofile" "$APP/Contents/embedded.provisionprofile"
  echo "▸ embedded provisioning profile: build/$APP_NAME.provisionprofile"
fi

# Everything the bundle contains is now in place: normalise permissions before
# signing. App Store validation rejects bundles with files that are not
# world-readable ("only readable by root"), which a umask of 077 produces, and
# stale extended attributes have caused the same class of failure.
chmod -R a+rX "$APP"
xattr -cr "$APP"

if [[ "$APPSTORE" == "1" ]]; then
  DIST_IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/"Apple Distribution:|"3rd Party Mac Developer Application:/{print $2; exit}')}"
  if [[ -n "$DIST_IDENTITY" ]]; then
    echo "▸ signing for the App Store with: $DIST_IDENTITY"
    codesign --force --options runtime --timestamp \
      --entitlements "$ENTITLEMENTS" --sign "$DIST_IDENTITY" \
      --identifier "$BUNDLE_ID" "$APP" 2>&1 | sed 's/^/  /'
  else
    echo "▸ no App Store distribution identity — ad-hoc signing WITH sandbox entitlements"
    echo "  (runs locally; upload still needs an Apple Distribution certificate)"
    codesign --force --options runtime \
      --entitlements "$ENTITLEMENTS" --sign - \
      --identifier "$BUNDLE_ID" "$APP" 2>&1 | sed 's/^/  /'
  fi
  codesign --verify --verbose=1 "$APP" 2>&1 | sed 's/^/  /'
  echo "▸ entitlements in use:"
  codesign -d --entitlements :- "$APP" 2>/dev/null | plutil -p - 2>/dev/null | sed 's/^/  /'

  # codesign has just written CodeResources; make sure nothing in the bundle is
  # private before it is packaged.
  chmod -R a+rX "$APP"

  INSTALLER_IDENTITY="$(security find-identity -v -p basic 2>/dev/null \
    | awk '/"3rd Party Mac Developer Installer:|"Mac Installer Distribution:/{print $2; exit}')"
  PKG="build/$APP_NAME-$VERSION.pkg"
  if [[ -n "$INSTALLER_IDENTITY" ]]; then
    productbuild --component "$APP" /Applications --sign "$INSTALLER_IDENTITY" "$PKG"
  else
    productbuild --component "$APP" /Applications "$PKG"
  fi
  echo "▸ upload package: $PKG ($(du -h "$PKG" | cut -f1))"
  du -sh "$APP"
  exit 0
fi

# Prefer a Developer ID (notarizable, stable), then an Apple Development cert
# (stable enough for TCC across rebuilds), then ad-hoc.
# TCC keys an ad-hoc bundle by cdhash, so every rebuild looks like a new app and
# re-prompts for Location; a certificate keeps the grant.
IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
  | awk '/"Developer ID Application:/{print $2; exit}')}"
IS_DEVELOPER_ID=1
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/"Apple Development:/{print $2; exit}')"
  IS_DEVELOPER_ID=0
fi

if [[ -n "$IDENTITY" && "$IS_DEVELOPER_ID" == "1" ]]; then
  echo "▸ signing with Developer ID: $IDENTITY"
  # Hardened runtime + secure timestamp: required for notarization.
  codesign --force --deep --options runtime --timestamp \
    --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP" 2>&1 | sed 's/^/  /'
elif [[ -n "$IDENTITY" ]]; then
  echo "▸ signing with: $IDENTITY (not notarizable — needs a Developer ID cert)"
  codesign --force --deep --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP" 2>&1 | sed 's/^/  /'
else
  echo "▸ no signing identity found — ad-hoc signing (Location may re-prompt after rebuilds)"
  codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP" 2>&1 | sed 's/^/  /'
fi
echo "▸ bundle: $APP"
codesign --verify --verbose=1 "$APP" 2>&1 | sed 's/^/  /'
du -sh "$APP"
