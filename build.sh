#!/bin/bash
# Builds, signs (Developer ID), notarizes and staples dist/markDrop-$VERSION.dmg.
# Signing needs an unlocked login keychain: run from Tom's Terminal, or via the
# com.mrclaude.markdrop-release launchd agent (scripts/release-agent.sh).
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="markDrop"
VERSION="0.1.2"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
IDENTITY="Developer ID Application: Thomas Robertson (4RQBJ49K9T)"
# Notarization uses an App Store Connect API key. Put NOTARY_KEY (path to the .p8),
# NOTARY_KEY_ID and NOTARY_ISSUER in release.env (gitignored) or the environment.
[ -f release.env ] && source release.env
: "${NOTARY_KEY:?set NOTARY_KEY in release.env}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER:?}"

APP="dist/stage/${APP_NAME}.app"
DMG="dist/${APP_NAME}-${VERSION}.dmg"

echo "== swift build (universal) =="
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/${APP_NAME}"

echo "== bundle =="
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
ln -s /Applications dist/stage/Applications
cp "$BIN" "$APP/Contents/MacOS/${APP_NAME}"
cp Sources/${APP_NAME}/Resources/Info.plist "$APP/Contents/Info.plist"
cp Sources/${APP_NAME}/Resources/AppIcon.icns "$APP/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUMBER}" "$APP/Contents/Info.plist"

echo "== codesign =="
codesign --force --options runtime --timestamp \
  --entitlements Sources/${APP_NAME}/Resources/${APP_NAME}.entitlements \
  --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "== dmg =="
hdiutil create -volname "$APP_NAME" -srcfolder dist/stage -ov -format UDZO "$DMG" >/dev/null
codesign --force --timestamp --sign "$IDENTITY" "$DMG"

echo "== notarize =="
xcrun notarytool submit "$DMG" --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

echo "== alfred workflow =="
/usr/bin/python3 alfred/build_workflow.py "$VERSION"

echo "== done: $DMG =="
