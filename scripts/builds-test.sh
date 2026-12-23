#!/usr/bin/env bash
# Mocked tests for scripts/builds.sh with local Nightly history and no nightly.yml workflow.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/repo/scripts" "$tmp/repo/App/Config/Channels" "$tmp/bin" "$tmp/state"
cp "$root/scripts/builds.sh" "$tmp/repo/scripts/builds.sh"
cp "$root/App/Config/Channels/Prod.xcconfig" "$tmp/repo/App/Config/Channels/Prod.xcconfig"
cp "$root/App/Config/Channels/Dev.xcconfig" "$tmp/repo/App/Config/Channels/Dev.xcconfig"

git -C "$tmp/repo" init --quiet --initial-branch=main
git -C "$tmp/repo" config user.email "test@example.com"
git -C "$tmp/repo" config user.name "Test"
git -C "$tmp/repo" commit --quiet --allow-empty -m "feat: first"
sha1=$(git -C "$tmp/repo" rev-parse HEAD)
git -C "$tmp/repo" commit --quiet --allow-empty -m "feat: second"
sha2=$(git -C "$tmp/repo" rev-parse HEAD)
git -C "$tmp/repo" commit --quiet --allow-empty -m "feat: third"
sha3=$(git -C "$tmp/repo" rev-parse HEAD)

cat >"$tmp/repo/scripts/asc.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$2" in
  "/v1/apps?filter[bundleId]=com.sandwichlegend.babykit&"*)
    echo '{"data":[{"id":"app-prod","attributes":{"bundleId":"com.sandwichlegend.babykit"}}]}'
    ;;
  "/v1/apps?filter[bundleId]=com.sandwichlegend.babykit.dev&"*)
    echo '{"data":[{"id":"app-dev","attributes":{"bundleId":"com.sandwichlegend.babykit.dev"}}]}'
    ;;
  "/v1/builds?filter[app]=app-prod&"*)
    cat <<'JSON'
{"data":[
  {"attributes":{"version":"202612222130.2","processingState":"VALID","uploadedDate":"2026-12-22T21:31:00Z"}},
  {"attributes":{"version":"202612221530.1","processingState":"VALID","uploadedDate":"2026-12-22T15:31:00Z"}}
]}
JSON
    ;;
  "/v1/builds?filter[app]=app-dev&"*)
    cat <<'JSON'
{"data":[
  {"attributes":{"version":"202612222100.7","processingState":"VALID","uploadedDate":"2026-12-22T21:01:00Z"}}
]}
JSON
    ;;
  *)
    echo "fake asc: unexpected $*" >&2
    exit 2
    ;;
esac
EOF

chmod +x "$tmp/repo/scripts/asc.sh"

cat >"$tmp/state/history.jsonl" <<EOF
{"event":"shipped","repo":"sandwichlegend/BabyKit","sha":"$sha1","build_number":"202612221530.1","seq":1}
{"event":"shipped","repo":"sandwichlegend/BabyKit","sha":"$sha2","build_number":"202612222130.2","seq":2}
EOF

export PATH="$tmp/bin:$PATH"
export BABYLOG_NIGHTLY_REPO="sandwichlegend/BabyKit"
export BABYLOG_NIGHTLY_STATE_DIR="$tmp/state"

out="$tmp/out"
"$tmp/repo/scripts/builds.sh" --contains "$sha1" >"$out"

check() {
  local desc=$1
  shift
  if "$@"; then
    echo "ok    $desc"
  else
    echo "FAIL  $desc"
    cat "$out"
    exit 1
  fi
}

check "maps Nightly build .2 to sha2 from local history" grep -qF "202612222130.2" "$out"
check "displays sha2 short hash for Nightly build .2" grep -qF "${sha2:0:9}" "$out"
check "reports YES for ancestor sha1" grep -qF "YES: build 202612222130.2 ($sha2) includes ${sha1:0:9}." "$out"
check "shows Dev builds" grep -qF "== Dev (com.sandwichlegend.babykit.dev)" "$out"

"$tmp/repo/scripts/builds.sh" --contains "$sha3" >"$out"
check "reports NO for unshipped sha3" grep -qF "NO: build 202612222130.2 ($sha2) does not include ${sha3:0:9}." "$out"

(
  exec 9>>"$tmp/state/run.lock"
  /usr/bin/perl -MFcntl=:flock -e 'open(my $f, ">&=", 9) or die; flock($f, LOCK_EX) or die'
  printf '4242|2026-12-22T22:00:00Z\n' >"$tmp/state/run.lock"
  sleep 2
) &
holder=$!
sleep 0.3
"$tmp/repo/scripts/builds.sh" >"$out"
wait "$holder"
check "shows active local nightly when run.lock is held" grep -qF "local nightly running (4242|2026-12-22T22:00:00Z)" "$out"

echo "All builds checks passed."
