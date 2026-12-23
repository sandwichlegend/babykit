#!/bin/bash
# Snapshot tests of every app screen on a pinned iPhone simulator, in light-default and dark-xxxl, on up to 2 parallel
# workers (scripts/sim.sh with-e2e-slot --workers auto; BABYLOG_SNAPSHOT_WORKERS forces a count).
#   scripts/snapshot-test.sh                       compare against App/SnapshotTests/__Snapshots__
#   SNAPSHOT_RECORD=all scripts/snapshot-test.sh   re-record every reference (or "failed" for only the failing ones)
#   scripts/snapshot-test.sh --refresh             record changed images, then verify the full suite if any changed
# Failure images land in build/snapshots/failures.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/ios-runtime.sh
source scripts/ci-paths.sh

scripts/sim.sh reap --quiet || true

device_type="com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"
out=build/snapshots
results="$out/Snapshots.xcresult"

(cd App && xcodegen generate --quiet)
rm -rf "$out"
mkdir -p "$out/failures"

if [ -n "${BABYLOG_SNAPSHOT_WORKERS:-}" ]; then
  slot_flags=(--workers "$BABYLOG_SNAPSHOT_WORKERS")
else
  slot_flags=(--workers auto --max-workers 2)
fi

run_snapshots() {
  TEST_RUNNER_SNAPSHOT_TESTING_RECORD="$2" \
  TEST_RUNNER_SNAPSHOT_ARTIFACTS="$PWD/$out/failures" \
  BABYLOG_STAGE="$4" scripts/sim.sh with-e2e-slot "${slot_flags[@]}" bash -euo pipefail -c '
    source scripts/ios-runtime.sh
    source scripts/ci-paths.sh
    if [ "$3" = test ]; then babylog_prepare_dev_cache; fi
    nice_cmd=()
    [ "${GITHUB_ACTIONS:-}" = true ] || nice_cmd=(nice -n 10)
    simulator=$(babylog_test_simulator snapshots iPhone "$1")
    workers="${BABYLOG_SLOT_WORKERS:-1}"
    # With one worker xcodebuild boots this simulator itself. With more it tests on stock clones of it instead.
    if [ "$workers" -gt 1 ]; then
      parallel=(-parallel-testing-enabled YES -parallel-testing-worker-count "$workers")
    else
      babylog_slim_simulator "$simulator"
      parallel=(-parallel-testing-enabled NO)
    fi
    exec ${nice_cmd[@]+"${nice_cmd[@]}"} xcodebuild "$3" \
      -project App/babylog.xcodeproj \
      -scheme BabylogSnapshotTests \
      -destination "id=$simulator" \
      -derivedDataPath "$BABYLOG_RESOLVED_DERIVED_DATA" \
      -resultBundlePath "$2" \
      -quiet \
      "${parallel[@]}"
  ' _ "$device_type" "$3" "$1"
}

# SnapshotTesting reports each new or updated baseline as a failure. Never treat a
# crash, setup error, or unrelated assertion as permission to refresh main.
recorded_tests() {
  xcrun xcresulttool get test-results tests --path "$1" | jq -er '
    [.. | objects | select(.nodeType == "Test Case")] as $cases |
    [.. | objects | select(.nodeType == "Failure Message") | .name] as $errors |
    select(($errors | length) > 0 and all($errors[];
      test("^(failed - )?(Snapshot (\"[^\"]+\" )?does not match reference\\. A new snapshot was automatically recorded\\.|No reference was found on disk\\. Automatically recorded snapshot:)"))) |
    select(all($cases[]; .result == "Passed" or
      (.result == "Failed" and any(.children[]?; .nodeType == "Failure Message")))) |
    select(any($cases[]; .result == "Failed")) |
    $cases | length'
}

status=0
if [[ "${1:-}" == --refresh ]]; then
  recording="$out/Recording.xcresult"
  run_snapshots test failed "$recording" "Compare and record changes" || status=$?
  if ((status == 0)); then exit 0; fi
  if ((status != 65)) || ! count=$(recorded_tests "$recording"); then
    echo "Snapshot refresh stopped because the run had errors beyond baseline changes." >&2
    exit "$status"
  fi
  run_snapshots test-without-building never "$results" "Verify all snapshots"
  xcrun xcresulttool get test-results summary --path "$results" |
    jq -e --argjson count "$count" '.result == "Passed" and .passedTests == $count and .totalTestCount == $count' >/dev/null
  exit 0
fi

run_snapshots test "${SNAPSHOT_RECORD:-never}" "$results" "Snapshots" || status=$?

if [ "$status" -ne 0 ] && [ -d "$results" ]; then
  attachments="$out/attachments"
  if xcrun xcresulttool export attachments --path "$results" --output-path "$attachments" >/dev/null 2>&1; then
    jq -r '[.[].attachments[]] | group_by(.suggestedHumanReadableName | sub("^[a-z]+_[0-9]+_"; ""))[]
      | [(.[] | select(.suggestedHumanReadableName | startswith("failure_")) | .exportedFileName),
         (.[] | select(.suggestedHumanReadableName | startswith("difference_")) | .exportedFileName)]
      | select(length == 2) | join(" ")' "$attachments/manifest.json" \
      | while read -r failure difference; do
          for actual in "$out"/failures/*/*.png; do
            if cmp -s "$attachments/$failure" "$actual"; then cp "$attachments/$difference" "${actual%.png}.diff.png"; fi
          done
        done
    rm -rf "$attachments"
  fi
  echo "Snapshot failures: $out/failures" >&2
fi
exit "$status"
