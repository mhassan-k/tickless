#!/bin/bash
# Packages Tickless for sharing: dist/Tickless-<version>.dmg, a universal app (Apple silicon
# and Intel) in a window that says where to drag it. Does not touch build/Tickless.app.
#
# Plain run: the app is signed ad hoc. It works, but another Mac will say Apple could not
# verify it, and the first launch has to be approved under System Settings, Privacy & Security.
#
# To ship a build that opens on any Mac without that warning, you need an Apple Developer
# Program membership, then:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"   signs the app and the image
#   NOTARY_PROFILE=tickless-notary                                  sends it to Apple and staples the ticket
# Make the profile once with:
#   xcrun notarytool store-credentials tickless-notary --apple-id you@example.com --team-id TEAMID
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -d /Volumes/Tickless ]]; then
  echo "Note: a disk named Tickless is mounted. Eject it and run this again before you share" >&2
  echo "the image, so the window picture is recorded against the right place." >&2
fi

STAGE="build/dmg"
rm -rf "$STAGE"
mkdir -p "$STAGE" dist

UNIVERSAL=1 APP="$STAGE/Tickless.app" ./scripts/build-app.sh

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$STAGE/Tickless.app/Contents/Info.plist")"
DMG="dist/Tickless-$VERSION.dmg"
rm -f "$DMG"

# The picture behind the window, at both screen densities.
swift scripts/make-dmg-background.swift "$STAGE/background.png" 1
swift scripts/make-dmg-background.swift "$STAGE/background@2x.png" 2
tiffutil -cathidpicheck "$STAGE/background.png" "$STAGE/background@2x.png" -out "$STAGE/background.tiff" 2>/dev/null

# dmgbuild writes the window layout without scripting the Finder, so this also runs on a
# build machine with nobody logged in. It lives in its own folder under build/.
VENV="build/.dmg-venv"
if [[ ! -x "$VENV/bin/dmgbuild" ]]; then
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install --quiet --disable-pip-version-check "dmgbuild==1.6.5"
fi
"$VENV/bin/dmgbuild" -s scripts/dmg-settings.py \
  -D app="$STAGE/Tickless.app" -D background="$STAGE/background.tiff" \
  "Tickless" "$DMG" >/dev/null

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  KEYCHAIN_ARGS=()
  if [[ -n "${NOTARY_KEYCHAIN:-}" ]]; then KEYCHAIN_ARGS=(--keychain "$NOTARY_KEYCHAIN"); fi
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} --wait
  xcrun stapler staple "$DMG"
fi

# A copy with a name that never changes, so one link can always point at the newest release.
cp "$DMG" dist/Tickless.dmg

rm -rf "$STAGE"
echo "Created $DMG"
