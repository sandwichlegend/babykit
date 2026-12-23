#!/bin/bash
# Runs SwiftPM unit tests, builds simulator schemes, and runs BabylogAppTests.
#   scripts/test.sh                run swift test, build babylog-dev (for testing), BabylogWatch, and babylog, and run BabylogAppTests
#   scripts/test.sh --dev          skip the Prod babylog simulator build (used by PR CI and Dev TestFlight)
#   scripts/test.sh --swift-only   run only swift test (no simulator, no Xcode build)
#   scripts/test.sh --xcode-only   skip swift test, run only Xcode builds + BabylogAppTests
set -euo pipefail
cd "$(dirname "$0")/.."

source scripts/ios-runtime.sh
source scripts/ci-paths.sh

run_swift=1
run_xcode=1
build_prod=1
while (($#)); do
  case "$1" in
    --dev) build_prod=0 ;;
    --swift-only) run_xcode=0 ;;
    --xcode-only) run_swift=0 ;;
    *) echo "Usage: scripts/test.sh [--dev] [--swift-only|--xcode-only]" >&2; exit 2 ;;
  esac
  shift
done

nice_cmd=()
[ "${GITHUB_ACTIONS:-}" = true ] || nice_cmd=(nice -n 10)

if [ "$run_swift" -eq 1 ]; then
  spm_args=()
  [ -z "$BABYLOG_RESOLVED_SPM_CACHE" ] || spm_args+=(--scratch-path "$BABYLOG_RESOLVED_SPM_CACHE")
  # swift test boots no simulator and finishes in seconds, so it doesn't hold a simulator slot.
  ${nice_cmd[@]+"${nice_cmd[@]}"} swift test ${spm_args[@]+"${spm_args[@]}"}
fi

if [ "$run_xcode" -eq 0 ]; then
  exit 0
fi

(cd App && xcodegen generate --quiet)

# Build once for testing (compiles babylog-dev, BabylogAppTests, and BabylogUITests for the host arch only).
BABYLOG_STAGE="Dev build" scripts/sim.sh with-e2e-slot bash -euo pipefail -c '
  source scripts/ios-runtime.sh
  source scripts/ci-paths.sh
  nice_cmd=()
  [ "${GITHUB_ACTIONS:-}" = true ] || nice_cmd=(nice -n 10)
  babylog_prepare_dev_cache
  simulator="${BABYLOG_SIMULATOR_ID:-$(babylog_test_simulator e2e iPhone)}"
  exec ${nice_cmd[@]+"${nice_cmd[@]}"} xcodebuild build-for-testing \
    -project App/babylog.xcodeproj \
    -scheme babylog-dev \
    -destination "id=$simulator" \
    -derivedDataPath "$BABYLOG_RESOLVED_DERIVED_DATA" \
    -quiet
'

BABYLOG_STAGE="Watch build" scripts/sim.sh with-e2e-slot ${nice_cmd[@]+"${nice_cmd[@]}"} xcodebuild build \
  -project App/babylog.xcodeproj \
  -scheme BabylogWatch \
  -destination "generic/platform=watchOS Simulator" \
  -derivedDataPath "${BABYLOG_RESOLVED_DERIVED_DATA%/}-Watch" \
  ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=YES \
  -quiet

# Run app-hosted unit tests against the already-built products without rebuilding.
BABYLOG_STAGE="BabylogAppTests" scripts/sim.sh with-e2e-slot bash -euo pipefail -c '
  source scripts/ios-runtime.sh
  source scripts/ci-paths.sh
  nice_cmd=()
  [ "${GITHUB_ACTIONS:-}" = true ] || nice_cmd=(nice -n 10)
  simulator="${BABYLOG_SIMULATOR_ID:-$(babylog_test_simulator e2e iPhone)}"
  babylog_slim_simulator "$simulator"
  exec ${nice_cmd[@]+"${nice_cmd[@]}"} xcodebuild test-without-building \
    -project App/babylog.xcodeproj \
    -scheme babylog-dev \
    -only-testing:BabylogAppTests \
    -destination "id=$simulator" \
    -derivedDataPath "$BABYLOG_RESOLVED_DERIVED_DATA" \
    -parallel-testing-enabled NO \
    -quiet
'

if [ "$build_prod" -eq 1 ]; then
  BABYLOG_STAGE="Prod build" scripts/sim.sh with-e2e-slot ${nice_cmd[@]+"${nice_cmd[@]}"} xcodebuild build \
    -project App/babylog.xcodeproj \
    -scheme babylog \
    -destination "generic/platform=iOS Simulator" \
    -derivedDataPath "$BABYLOG_RESOLVED_DERIVED_DATA" \
    ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=YES \
    -quiet
fi
