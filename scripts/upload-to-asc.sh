#!/bin/zsh
# Upload a signed .pkg to App Store Connect with the team's API key.
#
# The package must be signed with an "Apple Distribution" certificate (and an
# installer identity), otherwise the transporter rejects it. Credentials come
# from ASC_API_KEY_ID / ASC_API_ISSUER_ID (direnv) and
# ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8.
#
# Usage: ./scripts/upload-to-asc.sh [build/AirScan-1.0.1.pkg]
set -euo pipefail
cd "$(dirname "$0")/.."

PKG="${1:-build/AirScan-1.0.1.pkg}"
[[ -f "$PKG" ]] || { echo "✗ $PKG not found — run ./scripts/build-app.sh --mas first"; exit 1; }

KEY_ID="${ASC_API_KEY_ID:-}"
ISSUER="${ASC_API_ISSUER_ID:-}"
if [[ -z "$KEY_ID" || -z "$ISSUER" ]]; then
  [[ -f "$HOME/.envrc" ]] && source "$HOME/.envrc" >/dev/null 2>&1 || true
  KEY_ID="${ASC_API_KEY_ID:-}"
  ISSUER="${ASC_API_ISSUER_ID:-}"
fi
[[ -n "$KEY_ID" && -n "$ISSUER" ]] || { echo "✗ ASC_API_KEY_ID / ASC_API_ISSUER_ID not set"; exit 1; }

KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8"
[[ -f "$KEY_PATH" ]] || { echo "✗ API key missing: $KEY_PATH"; exit 1; }

echo "▸ package: $PKG"
echo "▸ signing state:"
codesign --verify --verbose=1 "$(mktemp -d)/../does-not-exist" 2>/dev/null || true
pkgutil --check-signature "$PKG" 2>&1 | sed 's/^/  /' || true

if ! pkgutil --check-signature "$PKG" 2>/dev/null | grep -q "Apple Distribution\|3rd Party Mac Developer Installer"; then
  cat <<'MSG'

✗ The package is not signed with an App Store installer identity, so upload will
  be rejected. Produce it with an Apple Distribution certificate:
      ./scripts/build-app.sh --mas
  (build-app.sh signs with such an identity automatically once it is installed.)
MSG
  exit 1
fi

echo "▸ uploading with the App Store Connect API key (key id ${KEY_ID})"
xcrun iTMSTransporter \
  -m upload \
  -assetFile "$PKG" \
  -apiKey "$KEY_ID" \
  -apiIssuer "$ISSUER" \
  -v informational
