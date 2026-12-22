#!/bin/bash
# Builds build/Tickless.app. Needs only the Swift toolchain (full Xcode is not required).
#   CONFIG=debug ./scripts/build-app.sh         debug build
#   UNIVERSAL=1 ./scripts/build-app.sh          Apple silicon + Intel in one binary
#   APP=some/dir/Tickless.app ./scripts/build-app.sh   build somewhere else
#   SIGN_IDENTITY="Apple Development: …" ./scripts/build-app.sh
# macOS ties a privacy approval (Accessibility, controlling a browser) to the app's
# "designated requirement". For an ad-hoc signature that is by default the hash of this
# exact binary, so every rebuild looked like a different app: the switch in System
# Settings stayed on while the new build was refused. The requirement below names the
# app by its identifier instead, so an approval survives rebuilds. A real identity
# (SIGN_IDENTITY) carries its own, stronger requirement and is used as is.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
VERSION="0.2.5"
APP="${APP:-build/Tickless.app}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Two programs go in the bundle: the app, and the MCP server an AI assistant can start.
PRODUCTS=(Tickless tickless-mcp)
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  for arch in arm64 x86_64; do
    swift build -c "$CONFIG" --triple "${arch}-apple-macosx14.0"
  done
  for product in "${PRODUCTS[@]}"; do
    SLICES=()
    for arch in arm64 x86_64; do
      SLICES+=("$(swift build -c "$CONFIG" --triple "${arch}-apple-macosx14.0" --show-bin-path)/$product")
    done
    lipo -create "${SLICES[@]}" -output "$APP/Contents/MacOS/$product"
  done
else
  swift build -c "$CONFIG"
  for product in "${PRODUCTS[@]}"; do
    cp "$(swift build -c "$CONFIG" --show-bin-path)/$product" "$APP/Contents/MacOS/$product"
  done
fi
for product in "${PRODUCTS[@]}"; do
  strip -x "$APP/Contents/MacOS/$product"
done

# Icon: draw once at 1024 px, then let the system tools make the sizes.
ICONSET="build/Tickless.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
swift scripts/make-icon.swift build/icon-1024.png
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" build/icon-1024.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" build/icon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Tickless.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Tickless</string>
    <key>CFBundleDisplayName</key><string>Tickless</string>
    <key>CFBundleIdentifier</key><string>app.tickless.Tickless</string>
    <key>CFBundleExecutable</key><string>Tickless</string>
    <key>CFBundleIconFile</key><string>Tickless</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>ar</string></array>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Tickless asks your browser for the address of the page in front, so time on websites can be filed under the right project. Nothing leaves this Mac.</string>
</dict>
</plist>
PLIST

# A folder per language is what tells macOS that Tickless speaks it: the standard menus and the
# save window follow, and Tickless can be given its own language in System Settings. The app's
# own text is in Sources/TicklessCore/Arabic.swift; only what macOS shows for it is here.
mkdir -p "$APP/Contents/Resources/en.lproj" "$APP/Contents/Resources/ar.lproj"
cat > "$APP/Contents/Resources/en.lproj/InfoPlist.strings" <<STRINGS
NSAppleEventsUsageDescription = "Tickless asks your browser for the address of the page in front, so time on websites can be filed under the right project. Nothing leaves this Mac.";
STRINGS
cat > "$APP/Contents/Resources/ar.lproj/InfoPlist.strings" <<STRINGS
NSAppleEventsUsageDescription = "يطلب Tickless من متصفّحك عنوان الصفحة المفتوحة، ليُصنَّف وقت المواقع ضمن المشروع الصحيح. لا يغادر أي شيء هذا الـ Mac.";
STRINGS

# The helper is signed first: the app's own signature seals everything inside the bundle.
MCP="$APP/Contents/MacOS/tickless-mcp"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  # A Developer ID build: hardened runtime and a timestamp, which notarization requires.
  codesign --force --options runtime --timestamp \
    --identifier app.tickless.Tickless.mcp --sign "$SIGN_IDENTITY" "$MCP"
  codesign --force --options runtime --timestamp \
    --entitlements scripts/Tickless.entitlements --sign "$SIGN_IDENTITY" "$APP"
else
  codesign --force --sign - --identifier app.tickless.Tickless.mcp "$MCP"
  codesign --force --sign - --requirements '=designated => identifier "app.tickless.Tickless"' "$APP"
fi
echo "Built $APP"
