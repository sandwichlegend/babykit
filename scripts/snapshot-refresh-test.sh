#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/scripts" "$tmp/App" "$tmp/bin"
cp scripts/snapshot-test.sh "$tmp/scripts"
cd "$tmp"
export PATH="$tmp/bin:$PATH"
unset BABYLOG_SNAPSHOT_WORKERS
touch scripts/ios-runtime.sh
cat >scripts/ci-paths.sh <<'EOF'
BABYLOG_RESOLVED_DERIVED_DATA=derived
babylog_prepare_dev_cache() { :; }
babylog_test_simulator() { echo fixture; }
babylog_slim_simulator() { :; }
EOF
cat >scripts/sim.sh <<'EOF'
#!/bin/bash
[[ "$1" == with-e2e-slot ]] || exit 0
shift 5
exec "$@"
EOF
cat >bin/xcodegen <<'EOF'
#!/bin/bash
exit 0
EOF
cat >bin/xcodebuild <<'EOF'
#!/bin/bash
echo "$1 $TEST_RUNNER_SNAPSHOT_TESTING_RECORD" >>calls
if [[ "$1" == test ]]; then exit "$FIRST"; else exit "$SECOND"; fi
EOF
cat >bin/xcrun <<'EOF'
#!/bin/bash
if [[ "$4" == summary ]]; then
  echo "{\"result\":\"Passed\",\"passedTests\":$TOTAL,\"totalTestCount\":$TOTAL}"
else
  cat tests.json
fi
EOF
chmod +x bin/* scripts/sim.sh

check() {
  local code=0
  : >calls
  scripts/snapshot-test.sh --refresh >log 2>&1 || code=$?
  if [[ "$code" != "$2" || "$(cat calls)" != "$3" ]]; then
    echo "FAIL $1 (exit $code)"
    cat calls log
    exit 1
  fi
  echo "ok $1"
}

first="test failed"
both="$first
test-without-building never"
export FIRST=0 SECOND=0 TOTAL=2
check "Clean baselines need one pass" 0 "$first"
FIRST=65
check "Missing results stop the refresh" 65 "$first"
cat >tests.json <<'EOF'
{"testNodes":[
  {"nodeType":"Test Case","result":"Passed"},
  {"nodeType":"Test Case","result":"Failed","children":[
    {"nodeType":"Failure Message","name":"failed - Snapshot \"light-default\" does not match reference. A new snapshot was automatically recorded.\n"},
    {"nodeType":"Failure Message","name":"failed - No reference was found on disk. Automatically recorded snapshot: …"}
  ]}
]}
EOF
check "Changed and missing images need one full verification" 0 "$both"
TOTAL=1 check "Incomplete verification fails" 1 "$both"
SECOND=65 check "Failed verification stops publication" 65 "$both"
jq '.testNodes[1].children += [{"nodeType":"Failure Message","name":"Timed out"}]' tests.json >mixed
mv mixed tests.json
check "Mixed timeout and image changes stop the refresh" 65 "$first"
FIRST=70 check "Simulator errors stop the refresh" 70 "$first"
