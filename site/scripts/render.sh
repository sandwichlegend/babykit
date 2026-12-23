#!/bin/bash
# Renders the site's iPhone and iPad screens from this checkout's app into build/site-shots.
#   site/scripts/render.sh              every screen
#   site/scripts/render.sh testGoals    one test's screens, keeping the rest
set -euo pipefail
cd "$(dirname "$0")/../.."
source scripts/ios-runtime.sh
source scripts/ci-paths.sh

out="$PWD/build/site-shots"
test_file=App/SnapshotTests/SiteScreenshots.swift
[ $# -gt 0 ] || rm -rf "$out"
mkdir -p "$out"
trap 'rm -f "$test_file"; (cd App && xcodegen generate --quiet)' EXIT
cp site/scripts/SiteScreenshots.swift "$test_file"
(cd App && xcodegen generate --quiet)
babylog_prepare_dev_cache

simulator=$(babylog_test_simulator snapshots iPhone com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
TEST_RUNNER_SITE_SHOTS="$out" scripts/sim.sh with-e2e-slot xcodebuild test \
  -project App/babylog.xcodeproj -scheme BabylogSnapshotTests -destination "id=$simulator" \
  -derivedDataPath "$BABYLOG_RESOLVED_DERIVED_DATA" -parallel-testing-enabled NO -quiet \
  "-only-testing:BabylogSnapshotTests/SiteScreenshots${1:+/$1}"
ls "$out" | wc -l
