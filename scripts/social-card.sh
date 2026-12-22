#!/bin/bash
# Renders brand/social-card.html to website/assets/social-card.png with Google Chrome.
# Run it again after the timeline screenshot or the headline changes.
set -euo pipefail
cd "$(dirname "$0")/.."

CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
PROFILE="$(mktemp -d "${TMPDIR:-/tmp}/tickless-card.XXXXXX")"
trap 'rm -rf "$PROFILE"' EXIT

"$CHROME" --headless=new --disable-gpu --hide-scrollbars --allow-file-access-from-files \
  --user-data-dir="$PROFILE" --window-size=1200,630 --force-device-scale-factor=1 \
  --screenshot="$PWD/website/assets/social-card.png" "file://$PWD/brand/social-card.html"
