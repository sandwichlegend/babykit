#!/usr/bin/env bash
# Lists recent TestFlight builds for Nightly and Dev with their App Store Connect state and source commit.
# Usage: scripts/builds.sh [--limit N] [--contains <sha|#PR>]
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

fail() { printf 'builds: %s\n' "$*" >&2; exit 1; }

limit=5
target=""
while (($#)); do
  case "$1" in
    --limit) limit="${2:-}"; shift 2 || fail "--limit needs a number." ;;
    --contains) target="${2:-}"; shift 2 || fail "--contains needs a commit SHA or #PR." ;;
    *) fail "Unknown argument $1. Usage: scripts/builds.sh [--limit N] [--contains <sha|#PR>]" ;;
  esac
done

state_dir="${BABYLOG_NIGHTLY_STATE_DIR:-$HOME/.babykit/nightly}"
history_file="$state_dir/history.jsonl"
lock_file="$state_dir/run.lock"

resolve_repo() {
  if [[ -n "${BABYLOG_NIGHTLY_REPO:-}" ]]; then
    echo "$BABYLOG_NIGHTLY_REPO"
    return
  fi
  local url
  url="$(git remote get-url origin 2>/dev/null || true)"
  if [[ $url =~ github\.com[:/]([^/[:space:]]+/[^/[:space:]]+)$ ]]; then
    echo "${BASH_REMATCH[1]%.git}"
    return
  fi
  gh repo view --json nameWithOwner -q .nameWithOwner
}

repo="$(resolve_repo)"
git fetch --quiet origin 2>/dev/null || true

want=""
if [[ -n "$target" ]]; then
  if [[ "$target" =~ ^#?([0-9]+)$ ]]; then
    pr="$(gh pr view "${BASH_REMATCH[1]}" --repo "$repo" --json number,state,mergeCommit,headRefOid)"
    if [[ "$(jq -r .state <<<"$pr")" == MERGED ]]; then
      want="$(jq -r .mergeCommit.oid <<<"$pr")"
    else
      want="$(jq -r .headRefOid <<<"$pr")"
      echo "PR #${BASH_REMATCH[1]} is $(jq -r .state <<<"$pr" | tr A-Z a-z), so only its head $want can be in a build."
    fi
  else
    want="$(git rev-parse --verify --quiet "$target^{commit}")" || fail "Unknown commit $target. Fetch it first."
  fi
fi

contains() { git merge-base --is-ancestor "$1" "$2" 2>/dev/null; }

local_nightly_active() {
  [[ -f "$lock_file" ]] || return 1
  exec 8<"$lock_file"
  if /usr/bin/perl -MFcntl=:flock -e 'open(my $f, "<&=", 8) or die; exit(flock($f, LOCK_SH|LOCK_NB) ? 0 : 1)'; then
    exec 8<&-
    return 1
  fi
  exec 8<&-
  return 0
}

report_contains() {
  local latest_valid="$1" latest_sha="$2" unknown_note="$3"
  [[ -n "$want" ]] || return 0
  if [[ -z "$latest_valid" ]]; then
    echo "   -> no processed build in the last $limit."
  elif [[ "$latest_sha" == local ]]; then
    echo "   -> latest processed build $latest_valid $unknown_note"
  elif contains "$want" "$latest_sha"; then
    echo "   -> YES: build $latest_valid ($latest_sha) includes ${want:0:9}."
  else
    echo "   -> NO: build $latest_valid ($latest_sha) does not include ${want:0:9}."
  fi
}

show_builds() {
  local label=$1 channel=$2
  local bundle_id app_id builds history="[]"
  bundle_id="$(awk -F' *= *' '$1 == "BABYLOG_BUNDLE_ID" { print $2 }' "App/Config/Channels/$channel.xcconfig")"
  app_id="$(scripts/asc.sh GET "/v1/apps?filter[bundleId]=$bundle_id&fields[apps]=bundleId" |
    jq -r --arg id "$bundle_id" '.data[] | select(.attributes.bundleId == $id) | .id')"
  [[ -n "$app_id" ]] || fail "App Store Connect has no app for $bundle_id."
  builds="$(scripts/asc.sh GET "/v1/builds?filter[app]=$app_id&sort=-uploadedDate&limit=$limit&fields[builds]=version,processingState,uploadedDate" |
    jq -c '[.data[].attributes]')"
  if [[ "$channel" == Prod && -s "$history_file" ]]; then
    history="$(jq -sc --arg repo "$repo" '[.[] | select(.event == "shipped" and .repo == $repo)]' "$history_file")"
  fi

  echo "== $label ($bundle_id)"
  if [[ "$channel" == Prod ]] && local_nightly_active; then
    local info
    info="$(tr '\n' ' ' <"$lock_file" | sed 's/[[:space:]]*$//')"
    echo "   local nightly running (${info:-active}), no build yet"
  fi
  printf '   %-17s %-23s %-11s %s\n' BUILD UPLOADED STATE COMMIT
  local latest_valid="" latest_sha=""
  while IFS=$'\t' read -r version uploaded state; do
    local sha
    sha="$(jq -r --arg v "$version" 'last(.[] | select(.build_number == $v) | .sha) // "local"' <<<"$history")"
    printf '   %-17s %-23s %-11s %s\n' "$version" "${uploaded:0:16}${uploaded:19}" "$state" "${sha:0:9}"
    if [[ -z "$latest_valid" && "$state" == VALID ]]; then latest_valid="$version"; latest_sha="$sha"; fi
  done < <(jq -r '.[] | [.version, .uploadedDate, .processingState] | @tsv' <<<"$builds")

  report_contains "$latest_valid" "$latest_sha" "is not in local release history, so its commit is unknown."
}

show_builds Nightly Prod
show_builds Dev Dev
