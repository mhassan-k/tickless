#!/bin/bash
# Runs the core tests with coverage, prints the report for Sources/TicklessCore, and fails
# when line coverage drops under COVERAGE_MIN (default 75). Also writes build/coverage.json,
# the small file the README's coverage badge is drawn from, and build/coverage.lcov.
set -euo pipefail
cd "$(dirname "$0")/.."

MIN="${COVERAGE_MIN:-75}"
./scripts/test.sh --enable-code-coverage

BIN="$(swift build --show-bin-path)"
PROFILE="$BIN/codecov/default.profdata"
TESTS="$BIN/TicklessPackageTests.xctest/Contents/MacOS/TicklessPackageTests"

xcrun llvm-cov report "$TESTS" -instr-profile "$PROFILE" Sources/TicklessCore | tee build-coverage.txt
PERCENT="$(awk '$1 == "TOTAL" { sub("%", "", $10); print $10 }' build-coverage.txt)"
rm -f build-coverage.txt
ROUNDED="$(printf '%.0f' "$PERCENT")"

if   (( ROUNDED >= 90 )); then COLOR=brightgreen
elif (( ROUNDED >= 80 )); then COLOR=green
elif (( ROUNDED >= 70 )); then COLOR=yellowgreen
elif (( ROUNDED >= 60 )); then COLOR=yellow
else COLOR=red
fi

mkdir -p build
printf '{"schemaVersion":1,"label":"core coverage","message":"%s%%","color":"%s"}\n' "$ROUNDED" "$COLOR" > build/coverage.json
xcrun llvm-cov export "$TESTS" -instr-profile "$PROFILE" -format lcov Sources/TicklessCore > build/coverage.lcov

echo
echo "Line coverage of TicklessCore: ${PERCENT}% (minimum ${MIN}%)"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then echo "percent=$PERCENT" >> "$GITHUB_OUTPUT"; fi
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  echo "### Coverage: ${PERCENT}% of TicklessCore lines (minimum ${MIN}%)" >> "$GITHUB_STEP_SUMMARY"
fi
if (( ROUNDED < MIN )); then
  echo "Coverage is under the minimum." >&2
  exit 1
fi
