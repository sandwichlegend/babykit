#!/usr/bin/env bash
# Registers a channel's App IDs and their capabilities through the App Store Connect API, and does nothing for the
# ones that already exist. Then lists the portal steps the API can't do. --channel dev (the default) sets up
# babylog Dev; --channel prod covers Prod; --channel r2 sets up Babylog R2, the install-link app. Identifiers come from
# the channel's xcconfig.
# --dry-run reads the current state and prints each create it would make, without making it.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

fail() { printf '\nbootstrap-dev-apple: %s\n' "$*" >&2; exit 1; }

dry_run=false
channel=dev
while (($#)); do
  case "$1" in
    --dry-run) dry_run=true; shift ;;
    --channel) channel="${2:-}"; shift 2 || fail "--channel needs prod, dev, or r2." ;;
    *) fail "Unknown argument $1. Usage: scripts/bootstrap-dev-apple.sh [--channel prod|dev|r2] [--dry-run]" ;;
  esac
done
case "$channel" in
  prod) xcconfig=App/Config/Channels/Prod.xcconfig ;;
  dev) xcconfig=App/Config/Channels/Dev.xcconfig ;;
  r2) xcconfig=App/Config/Channels/R2.xcconfig ;;
  *) fail "Unknown channel '$channel'. Use prod, dev, or r2." ;;
esac
setting() { awk -F' *= *' -v key="$1" '$1 == key { print $2 }' "$xcconfig"; }

app_id="$(setting BABYLOG_BUNDLE_ID)"
widgets_id="$app_id.widgets"
watch_id="$app_id.watchkitapp"
watch_widgets_id="$app_id.watchkitapp.widgets"
name="$(setting BABYLOG_DISPLAY_NAME)"
app_group="$(setting BABYLOG_APP_GROUP)"
container="$(setting BABYLOG_ICLOUD_CONTAINER)"
[[ -n "$app_id" && -n "$name" && -n "$app_group" && -n "$container" ]] || fail "$xcconfig is missing a BABYLOG_ identifier."

# Prints the response of a POST, or the request it would send under --dry-run.
create() {
  if $dry_run; then
    echo "  would POST $1 $(jq -c . <<<"$2")" >&2
  else
    scripts/asc.sh POST "$1" "$2"
  fi
}

# Prints the App ID's resource ID, registering it first when missing. Empty under --dry-run for a new one.
ensure_bundle_id() {
  local identifier="$1" name="$2" ref
  ref="$(scripts/asc.sh GET "/v1/bundleIds?filter[identifier]=$identifier&filter[platform]=IOS" |
    jq -r --arg id "$identifier" '.data[] | select(.attributes.identifier == $id) | .id')"
  if [[ -n "$ref" ]]; then
    echo "App ID $identifier exists ($ref)." >&2
  else
    echo "App ID $identifier is missing. Registering it as \"$name\"." >&2
    ref="$(create /v1/bundleIds "$(jq -n --arg id "$identifier" --arg name "$name" \
      '{data: {type: "bundleIds", attributes: {identifier: $id, name: $name, platform: "IOS"}}}')" | jq -r '.data.id // empty')"
    [[ -n "$ref" ]] || $dry_run || fail "Apple didn't register $identifier. The error is above."
  fi
  echo "$ref"
}

# Enables each capability the App ID lacks. ICLOUD gets the CloudKit setting, as on the Prod App ID.
ensure_capabilities() {
  local identifier="$1" ref="$2" have="" capability settings
  shift 2
  [[ -z "$ref" ]] || have="$(scripts/asc.sh GET "/v1/bundleIds/$ref/bundleIdCapabilities" | jq -r '.data[].attributes.capabilityType')"
  for capability in "$@"; do
    if grep -qx "$capability" <<<"$have"; then
      echo "  $identifier has $capability."
      continue
    fi
    echo "  $identifier needs $capability."
    settings='[]'
    [[ "$capability" != ICLOUD ]] || settings='[{"key": "ICLOUD_VERSION", "options": [{"key": "XCODE_6"}]}]'
    create /v1/bundleIdCapabilities "$(jq -n --arg type "$capability" --arg ref "${ref:-<new $identifier>}" --argjson settings "$settings" \
      '{data: {type: "bundleIdCapabilities", attributes: {capabilityType: $type, settings: $settings},
        relationships: {bundleId: {data: {type: "bundleIds", id: $ref}}}}}')" >/dev/null
  done
}

$dry_run && echo "Dry run: reading App Store Connect, creating nothing."
app_ref="$(ensure_bundle_id "$app_id" "$name")"
ensure_capabilities "$app_id" "$app_ref" ICLOUD PUSH_NOTIFICATIONS APP_GROUPS
widgets_ref="$(ensure_bundle_id "$widgets_id" "$name Widgets")"
ensure_capabilities "$widgets_id" "$widgets_ref" APP_GROUPS
watch_ref="$(ensure_bundle_id "$watch_id" "$name Watch")"
ensure_capabilities "$watch_id" "$watch_ref" APP_GROUPS
watch_widgets_ref="$(ensure_bundle_id "$watch_widgets_id" "$name Watch Widgets")"
ensure_capabilities "$watch_widgets_id" "$watch_widgets_ref" APP_GROUPS

if [[ "$channel" == prod ]]; then
  cat <<EOF

The App Store Connect API can't do the rest. In order:
1. developer.apple.com > Identifiers > App Groups: assign $app_group to $app_id, $widgets_id, $watch_id, and $watch_widgets_id.
2. scripts/signing.sh --channel prod, then scripts/testflight.sh --channel prod --dry-run.
EOF
  exit 0
fi

if [[ "$channel" == r2 ]]; then
  cat <<EOF

The App Store Connect API can't do the rest. In order:
1. developer.apple.com > Identifiers > App Groups: register $app_group, then assign it to $app_id, $widgets_id, $watch_id, and $watch_widgets_id.
2. developer.apple.com > Identifiers > $app_id > iCloud > Edit: assign $container, Dev's existing container.
3. scripts/install-link.sh. It makes the Ad Hoc profiles and prints the link.
EOF
  exit 0
fi

cat <<EOF

The App Store Connect API can't do the rest. In order:
1. developer.apple.com > Identifiers > App Groups: register $app_group, then assign it to $app_id, $widgets_id, $watch_id, and $watch_widgets_id.
2. developer.apple.com > Identifiers > iCloud Containers: register $container, then assign it to $app_id.
   Assigning either one invalidates the App IDs' profiles; the next scripts/signing.sh --channel dev replaces them.
3. appstoreconnect.apple.com > Apps > + > New App: iOS, name "$name", bundle ID $app_id, SKU babykit-dev.
4. Deploy the schema to $container Production: scripts/cloudkit-schema.sh --channel dev, then
   icloud.developer.apple.com > CloudKit Console > $container > Deploy Schema Changes > Deploy.
5. scripts/signing.sh --channel dev, then scripts/testflight.sh --channel dev --dry-run.
EOF
