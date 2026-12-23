#!/usr/bin/env bash
# Archives one channel's scheme, signs the app and its extensions for App Store Connect, and uploads the build
# to TestFlight. --channel dev (the default) uploads babylog Dev, internal-only. --channel prod uploads the
# Nightly build of babylog, which can go on to External TestFlight or App Store review without a rebuild.
# --adhoc exports an Ad Hoc .ipa to build/testflight/<channel>-adhoc/export instead of uploading. It installs only on
# devices registered to the team; scripts/install-link.sh hosts it. --channel r2 builds Babylog R2, babylog-dev with
# App/Config/Channels/R2.xcconfig's identifiers, and only goes out Ad Hoc.
# --dry-run prints what the channel resolves to and checks the build settings, then stops before signing.
# The build number is the UTC minute, then the second (or GITHUB_RUN_NUMBER), such as 202612051835.42, so
# each upload is higher than the last; BUILD_NUMBER overrides it. Stops with the step to take when something is missing.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

fail() { printf '\ntestflight: %s\n' "$*" >&2; exit 1; }

channel=dev
dry_run=false
adhoc=false
phase=both
while (($#)); do
  case "$1" in
    --channel) channel="${2:-}"; shift 2 || fail "--channel needs prod, dev, or r2." ;;
    --dry-run) dry_run=true; shift ;;
    --archive-only|--upload-archive)
      [[ "$phase" == both ]] || fail "Choose only one archive phase."
      phase=$1
      shift ;;
    --adhoc) adhoc=true; shift ;;
    *) fail "Unknown argument $1. Usage: scripts/testflight.sh [--channel prod|dev|r2] [--adhoc] [--dry-run]" ;;
  esac
done
#                 scheme       configuration  internal_only  sku
case "$channel" in
  prod) read -r scheme configuration internal_only sku <<<"babylog     Release        false          babykit" ;;
  dev)  read -r scheme configuration internal_only sku <<<"babylog-dev DevRelease     true           babykit-dev" ;;
  r2)   read -r scheme configuration internal_only sku <<<"babylog-dev DevRelease     true           -" ;;
  *) fail "Unknown channel '$channel'. Use prod, dev, or r2." ;;
esac

if [[ "$phase" != both ]]; then
  [[ "$channel" == prod && "$adhoc" == false && -n "${BUILD_NUMBER:-}" ]] ||
    fail "Nightly archive phases require --channel prod and BUILD_NUMBER."
fi

project=App/babylog.xcodeproj
signing=App/Config/Signing.xcconfig
if [[ "$channel" == r2 ]]; then
  $adhoc || fail "Babylog R2 has no App Store Connect app. Use --channel r2 --adhoc, or scripts/install-link.sh."
  signing=App/Config/Channels/R2.xcconfig
fi
out="$root/build/testflight/$channel"
if $adhoc; then out+=-adhoc; fi
stamp="$(date -u +%Y%m%d%H%M%S)"
build_number="${BUILD_NUMBER:-${stamp:0:12}.${GITHUB_RUN_NUMBER:-$((10#${stamp:12:2}))}}"

if [[ "$phase" == both ]]; then
  xcodegen generate --spec App/project.yml --quiet
fi

# No -sdk, so each target reads its settings for its own device platform: the iPhone app and widgets get the
# [sdk=iphoneos*] signing lines, the Watch app and its widgets the [sdk=watchos*] ones.
settings="$(xcodebuild DEVELOPMENT_TEAM="${BABYKIT_TEAM_ID:-}" -project "$project" -alltargets -configuration "$configuration" -xcconfig "$signing" \
  -showBuildSettings -json 2>/dev/null)" || fail "xcodebuild couldn't read the target settings in $project."
# One "bundle ID<TAB>profile<TAB>app or appex<TAB>platform" line per signed target. A missing profile reads "-",
# since read collapses an empty field between tabs and would shift the rest.
signed="$(jq -r '[.[].buildSettings | select(.WRAPPER_EXTENSION == "app" or .WRAPPER_EXTENSION == "appex")
  | [.PRODUCT_BUNDLE_IDENTIFIER, (.PROVISIONING_PROFILE_SPECIFIER // "" | if . == "" then "-" else . end), .WRAPPER_EXTENSION, .PLATFORM_NAME]] | unique[] | @tsv' <<<"$settings")"
# App Store Connect knows the iPhone app. The Watch app is an .app too, so pick by platform, not by order.
team="$(jq -r 'first(.[].buildSettings | select(.WRAPPER_EXTENSION == "app" and .PLATFORM_NAME == "iphoneos") | .DEVELOPMENT_TEAM) // ""' <<<"$settings")"
bundle_id="$(awk -F'\t' '$3 == "app" && $4 == "iphoneos" { print $1 }' <<<"$signed")"
[[ -n "$bundle_id" && "$bundle_id" != *$'\n'* ]] || fail "Expected one iPhone app target in $project, found: ${bundle_id:-none}."
[[ -n "$team" ]] || fail "The app target has no DEVELOPMENT_TEAM. Set BABYKIT_TEAM_ID before running this script."
while IFS=$'\t' read -r id profile _; do
  [[ "$profile" != - ]] ||
    fail "No profile for $id. Add 'BABYLOG_PROFILE_${id//./_} = <name>' to $signing, register the App ID, and run this again."
done <<<"$signed"

# The export signs each target with this profile. The archive keeps the App Store profiles from $signing.
export_profile() { if $adhoc; then echo "${1% App Store} Ad Hoc"; else echo "$1"; fi; }

if $dry_run; then
  echo "Channel:        $channel"
  echo "Export:         $($adhoc && echo "Ad Hoc .ipa" || echo "App Store Connect upload")"
  echo "Scheme:         $scheme"
  echo "Configuration:  $configuration"
  echo "Build number:   $build_number"
  echo "Team:           $team"
  echo "App:            $bundle_id"
  echo "Profiles:"
  while IFS=$'\t' read -r id profile _ platform; do echo "  $id ($platform) -> $(export_profile "$profile")"; done <<<"$signed"
  $adhoc || echo "testFlightInternalTestingOnly = $internal_only"
  echo "Dry run: no signing, archive, or upload."
  exit 0
fi

explain() {
  grep -E 'error:' "$1" | sort -u | tail -n 8 >&2
  if grep -qE "doesn't (include|support) the .* (entitlement|capability)" "$1"; then
    fail "A target asks for an entitlement its App ID lacks. Enable that capability on the App ID at developer.apple.com > Identifiers, then run this again; scripts/signing.sh replaces the invalidated profile."
  fi
  fail "xcodebuild failed. The full log is $1."
}

if [[ "$phase" == --upload-archive ]]; then
  head="$(git rev-parse HEAD)"
  [[ "$(cat "$out/verified-commit")" == "$head" ]] || fail "Archive commit does not match HEAD."
else
  archive_args=()
  if [[ "$phase" == --archive-only ]]; then
    source scripts/ci-paths.sh
    archive_args=(-derivedDataPath "$BABYLOG_RESOLVED_DERIVED_DATA-Archive")
    jobs="${BABYLOG_NIGHTLY_ARCHIVE_JOBS:-2}"
    case "$jobs" in
      default) ;;
      2|4|6) archive_args+=(-jobs "$jobs") ;;
      *) fail "Invalid archive job limit. Use 2, 4, 6 or default." ;;
    esac
  fi
  rm -rf "$out"
  mkdir -p "$out"
  scripts/signing.sh --channel "$channel"
  if $adhoc; then scripts/signing.sh --channel "$channel" --adhoc; fi
  echo "Archiving $bundle_id ($channel) build $build_number for team $team"
  archive_start=$SECONDS
  xcodebuild DEVELOPMENT_TEAM="$team" ${archive_args[@]+"${archive_args[@]}"} -project "$project" -scheme "$scheme" -configuration "$configuration" -destination 'generic/platform=iOS' \
    -xcconfig "$signing" -archivePath "$out/babylog.xcarchive" CURRENT_PROJECT_VERSION="$build_number" archive >"$out/archive.log" 2>&1 || explain "$out/archive.log"
fi

app=""
for candidate in "$out/babylog.xcarchive/Products/Applications"/*.app; do
  [[ "$(plutil -extract CFBundleIdentifier raw -o - "$candidate/Info.plist" 2>/dev/null)" == "$bundle_id" ]] && app="$candidate"
done
[[ -n "$app" ]] || fail "The archive has no $bundle_id app. The log is $out/archive.log."
[[ "$(plutil -extract ITSAppUsesNonExemptEncryption raw -o - "$app/Info.plist" 2>/dev/null)" == false ]] ||
  fail "The app's Info.plist needs ITSAppUsesNonExemptEncryption = NO, or every build waits on the export compliance question in App Store Connect."
archived=""
for bundle in "$app" "$app"/PlugIns/*.appex "$app"/Watch/*.app "$app"/Watch/*.app/PlugIns/*.appex; do
  [[ -d "$bundle" ]] || continue
  archived+="$(plutil -extract CFBundleIdentifier raw -o - "$bundle/Info.plist")"$'\n'
  [[ "$(plutil -extract CFBundleVersion raw -o - "$bundle/Info.plist")" == "$build_number" ]] ||
    fail "$(basename "$bundle") isn't build $build_number. Set its CFBundleVersion to \$(CURRENT_PROJECT_VERSION)."
  grep -q "^Authority=Apple Distribution: " <<<"$(codesign -dvv "$bundle" 2>&1)" ||
    fail "$(basename "$bundle") isn't signed with Apple Distribution. Check the signing lines in $out/archive.log."
done
while IFS=$'\t' read -r id _; do
  grep -qxF "$id" <<<"$archived" ||
    fail "$id isn't in $(basename "$app"). Check that App/project.yml embeds its target, and the log $out/archive.log."
done <<<"$signed"
if [[ "$phase" != --upload-archive ]]; then
  echo "Archived $out/babylog.xcarchive"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "- Archive took $((SECONDS - archive_start))s" >>"$GITHUB_STEP_SUMMARY" || true
  fi
fi
if [[ "$phase" == --archive-only ]]; then
  exit 0
fi

env_file="${ASC_ENV:-$HOME/.appstoreconnect/babykit.env}"
[[ -r "$env_file" ]] || fail "Set ASC_ENV to the private App Store Connect environment file before uploading."
set -a; . "$env_file"; set +a

$adhoc || app_id="$(scripts/asc.sh GET "/v1/apps?filter[bundleId]=$bundle_id" |
  jq -r --arg id "$bundle_id" '.data[] | select(.attributes.bundleId == $id) | .id')"
$adhoc || [[ -n "$app_id" ]] ||
  fail "App Store Connect has no app for $bundle_id. Create it at appstoreconnect.apple.com > Apps > + > New App (iOS, bundle ID $bundle_id, SKU $sku); the API can't create apps."

{
  cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>$($adhoc && echo release-testing || echo app-store-connect)</string>
  <key>destination</key><string>$($adhoc && echo export || echo upload)</string>
  <key>teamID</key><string>$team</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>provisioningProfiles</key>
  <dict>
EOF
  while IFS=$'\t' read -r id profile _; do
    printf '    <key>%s</key><string>%s</string>\n' "$id" "$(export_profile "$profile")"
  done <<<"$signed"
  cat <<EOF
  </dict>
  <key>manageAppVersionAndBuildNumber</key><false/>
EOF
  $adhoc || cat <<EOF
  <key>testFlightInternalTestingOnly</key><$internal_only/>
  <key>uploadSymbols</key><true/>
EOF
  cat <<EOF
</dict>
</plist>
EOF
} >"$out/ExportOptions.plist"

if $adhoc; then
  xcodebuild -exportArchive -archivePath "$out/babylog.xcarchive" -exportPath "$out/export" \
    -exportOptionsPlist "$out/ExportOptions.plist" >"$out/export.log" 2>&1 || explain "$out/export.log"
  ipa="$(find "$out/export" -maxdepth 1 -name '*.ipa' | head -n 1)"
  [[ -n "$ipa" ]] || fail "The export made no .ipa. The log is $out/export.log."
  echo "Exported $bundle_id build $build_number to $ipa"
  exit 0
fi

upload_start=$SECONDS
xcodebuild -exportArchive -archivePath "$out/babylog.xcarchive" -exportPath "$out/export" \
  -exportOptionsPlist "$out/ExportOptions.plist" \
  -authenticationKeyPath "${ASC_KEY_PATH/#\~/$HOME}" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
  >"$out/upload.log" 2>&1 || explain "$out/upload.log"
wait_start=$SECONDS
echo "Uploaded $bundle_id build $build_number. Waiting for App Store Connect to list it."

builds="/v1/builds?filter[app]=$app_id&filter[version]=$build_number&fields[builds]=version,processingState,uploadedDate"
wait_minutes="${TESTFLIGHT_WAIT_MINUTES:-20}"
[[ $wait_minutes =~ ^[0-9]+$ ]] || fail "TESTFLIGHT_WAIT_MINUTES must be a non-negative integer: $wait_minutes"
wait_polls=$((wait_minutes * 4))
build=""
for ((poll = 0; poll < wait_polls; poll++)); do
  build="$(scripts/asc.sh GET "$builds" | jq -c '.data[0] // empty')"
  [[ -z "$build" ]] || break
  sleep 15
done
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  echo "- Export and upload took $((wait_start - upload_start))s. App Store Connect wait took $((SECONDS - wait_start))s." >>"$GITHUB_STEP_SUMMARY" || true
fi
# The upload already succeeded, so a slow App Store Connect listing is a warning, not a failed build.
if [[ -z "$build" ]]; then
  echo "::warning::Build $build_number uploaded, but App Store Connect hasn't listed it after ${wait_minutes} minutes. Check later with: scripts/asc.sh GET '$builds'" >&2
  echo "App Store Connect build pending: version $build_number (check later with scripts/asc.sh GET '$builds')"
  exit 0
fi
echo "App Store Connect build $(jq -r .id <<<"$build"): version $build_number, $(jq -r .attributes.processingState <<<"$build")."
if $internal_only; then
  echo "Internal testers get it in TestFlight once processing reaches VALID."
else
  echo "Internal testers get it in TestFlight once processing reaches VALID. The same build can go to External TestFlight or App Store review."
fi
