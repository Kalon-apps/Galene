#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:-release}"
SIGN_AND_NOTARIZE="${2:-true}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="${GALENE_APP_NAME:-Galene}"
BUNDLE_ID="${GALENE_BUNDLE_ID:-dev.galene.Galene}"
case "$APP_NAME" in
  .|..|*/*)
    echo "package-app: the app name must be a single directory name" >&2
    exit 1
    ;;
esac
APP_DIR="$ROOT_DIR/dist/$APP_NAME.app"
SWIFT_BUILD_ARGS=(-c "$CONFIG" --arch arm64)

# Signing identity and notarization profile
SIGNING_IDENTITY="${GALENE_SIGNING_IDENTITY:--}"
NOTARIZE_PROFILE="${GALENE_NOTARIZE_PROFILE:-Galene-Notarize}"
ENTITLEMENTS="$ROOT_DIR/Galene.entitlements"

if [ "$SIGN_AND_NOTARIZE" = "true" ]; then
  if [ "$SIGNING_IDENTITY" = "-" ]; then
    echo "package-app: set GALENE_SIGNING_IDENTITY to your own Developer ID to sign and notarize" >&2
    exit 1
  fi
  echo "Running release checks..."
  make -C "$ROOT_DIR" release-check
fi

echo "Building Galene arm64 binary ($CONFIG)..."
swift build "${SWIFT_BUILD_ARGS[@]}"
BUILD_DIR="$(swift build "${SWIFT_BUILD_ARGS[@]}" --show-bin-path)"
EXECUTABLE="$BUILD_DIR/Galene"
CLI_EXECUTABLE="$BUILD_DIR/galenectl"

echo "Verifying arm64 binaries..."
lipo -info "$EXECUTABLE"
lipo -info "$CLI_EXECUTABLE"

echo "Packaging $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$EXECUTABLE" "$APP_DIR/Contents/MacOS/Galene"
cp "$CLI_EXECUTABLE" "$APP_DIR/Contents/MacOS/galenectl"
cp "$ROOT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"
if command -v plutil >/dev/null 2>&1; then
  plutil -replace GALENEGitHash -string "$(git -C "$ROOT_DIR" rev-parse --short HEAD 2>/dev/null || echo SNAPSHOT)" "$APP_DIR/Contents/Info.plist"
  if [ "$APP_NAME" != "Galene" ] || [ "$BUNDLE_ID" != "dev.galene.Galene" ]; then
    plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$APP_DIR/Contents/Info.plist"
    plutil -replace CFBundleName -string "$APP_NAME" "$APP_DIR/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string "$APP_NAME" "$APP_DIR/Contents/Info.plist"
  fi
fi
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
mkdir -p "$APP_DIR/Contents/Resources/Licenses"
cp "$ROOT_DIR/LICENSE" "$APP_DIR/Contents/Resources/Licenses/Galene-LICENSE.txt"
cp "$ROOT_DIR/Sources/GaleneLuau/LICENSE.txt" "$APP_DIR/Contents/Resources/Licenses/Luau-LICENSE.txt"
cp "$ROOT_DIR/Sources/GaleneLuau/lua_LICENSE.txt" "$APP_DIR/Contents/Resources/Licenses/Lua-LICENSE.txt"
cp "$ROOT_DIR/Resources/Licenses/"*.txt "$APP_DIR/Contents/Resources/Licenses/"
cp -R "$BUILD_DIR/Galene_Galene.bundle" "$APP_DIR/Contents/Resources/"

if command -v plutil >/dev/null 2>&1; then
  plutil -lint "$APP_DIR/Contents/Info.plist" >/dev/null
fi

if [ "$SIGN_AND_NOTARIZE" = "true" ]; then
  echo "Signing $APP_DIR with hardened runtime..."
  codesign --force --options runtime --sign "$SIGNING_IDENTITY" --timestamp "$APP_DIR/Contents/MacOS/galenectl"
  codesign --force --options runtime --entitlements "$ENTITLEMENTS" --sign "$SIGNING_IDENTITY" --timestamp "$APP_DIR/Contents/MacOS/Galene"
  codesign --force --options runtime --entitlements "$ENTITLEMENTS" --sign "$SIGNING_IDENTITY" --timestamp "$APP_DIR"

  echo "Verifying signature..."
  codesign --verify --verbose "$APP_DIR"

  echo "Creating ZIP for notarization..."
  ZIP_PATH="$ROOT_DIR/dist/Galene.zip"
  rm -f "$ZIP_PATH"
  ditto -c -k --keepParent "$APP_DIR" "$ZIP_PATH"

  echo "Submitting for notarization (this may take a few minutes)..."
  xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARIZE_PROFILE" --wait --timeout "${GALENE_NOTARIZE_TIMEOUT:-30m}"

  echo "Stapling notarization ticket..."
  xcrun stapler staple "$APP_DIR"

  echo "Verifying notarization..."
  spctl --assess --verbose=2 "$APP_DIR"

  echo "Checking distribution readiness..."
  syspolicy_check distribution "$APP_DIR"

  rm -f "$ZIP_PATH"
  echo "Done! $APP_DIR is signed and notarized."
elif [ "$SIGN_AND_NOTARIZE" = "dev" ]; then
  if [ "$SIGNING_IDENTITY" != "-" ] && security find-identity -v -p codesigning | grep -qF "$SIGNING_IDENTITY"; then
    IDENTITY="$SIGNING_IDENTITY"
  else
    IDENTITY="-"
    echo "Using ad-hoc signing. macOS asks for the permissions again after every rebuild." >&2
  fi
  echo "Signing $APP_DIR for development (identity: $IDENTITY)..."
  codesign --force --sign "$IDENTITY" "$APP_DIR/Contents/MacOS/galenectl"
  codesign --force --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP_DIR/Contents/MacOS/Galene"
  codesign --force --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP_DIR"
  codesign --verify --verbose "$APP_DIR"
  echo "Done. Launch with 'open $APP_DIR' so LaunchServices assigns the app identity."
else
  echo "Done. Open $APP_DIR to grant Accessibility permissions."
  echo "Note: App is not signed. Run with 'release true' to sign and notarize."
fi
