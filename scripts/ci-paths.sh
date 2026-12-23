# Shared DerivedData, SwiftPM cache, and test simulator naming for CI and local scripts.
# Source after `source scripts/ios-runtime.sh`.

if [ "${GITHUB_ACTIONS:-}" = true ]; then
  _ci_runner="${RUNNER_NAME:-ci}"
  _ci_cache_root="${BABYLOG_CI_CACHE_DIR:-$HOME/Library/Caches/babylog-ci}/${_ci_runner}"
  BABYLOG_RESOLVED_DERIVED_DATA="${BABYLOG_DERIVED_DATA:-$_ci_cache_root/DerivedData}"
  BABYLOG_RESOLVED_SPM_CACHE="${BABYLOG_SPM_CACHE:-$_ci_cache_root/spm}"
else
  BABYLOG_RESOLVED_DERIVED_DATA="${BABYLOG_DERIVED_DATA:-build/DerivedData}"
  BABYLOG_RESOLVED_SPM_CACHE="${BABYLOG_SPM_CACHE:-}"
fi

babylog_prepare_dev_cache() {
  local derived="${BABYLOG_RESOLVED_DERIVED_DATA%/}" current="" previous="" mixed=""
  local stamp="$derived/Build/.babylog-core-tree"
  local watch="$derived/Build/Products/DevDebug-watchsimulator"
  # Older standalone Watch builds left an arm64 module that shadows the embedded app framework.
  if [[ -d "$watch/BabylogCore.swiftmodule" && -d "$watch/PackageFrameworks/BabylogCore.framework" ]]; then
    rm -rf "$watch/BabylogCore.swiftmodule"
    mixed=1
  fi
  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    current=$(git rev-parse --verify HEAD:Sources/BabylogCore)
    if [[ -f "$stamp" ]]; then previous=$(<"$stamp"); fi
  fi
  # A runner switching PRs can link Entry.o against callers compiled for a different initializer.
  if [[ -n "$mixed" || "$current" != "$previous" ]]; then
    rm -rf "$derived"/Build/Intermediates.noindex/babylog.build/{Debug,DevDebug}-{iphone,watch}simulator/BabylogCore-t.build \
      "$derived-Watch/Build/Intermediates.noindex/babylog.build/DevDebug-watchsimulator/BabylogCore-t.build"
    if [[ -n "$current" ]]; then
      mkdir -p "$derived/Build"
      printf '%s\n' "$current" >"$stamp"
    fi
  fi
}

# Resolves or creates an available simulator on `$runtime` for a test role (`e2e`, `e2e-ipad`, `snapshots`).
# In CI's primary slot it reuses `babylog-<role>-BabyLog`; otherwise it uses a slot-scoped simulator so worktrees never leak devices.
babylog_test_simulator() {
  local role=$1 family=$2 pinned_type="${3:-}" device_type="${3:-}" name udid runtime_id
  if [ "${GITHUB_ACTIONS:-}" = true ] && [ "${BABYLOG_SLOT_ID:-${BABYLOG_E2E_SLOTS:-2}}" = "${BABYLOG_E2E_SLOTS:-2}" ]; then
    name="babylog-${role}-BabyLog"
  else
    name="babylog-${role}-slot-${BABYLOG_SLOT_ID:-1}"
  fi
  if [ -n "$device_type" ]; then
    runtime_id=$(xcrun simctl list runtimes -j | jq -r --arg runtime "$runtime" --arg type "$device_type" '
      [.runtimes[] | select(.name == $runtime and .isAvailable and any(.supportedDeviceTypes[]; .identifier == $type))][0].identifier // empty')
  else
    read -r runtime_id device_type < <(xcrun simctl list runtimes -j | jq -r --arg runtime "$runtime" --arg family "$family" '
      [.runtimes[] | select(.name == $runtime and .isAvailable and any(.supportedDeviceTypes[]; .productFamily == $family))]
      | sort_by(-(.supportedDeviceTypes | length)) | .[0] // empty
      | "\(.identifier) \([.supportedDeviceTypes[] | select(.productFamily == $family)][0].identifier)"')
  fi
  if [ -z "${runtime_id:-}" ] || [ -z "${device_type:-}" ]; then
    echo "No available $runtime simulator runtime for $family${device_type:+ ($device_type)}. Install it in Xcode > Settings > Components." >&2
    return 1
  fi
  udid=$(xcrun simctl list devices -j | jq -r --arg runtime_id "$runtime_id" --arg name "$name" --arg pinned "$pinned_type" '
    .devices[$runtime_id][]? | select(.name == $name and .isAvailable == true and ($pinned == "" or .deviceTypeIdentifier == $pinned)) | .udid' | head -1)
  if [ -z "$udid" ]; then
    udid=$(xcrun simctl create "$name" "$device_type" "$runtime_id")
  fi
  echo "$udid"
}

# Disables background daemons a test or dev simulator doesn't need with `simslim on`.
# A no-op when BABYLOG_SIM_SLIM=0 or simslim isn't installed. simslim's output goes to stderr so a caller's stdout
# stays clean, and a simslim failure leaves the simulator stock instead of failing the run.
babylog_slim_simulator() {
  local udid=$1
  shift
  [ "${BABYLOG_SIM_SLIM:-1}" != 0 ] && command -v simslim >/dev/null 2>&1 || return 0
  simslim on "$udid" "$@" >&2 || echo "Warning: simslim failed for $udid; continuing stock" >&2
}
