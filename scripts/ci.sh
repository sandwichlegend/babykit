#!/bin/bash
# The merge gate: lint, unit tests, and the CloudKit schema check against CI_BASE_REF, alongside the simulator build +
# BabylogAppTests, then E2E. Extended UI checks run snapshots separately.
#   scripts/ci.sh          fast tier: builds babylog-dev once, runs BabylogAppTests, and runs affected E2E tests
#                          (including smoke when shared files change)
#   scripts/ci.sh --full   full tier: also builds Prod babylog and runs the whole E2E suite whenever App/ or Sources/
#                          changed since CI_BASE_REF, or always with no CI_BASE_REF; Nightly and manual ci.yml use this
#   scripts/ci.sh --nightly   Nightly only. Prepare the signed archive in parallel with E2E, without uploading.
set -euo pipefail
cd "$(dirname "$0")/.."

case "${1:-}" in
  "")
    test_args=(--dev)
    e2e=(--test-without-building --affected-since "${CI_BASE_REF:-origin/main}")
    glance_base="${CI_BASE_REF:-origin/main}"
    ;;
  --full|--nightly)
    test_args=()
    e2e=(--test-without-building --changed-since "${CI_BASE_REF:-}")
    glance_base=""
    gate=full
    archive_jobs=2
    if [[ "$1" == --nightly && "${BABYLOG_NIGHTLY_E2E:-}" == critical ]]; then
      e2e+=(--smoke)
      gate=critical
      archive_jobs="${BABYLOG_NIGHTLY_ARCHIVE_JOBS:-2}"
    fi
    ;;
  *) echo "Usage: scripts/ci.sh [--full|--nightly]" >&2; exit 2 ;;
esac

# The fast checks use the SwiftPM scratch path and the Xcode build uses DerivedData, so they run side by side.
fast_log=$(mktemp -t babylog-ci-fast)
# Put the background fast checks in their own process group so stopping ci.sh kills nested children like swift test.
GLANCE_CHECK_BASE="$glance_base" /usr/bin/perl -e 'setpgrp(0, 0); exec @ARGV' bash -euo pipefail -c '
  scripts/lint.sh
  scripts/test.sh --swift-only
  scripts/check-cloudkit-schema.sh ${CI_BASE_REF:+"$CI_BASE_REF"}
  if [ -n "${GLANCE_CHECK_BASE:-}" ]; then
    scripts/check-lock-screen-glance.sh "$GLANCE_CHECK_BASE"
    scripts/lock-screen-glance-test.sh "$GLANCE_CHECK_BASE"
  fi
' >"$fast_log" 2>&1 &
fast=$!
xcode_pid=""
stop_children() {
  [ -n "$fast" ] && kill -TERM -- "-$fast" 2>/dev/null || true
  [ -n "$xcode_pid" ] && kill -TERM -- "-$xcode_pid" 2>/dev/null || true
}
trap 'stop_children; rm -f "$fast_log"' EXIT
trap 'stop_children; exit 130' INT
trap 'stop_children; exit 143' TERM HUP

xcode_status=0
/usr/bin/perl -e 'setpgrp(0, 0); exec @ARGV' scripts/test.sh --xcode-only ${test_args[@]+"${test_args[@]}"} &
xcode_pid=$!
wait "$xcode_pid" || xcode_status=$?
xcode_pid=""
fast_status=0
wait "$fast" || fast_status=$?
fast=""
echo "Fast checks (lint, SwiftPM tests, CloudKit schema):"
cat "$fast_log"
if ((fast_status || xcode_status)); then
  echo "scripts/ci.sh: fast checks exited $fast_status, Xcode build and BabylogAppTests exited $xcode_status" >&2
  exit 1
fi
if [ "${1:-}" = --nightly ]; then
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "- Configured Nightly E2E gate: **$gate**" >>"$GITHUB_STEP_SUMMARY"
    echo "- Archive jobs **$archive_jobs**" >>"$GITHUB_STEP_SUMMARY"
  fi
  export BABYLOG_NIGHTLY_ARCHIVE_JOBS="$archive_jobs"
  /usr/bin/perl -e 'setpgrp(0, 0); exec @ARGV' nice -n 10 scripts/testflight.sh --channel prod --archive-only &
  xcode_pid=$!
fi
scripts/e2e-test.sh "${e2e[@]}"
if [ -n "$xcode_pid" ]; then
  wait "$xcode_pid"
  xcode_pid=""
  git rev-parse HEAD >build/testflight/prod/verified-commit
fi
