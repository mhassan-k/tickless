#!/bin/bash
# Runs the core tests. With full Xcode, plain `swift test` works; with only the
# Command Line Tools, Swift Testing has to be pointed at explicitly.
set -euo pipefail
cd "$(dirname "$0")/.."

CLT=/Library/Developer/CommandLineTools
FLAGS=()
if [[ "$(xcode-select -p)" == "$CLT" ]]; then
  FW="$CLT/Library/Developer/Frameworks"
  FLAGS=(
    -Xswiftc -F -Xswiftc "$FW"
    -Xswiftc -plugin-path -Xswiftc "$CLT/usr/lib/swift/host/plugins/testing"
    # This toolchain ships _Testing_Foundation without its module files.
    -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays
    -Xlinker -F -Xlinker "$FW"
    -Xlinker -rpath -Xlinker "$FW"
  )
fi
# macOS ships bash 3.2, where expanding an empty array under `set -u` is an error.
swift test ${FLAGS[@]+"${FLAGS[@]}"} "$@"
