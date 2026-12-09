# Single source of truth for the marketing version and the build number,
# sourced by scripts/build-app.sh, scripts/make-dmg.sh and the release tooling.
#
# App Store Connect requires a new build number for every upload of the same
# marketing version, so bump APP_BUILD for every upload and APP_VERSION when the
# user-visible version changes.
APP_VERSION="1.0.1"
APP_BUILD="2"
