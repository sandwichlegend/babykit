#!/usr/bin/env bash
# Imports App/CloudKit/schema.ckdb into one channel's iCloud container's Development environment, then says
# whether Production still differs. TestFlight builds use Production, and cktool can't write it, so that deploy
# happens in CloudKit Console. Needs a CloudKit management token: either CLOUDKIT_MANAGEMENT_TOKEN in the
# environment or in CKTOOL_ENV (default ~/.appstoreconnect/cloudkit.env, mode 600, used by the headless CI runner),
# or saved in the login keychain with `xcrun cktool save-token --type management`.
# --channel prod|dev (default prod) picks the container.
# --check-only skips the import and only compares Development vs Production.
# --require-prod exports Production and fails if any record type or field in App/CloudKit/schema.ckdb is missing or mismatched.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

fail() { printf '\ncloudkit-schema: %s\n' "$*" >&2; exit 1; }

channel=prod
check_only=false
require_prod=false
while (($#)); do
  case "$1" in
    --channel) channel="${2:-}"; shift 2 || fail "--channel needs prod or dev." ;;
    --check-only) check_only=true; shift ;;
    --require-prod) require_prod=true; shift ;;
    *) fail "Unknown argument $1. Usage: scripts/cloudkit-schema.sh [--channel prod|dev] [--check-only | --require-prod]" ;;
  esac
done
case "$channel" in
  prod) xcconfig=App/Config/Channels/Prod.xcconfig ;;
  dev) xcconfig=App/Config/Channels/Dev.xcconfig ;;
  *) fail "Unknown channel '$channel'. Use prod or dev." ;;
esac
container="$(awk -F' *= *' '$1 == "BABYLOG_ICLOUD_CONTAINER" { print $2 }' "$xcconfig")"
[[ -n "$container" ]] || fail "$xcconfig is missing BABYLOG_ICLOUD_CONTAINER."

team="${BABYKIT_TEAM_ID:?Set BABYKIT_TEAM_ID to the Apple Developer team ID}"
schema=App/CloudKit/schema.ckdb
out="$root/build/cloudkit/$channel"

[[ -f "$schema" ]] || fail "No $schema. Commit the schema the sync engine saves, then run this again."

env_file="${CKTOOL_ENV:-$HOME/.appstoreconnect/cloudkit.env}"
if [[ -z "${CLOUDKIT_MANAGEMENT_TOKEN:-}" && -f "$env_file" ]]; then
  set -a; . "$env_file"; set +a
fi
cktool() {
  local sub="$1"; shift
  if [[ -n "${CLOUDKIT_MANAGEMENT_TOKEN:-}" ]]; then
    xcrun cktool "$sub" --token "$CLOUDKIT_MANAGEMENT_TOKEN" "$@"
  else
    xcrun cktool "$sub" "$@"
  fi
}

cktool get-teams >/dev/null 2>&1 ||
  fail "No CloudKit management token. Make one at icloud.developer.apple.com > CloudKit Console > Settings > Tokens & Keys > New Management Token, then save CLOUDKIT_MANAGEMENT_TOKEN=... in $env_file (mode 600) or run 'xcrun cktool save-token --type management'."

if $require_prod; then
  mkdir -p "$out"
  cktool export-schema --team-id "$team" --container-id "$container" --environment production \
    --output-file "$out/production.ckdb" >/dev/null ||
    fail "Couldn't read the production schema of $container."
  if scripts/check-cloudkit-schema.sh --covered-by "$schema" "$out/production.ckdb"; then
    echo "CloudKit Production schema for $container covers $schema."
    exit 0
  else
    fail "CloudKit Production schema for $container does not cover $schema (missing/mismatched items above). Deploy Development to Production in CloudKit Console: icloud.developer.apple.com > CloudKit Console > $container > Deploy Schema Changes > Deploy."
  fi
fi

if ! $check_only; then
  cktool import-schema --team-id "$team" --container-id "$container" --environment development \
    --validate --file "$schema" || fail "CloudKit rejected $schema for $container (Development)."
  echo "Imported $schema into $container (Development)."
fi

mkdir -p "$out"
for environment in development production; do
  cktool export-schema --team-id "$team" --container-id "$container" --environment "$environment" \
    --output-file "$out/$environment.ckdb" >/dev/null ||
    fail "Couldn't read the $environment schema of $container. If the container is new, scripts/bootstrap-dev-apple.sh lists the steps that create it."
done
if cmp -s "$out/development.ckdb" "$out/production.ckdb"; then
  echo "Production already matches Development. Nothing to deploy."
else
  diff -u "$out/production.ckdb" "$out/development.ckdb" || true
  echo "Production differs from Development (diff above, production first). TestFlight builds use Production, so deploy it:"
  echo "icloud.developer.apple.com > CloudKit Console > $container > Deploy Schema Changes > Deploy. Then run this again to confirm."
fi
