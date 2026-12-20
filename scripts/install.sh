#!/bin/bash
# Installs the newest Tickless release into Applications.
#
#   curl -fsSL https://raw.githubusercontent.com/mhassan-k/tickless/main/scripts/install.sh | bash
#
# What it does, in order:
#   1. Downloads Tickless.dmg from the latest GitHub release.
#   2. Checks the download against the SHA-256 that GitHub publishes for it.
#   3. Copies Tickless.app into /Applications (or ~/Applications if that is not writable),
#      replacing an older copy. A running Tickless is closed first.
#   4. Opens Tickless.
#
# Good to know: Tickless is not notarized by Apple. macOS shows its "could not verify"
# warning for apps downloaded in a browser. A file fetched with curl is not marked that
# way, so the app installed here opens without the warning. You are trusting this script
# and the release it downloads, so read both if you want to be sure.
#
# TICKLESS_INSTALL_DIR=/some/folder   install somewhere else
# TICKLESS_NO_OPEN=1                  do not open the app afterwards
set -euo pipefail

REPO="mhassan-k/tickless"
DMG_URL="https://github.com/$REPO/releases/latest/download/Tickless.dmg"
API_URL="https://api.github.com/repos/$REPO/releases/latest"

say() { printf '%s\n' "$*"; }
fail() { printf 'Tickless installer: %s\n' "$*" >&2; exit 1; }

WORK=""
MOUNT=""
cleanup() {
  [[ -n "$MOUNT" ]] && hdiutil detach "$MOUNT" -quiet 2>/dev/null
  [[ -n "$WORK" ]] && rm -rf "$WORK"
  return 0
}

main() {
  [[ "$(uname -s)" == "Darwin" ]] || fail "Tickless runs on macOS only."
  local major
  major="$(sw_vers -productVersion | cut -d. -f1)"
  [[ "$major" -ge 14 ]] || fail "Tickless needs macOS 14 or later. This Mac has $(sw_vers -productVersion)."

  WORK="$(mktemp -d "${TMPDIR:-/tmp}/tickless-install.XXXXXX")"
  MOUNT="$WORK/disk"
  trap cleanup EXIT

  say "Downloading Tickless..."
  curl -fL --progress-bar -o "$WORK/Tickless.dmg" "$DMG_URL" || fail "The download failed. Check your connection and try again."

  # GitHub publishes a SHA-256 for every release file. Compare when it can be read.
  local expected actual
  expected="$(curl -fsSL --max-time 20 "$API_URL" 2>/dev/null \
    | awk -F'"' '/"name": "Tickless.dmg"/ { found = 1 } found && /"digest":/ { sub("sha256:", "", $4); print $4; exit }' || true)"
  actual="$(shasum -a 256 "$WORK/Tickless.dmg" | cut -d' ' -f1)"
  if [[ -n "$expected" ]]; then
    [[ "$expected" == "$actual" ]] || fail "The download does not match the published checksum. Nothing was installed."
    say "Checksum matches the release."
  else
    say "Could not read the published checksum, so the download was not compared."
    say "SHA-256 of the download: $actual"
  fi

  mkdir "$MOUNT"
  hdiutil attach "$WORK/Tickless.dmg" -mountpoint "$MOUNT" -nobrowse -readonly -quiet \
    || fail "The disk image could not be opened."
  [[ -d "$MOUNT/Tickless.app" ]] || fail "The disk image has no Tickless.app in it."
  local version
  version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$MOUNT/Tickless.app/Contents/Info.plist")"

  local dir="${TICKLESS_INSTALL_DIR:-/Applications}"
  if [[ -z "${TICKLESS_INSTALL_DIR:-}" && ! -w "$dir" ]]; then dir="$HOME/Applications"; fi
  mkdir -p "$dir"
  local app="$dir/Tickless.app"

  # A running copy is closed when it is about to be replaced or when the new one will be opened.
  if pgrep -x Tickless >/dev/null 2>&1 && [[ -d "$app" || -z "${TICKLESS_NO_OPEN:-}" ]]; then
    say "Closing the running Tickless..."
    pkill -x Tickless || true
    local tries=0
    while pgrep -x Tickless >/dev/null 2>&1 && [[ $tries -lt 20 ]]; do sleep 0.25; tries=$((tries + 1)); done
  fi

  say "Installing Tickless $version in $dir..."
  rm -rf "$app"
  ditto "$MOUNT/Tickless.app" "$app"
  codesign --verify --deep --strict "$app" 2>/dev/null || fail "The installed app failed its signature check."

  say "Done. Tickless $version is in $dir."
  if [[ -z "${TICKLESS_NO_OPEN:-}" ]]; then
    open "$app"
    say "Tickless is open. Look for its clock in the menu bar, then press Allow in its notice"
    say "so it can read window titles."
  fi
}

# Everything runs from here, so a download that stops halfway runs nothing.
main "$@"
