#!/bin/bash
# Packages Tickless for sharing: dist/Tickless-<version>.dmg with the app (Apple silicon
# and Intel) and a shortcut to Applications. Does not touch build/Tickless.app.
#
# The app is signed ad hoc unless SIGN_IDENTITY names a Developer ID, and it is not
# notarized, so on another Mac the first launch has to be approved by hand:
# open it once, then System Settings ▸ Privacy & Security ▸ "Open Anyway".
set -euo pipefail
cd "$(dirname "$0")/.."

STAGE="build/dmg"
rm -rf "$STAGE"
mkdir -p "$STAGE" dist

UNIVERSAL=1 APP="$STAGE/Tickless.app" ./scripts/build-app.sh
ln -s /Applications "$STAGE/Applications"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$STAGE/Tickless.app/Contents/Info.plist")"
DMG="dist/Tickless-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Tickless" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$STAGE"
echo "Created $DMG"
