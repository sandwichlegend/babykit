#!/usr/bin/env bash
# Makes Release signing ready on this Mac, and does nothing when it already is:
#   1. a babylog-signing keychain, whose password lives in ~/.appstoreconnect/babylog-signing.env,
#   2. an Apple Distribution identity in it, created through the App Store Connect API when missing or expired,
#   3. an active App Store profile per target in App/Config/Signing.xcconfig, created when missing, invalid,
#      or near expiry, and installed for Xcode.
# --channel prod|dev|r2|all (default all) limits step 3 to the Prod bundle IDs, the .dev ones, the .r2 ones, or all.
# --adhoc makes step 3 use Ad Hoc profiles instead, named like the App Store ones with "Ad Hoc" in place of
# "App Store". They hold every enabled iPhone, iPad, and Apple Watch registered to the team, and are remade when one is
# added. The Watch app and its widgets share one device list with the iPhone app, since one install carries all four.
# --dry-run prints the profiles the channel selects and stops before touching the keychain or Apple.
# The keychain is ours, not the login keychain, because codesign can only use a key without a prompt once
# the key's partition list is set, and that needs the keychain's password.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

fail() { printf '\nsigning: %s\n' "$*" >&2; exit 1; }
asc() { scripts/asc.sh "$@"; }

channel=all
dry_run=false
profile_type=IOS_APP_STORE
while (($#)); do
  case "$1" in
    --channel) channel="${2:-}"; shift 2 || fail "--channel needs prod, dev, r2, or all." ;;
    --dry-run) dry_run=true; shift ;;
    --adhoc) profile_type=IOS_APP_ADHOC; shift ;;
    *) fail "Unknown argument $1. Usage: scripts/signing.sh [--channel prod|dev|r2|all] [--adhoc] [--dry-run]" ;;
  esac
done
case "$channel" in
  prod) select_bundle() { ! [[ "$1" =~ \.(dev|r2)(\.|$) ]]; } ;;
  dev) select_bundle() { [[ "$1" =~ \.dev(\.|$) ]]; } ;;
  r2) select_bundle() { [[ "$1" =~ \.r2(\.|$) ]]; } ;;
  all) select_bundle() { true; } ;;
  *) fail "Unknown channel '$channel'. Use prod, dev, r2, or all." ;;
esac

# One "bundle ID<TAB>profile name" line per signed target the channel covers.
targets="$(sed -nE 's/^BABYLOG_PROFILE_([A-Za-z0-9_]+)[[:space:]]*=[[:space:]]*(.*[^[:space:]])[[:space:]]*$/\1\t\2/p' App/Config/Signing.xcconfig |
  while IFS=$'\t' read -r key name; do
    bundle_id="${key//_/.}"
    [[ "$profile_type" == IOS_APP_STORE ]] || name="${name% App Store} Ad Hoc"
    if select_bundle "$bundle_id"; then printf '%s\t%s\n' "$bundle_id" "$name"; fi
  done)"
[[ -n "$targets" ]] || fail "App/Config/Signing.xcconfig has no BABYLOG_PROFILE_ line for channel $channel."
if $dry_run; then
  echo "Channel $channel would check these $profile_type profiles:"
  while IFS=$'\t' read -r bundle_id name; do echo "  $bundle_id -> $name"; done <<<"$targets"
  exit 0
fi

kc="$HOME/Library/Keychains/babylog-signing.keychain-db"
pw_file="$HOME/.appstoreconnect/babylog-signing.env"
profile_dir="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
renew_days=30

if [[ ! -f "$kc" ]]; then
  mkdir -p "$(dirname "$pw_file")"
  (umask 077; printf 'BABYLOG_KEYCHAIN_PASSWORD=%s\n' "$(openssl rand -hex 24)" >"$pw_file")
  . "$pw_file"
  security create-keychain -p "$BABYLOG_KEYCHAIN_PASSWORD" "$kc"
  echo "Created $kc"
fi
[[ -f "$pw_file" ]] ||
  fail "$kc exists but $pw_file, which holds its password, is missing. Delete the keychain (security delete-keychain $kc) and run this again to start over with a new certificate."
. "$pw_file"
security unlock-keychain -p "$BABYLOG_KEYCHAIN_PASSWORD" "$kc" ||
  fail "$pw_file doesn't unlock $kc. Delete the keychain (security delete-keychain $kc) and run this again."
security set-keychain-settings -lut 21600 "$kc"
searched="$(security list-keychains -d user | tr -d '"' | xargs)"
grep -qF "$kc" <<<"$searched" || security list-keychains -d user -s $searched "$kc"

usable_identity() {
  local known sha1 id
  known="$(asc GET '/v1/certificates?filter[certificateType]=DISTRIBUTION&limit=200' |
    jq -r '.data[] | [.id, .attributes.certificateContent] | @tsv' |
    while IFS=$'\t' read -r id content; do
      echo "$(base64 -d <<<"$content" | shasum -a 1 | cut -d' ' -f1 | tr a-f A-F) $id"
    done)"
  for sha1 in $(security find-identity -v -p codesigning "$kc" | sed -nE 's/^ *[0-9]+\) ([0-9A-F]{40}) "Apple Distribution: .*/\1/p'); do
    id="$(awk -v sha1="$sha1" '$1 == sha1 { print $2 }' <<<"$known")"
    if [[ -n "$id" ]]; then echo "$sha1 $id"; return; fi
  done
}

create_identity() {
  local body
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  openssl genrsa -out "$tmp/key.pem" 2048 2>/dev/null
  openssl req -new -key "$tmp/key.pem" -out "$tmp/csr.pem" -subj "/CN=babylog Apple Distribution/C=US"
  body="$(jq -n --arg csr "$(sed '/-----/d' "$tmp/csr.pem" | tr -d '\n')" \
    '{data: {type: "certificates", attributes: {certificateType: "DISTRIBUTION", csrContent: $csr}}}')"
  asc POST /v1/certificates "$body" >"$tmp/cert.json" 2>"$tmp/error" || {
    cat "$tmp/cert.json" "$tmp/error" >&2
    fail "Apple refused a new Apple Distribution certificate. If the team is at its limit, the account holder chooses one to revoke at developer.apple.com > Certificates, then runs this again."
  }
  jq -r .data.attributes.certificateContent "$tmp/cert.json" | base64 -d >"$tmp/cert.cer"
  security import "$tmp/key.pem" -k "$kc" -t priv -f openssl -T /usr/bin/codesign -T /usr/bin/security >/dev/null
  security import "$tmp/cert.cer" -k "$kc" >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$BABYLOG_KEYCHAIN_PASSWORD" "$kc" >/dev/null
  echo "Created Apple Distribution certificate $(jq -r .data.id "$tmp/cert.json"), expiring $(jq -r .data.attributes.expirationDate "$tmp/cert.json")"
}

identity="$(usable_identity)"
if [[ -z "$identity" ]]; then
  create_identity
  identity="$(usable_identity)"
  [[ -n "$identity" ]] ||
    fail "The new certificate isn't a valid identity in $kc. Check that Apple's WWDR G3 intermediate certificate is in the System keychain."
fi
read -r sha1 cert_id <<<"$identity"
echo "Signing identity $sha1 (certificate $cert_id) in $kc"

install_profile() {
  local name="$1" content="$2" uuid file
  mkdir -p "$profile_dir"
  file="$(mktemp)"
  base64 -d <<<"$content" >"$file"
  uuid="$(security cms -D -i "$file" | plutil -extract UUID raw -o - -)"
  for old in "$profile_dir"/*.mobileprovision; do
    [[ -f "$old" && "$(security cms -D -i "$old" 2>/dev/null | plutil -extract Name raw -o - - 2>/dev/null)" == "$name" ]] && rm -f "$old"
  done
  mv "$file" "$profile_dir/$uuid.mobileprovision"
  echo "$uuid"
}

# Ad Hoc profiles must list every device that installs the build. App Store profiles list none.
devices='[]'
if [[ "$profile_type" == IOS_APP_ADHOC ]]; then
  devices="$(asc GET '/v1/devices?filter[status]=ENABLED&filter[platform]=IOS&limit=200' |
    jq -c '[.data[] | select(.attributes.deviceClass | IN("IPHONE", "IPAD", "APPLE_WATCH")) | .id] | sort')"
  [[ "$devices" != '[]' ]] ||
    fail "No iPhone, iPad, or Apple Watch is registered to the team. Add one at developer.apple.com > Devices, then run this again."
fi

while IFS=$'\t' read -r bundle_id name; do
  bundle_ref="$(asc GET "/v1/bundleIds?filter[identifier]=$bundle_id&filter[platform]=IOS" |
    jq -r --arg id "$bundle_id" '.data[] | select(.attributes.identifier == $id) | .id')"
  [[ -n "$bundle_ref" ]] ||
    fail "No App ID $bundle_id. Register it at developer.apple.com > Identifiers, with the capabilities in docs/testflight.md."

  profiles="$(asc GET "/v1/profiles?filter[name]=$name&filter[profileType]=$profile_type&include=certificates,devices&limit=50")"
  usable="$(jq -r --arg cert "$cert_id" --argjson until "$(($(date +%s) + renew_days * 86400))" --argjson devices "$devices" '
    .data[] | select(.attributes.profileState == "ACTIVE")
      | select((.attributes.expirationDate[0:19] + "Z" | fromdateiso8601) > $until)
      | select([.relationships.certificates.data[].id] | index($cert))
      | select(([.relationships.devices.data[]?.id] | sort) == $devices)
      | .id' <<<"$profiles" | head -n 1)"
  if [[ -z "$usable" ]]; then
    for stale in $(jq -r '.data[].id' <<<"$profiles"); do
      asc DELETE "/v1/profiles/$stale" >/dev/null
      echo "Deleted stale profile $stale ($name)"
    done
    body="$(jq -n --arg name "$name" --arg type "$profile_type" --arg bundle "$bundle_ref" --arg cert "$cert_id" \
      --argjson devices "$devices" '{data: {type: "profiles",
      attributes: {name: $name, profileType: $type},
      relationships: ({bundleId: {data: {type: "bundleIds", id: $bundle}}, certificates: {data: [{type: "certificates", id: $cert}]}}
        + if $devices == [] then {} else {devices: {data: [$devices[] | {type: "devices", id: .}]}} end)}}')"
    profiles="$(asc POST /v1/profiles "$body" | jq '{data: [.data]}')"
    usable="$(jq -r '.data[0].id' <<<"$profiles")"
    echo "Created profile $usable ($name)"
  fi
  content="$(jq -r --arg id "$usable" '.data[] | select(.id == $id) | .attributes.profileContent' <<<"$profiles")"
  echo "Profile \"$name\" for $bundle_id installed as $(install_profile "$name" "$content")"
done <<<"$targets"
