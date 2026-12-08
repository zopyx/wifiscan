#!/bin/zsh
# Sign with a Developer ID, notarize with Apple and staple the ticket.
#
# Prerequisites (one-time, interactive — cannot be automated):
#   1. Apple Developer Program membership for the team.
#   2. A "Developer ID Application" certificate in the login keychain
#      (developer.apple.com → Certificates, or Xcode → Settings → Accounts →
#      Manage Certificates → + → Developer ID Application).
#   3. Notary credentials stored once:
#        xcrun notarytool store-credentials AirScanNotary \
#          --apple-id <apple-id> --team-id <TEAMID> \
#          --password <app-specific-password>
#      …or an App Store Connect API key: --key AuthKey_XXXX.p8 --key-id … --issuer …
#
# Usage: ./scripts/notarize.sh [path/to/AirScan.app]
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${1:-build/AirScan.app}"
PROFILE="${NOTARY_PROFILE:-AirScanNotary}"
BUNDLE_ID="de.zopyx.airscan"

[[ -d "$APP" ]] || { echo "✗ $APP not found — run ./scripts/build-app.sh release first"; exit 1; }

IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
  | awk '/"Developer ID Application:/{sub(/.*": /, ""); print $2; exit}')}"

if [[ -z "$IDENTITY" ]]; then
  cat <<'MSG'
✗ No "Developer ID Application" identity in the keychain.
  Notarization is only accepted for Developer ID signatures; an "Apple Development"
  certificate (what build-app.sh falls back to) is rejected by the notary service.

  Create the certificate at developer.apple.com → Certificates → + →
  Developer ID Application, download it, double-click to install, then rerun this.
MSG
  exit 1
fi

echo "▸ identity: $IDENTITY"

# Hardened runtime and a secure timestamp are both required by the notary service.
echo "▸ re-signing with hardened runtime + timestamp"
codesign --force --deep --options runtime --timestamp \
  --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "▸ building the upload archive"
ZIP="build/AirScan-notarize.zip"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "▸ submitting (this usually takes 1–5 minutes)"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait

echo "▸ stapling"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

echo "▸ gatekeeper assessment (must print 'accepted')"
spctl -a -vvv "$APP"

echo "▸ done: $APP is signed, notarized and stapled"
