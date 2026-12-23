#!/bin/bash
# This worktree's own iPhone simulator, named babylog-<worktree folder>, on the runtime scripts/test.sh uses.
# udid, build, and install lease it for BABYLOG_SIM_LEASE_MINUTES (default 30). reap shuts it down once that ends.
#   scripts/sim.sh udid                   find or create it, slim it with simslim when installed (keeping widgets and
#                                         the WatchConnectivity daemons; BABYLOG_DEV_SIM_SLIM_ARGS overrides,
#                                         BABYLOG_SIM_SLIM=0 skips), boot it, print its UDID
#   scripts/sim.sh build [scheme]         generate the project and build for it (default babylog-dev)
#   scripts/sim.sh install [scheme]       install the last build, print its bundle ID and URL scheme
#   scripts/sim.sh keep [30m|2h|forever]  keep it booted that long (default 2h), e.g. while someone uses it
#   scripts/sim.sh release                drop the lease and shut it down
#   scripts/sim.sh cleanup                shut down and delete it
# Machine-wide, shared by every worktree and the Actions runner through BABYLOG_STATE_DIR (default ~/.babylog):
#   scripts/sim.sh reap [--quiet]         shut down idle babylog simulators; --quiet prints only what it shut down
#                                         (BABYLOG_REAP_ONLY=<udid> limits every reap to that simulator). Also trims the
#                                         watcher log to its last 500 lines once it tops BABYLOG_WATCHER_LOG_MAX_BYTES
#                                         (default 5 MB; 0 turns it off)
#   scripts/sim.sh prune [--dry-run] [--quiet]
#                                         delete shutdown, unleased disposable babylog test simulators and worktree
#                                         simulators whose checkout no longer exists, plus shutdown babylog XCTestDevices
#                                         clones while no parallel xcodebuild test runs; never touches CI or active sims
#   scripts/sim.sh slots                  show who holds each slot (role, workers, PID, tier) and who is waiting
#   scripts/sim.sh with-e2e-slot [--workers <auto|N>] [--max-workers <M>] [--] <cmd>
#                                         run cmd once one of BABYLOG_E2E_SLOTS (default 2) slots is free, checking
#                                         every BABYLOG_E2E_POLL_SECONDS (default 5). Jobs are prioritized from
#                                         GITHUB_ACTIONS, GITHUB_EVENT_NAME, GITHUB_WORKFLOW, BABYLOG_STAGE, and
#                                         --workers/--max-workers (BABYLOG_E2E_PRIORITY overrides):
#                                           pr-fast > pr > ci > local > local-heavy > background
#                                         Short PR checks go first; snapshots, Extended UI checks, Post-merge UI checks,
#                                         and scheduled runs are lowest priority. While urgent work queues, lower tiers
#                                         yield; while a PR check runs, new expensive locals and background runs defer;
#                                         while any urgent CI runs, background runs defer. Waiting jobs promote after
#                                         BABYLOG_STARVATION_SECONDS (default 300; 0 disables) so no tier starves.
#                                         For BABYLOG_CI_GRACE_SECONDS (default 15) after an urgent CI step finishes,
#                                         new heavy starts wait and one slot stays available. Set BABYLOG_CI_SLOTS=1 to
#                                         reserve a slot for urgent CI statically.
#                                         --workers sets the test workers cmd may run, exported as BABYLOG_SLOT_WORKERS
#                                         (default 1). auto shares BABYLOG_SIM_BUDGET (default 6) workers across slots:
#                                         CI caps at BABYLOG_CI_WORKERS_MAX (default 5), and local runs (plus background
#                                         sharing with urgent CI) cap at BABYLOG_LOCAL_WORKERS_MAX (default 2).
#                                         --max-workers caps either. When --workers auto would only get 1 worker even
#                                         though it could use 2 or more, it waits up to BABYLOG_WORKER_WAIT_SECONDS
#                                         (default 30; 0 disables) without holding a slot, then falls back to 1.
#                                         Every run waits while $HOME has under BABYLOG_MIN_FREE_GB (default 10) free; once a
#                                         slot is busy, runs also wait while compressed RAM tops BABYLOG_MAX_COMPRESSED_PCT
#                                         (default 25) or memory pressure is raised. 0 turns either check off.
#                                         Every heavy simulator/build job takes one: E2E, snapshots, and simulator builds.
#                                         Never nest it: it isn't reentrant.
#   scripts/sim.sh install-reaper         run reap and prune every 10 minutes from launchd; uninstall-reaper removes it
#   scripts/sim.sh install-watcher [args...]
#                                         run simslim watch from launchd so new simulators (and XCTest clones) are slimmed
#                                         before boot; args go to simslim watch (default BABYLOG_WATCHER_SLIM_ARGS, or
#                                         the udid default that keeps widgets and WatchConnectivity; set it empty for a
#                                         full slim). uninstall-watcher removes it
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/ios-runtime.sh
source scripts/ci-paths.sh

name="babylog-$(basename "$PWD")"
derived="${BABYLOG_DERIVED_DATA:-build/DerivedData}"
state="${BABYLOG_STATE_DIR:-$HOME/.babylog}"
lease_minutes="${BABYLOG_SIM_LEASE_MINUTES:-30}"
slots="$state/e2e-slots"
clones="$HOME/Library/Developer/XCTestDevices"
agent_device_leases="$HOME/.agent-device/apple-runner/leases"

devices() {
  xcrun simctl list devices -j | jq -r --arg name "$name" '.devices[][] | select(.name == $name) | .udid'
}

# Finds or creates this worktree's simulator, leases it, slims it, and boots it. "--no-boot" skips the slim and boot,
# for a build that doesn't need a running simulator.
udid() {
  local id
  id=$(devices | head -1)
  if [ -z "$id" ]; then
    local runtime_id device_type
    read -r runtime_id device_type < <(xcrun simctl list runtimes -j | jq -r --arg runtime "$runtime" '
      [.runtimes[] | select(.name == $runtime and .isAvailable)]
      | sort_by(-(.supportedDeviceTypes | length)) | .[0] // empty
      | "\(.identifier) \([.supportedDeviceTypes[] | select(.productFamily == "iPhone")][0].identifier)"')
    if [ -z "${runtime_id:-}" ]; then
      echo "No available $runtime simulator runtime. Install it in Xcode > Settings > Components." >&2
      exit 1
    fi
    id=$(xcrun simctl create "$name" "$device_type" "$runtime_id")
  fi
  extend_lease "$id"
  (reap --quiet) >&2 || true
  if [ "${1:-}" != --no-boot ]; then
    local -a slim_args
    read -ra slim_args <<<"${BABYLOG_DEV_SIM_SLIM_ARGS-$default_dev_slim_args}"
    babylog_slim_simulator "$id" ${slim_args[@]+"${slim_args[@]}"}
    xcrun simctl bootstatus "$id" -b >/dev/null
  fi
  echo "$id"
}

build_settings() {
  xcodebuild -showBuildSettings -json -project App/babylog.xcodeproj -scheme "$1" \
    -destination "id=$2" -derivedDataPath "$derived" 2>/dev/null \
    | jq -r '.[] | select(.target == "babylog") | .buildSettings | "\(.TARGET_BUILD_DIR)/\(.WRAPPER_NAME)"'
}

write_atomic() {
  local tmp
  tmp=$(mktemp "${1%/*}/.${1##*/}.XXXXXX")
  printf '%s\n' "$2" >"$tmp"
  mv "$tmp" "$1"
}

# A lease file holds the epoch second the lease ends, or "forever".
lease_of() { cat "$state/leases/$1" 2>/dev/null || true; }

set_lease() {
  mkdir -p "$state/leases"
  write_atomic "$state/leases/$1" "$2"
}

extend_lease() {
  local current until=$(($(date +%s) + lease_minutes * 60))
  current=$(lease_of "$1")
  if [ "$current" = forever ] || { [[ $current =~ ^[0-9]+$ ]] && ((current >= until)); }; then return; fi
  set_lease "$1" "$until"
}

# A pid alone can be reused, so a process is identified by its pid and start time.
# agent-device and legacy main lock files record local-time lstart; new lock/demand files record LC_ALL=C TZ=UTC so differing TZs/locales agree.
started() { (ps -o lstart= -p "$1" 2>/dev/null || true) | xargs; }
alive() { [ -n "$2" ] && [ "$(started "$1")" = "$(xargs <<<"$2")" ]; }
started_utc() { (LC_ALL=C TZ=UTC ps -o lstart= -p "$1" 2>/dev/null || true) | xargs; }
alive_utc() { [ -n "$2" ] && [ "$(started_utc "$1")" = "$(xargs <<<"$2")" ]; }
alive_slot() {
  local pid=$1 local_start=$2 utc_start="${3:-}"
  [[ $pid =~ ^[1-9][0-9]*$ ]] && kill -0 "$pid" 2>/dev/null || return 1
  if [ -n "$utc_start" ]; then
    alive_utc "$pid" "$utc_start"
  else
    alive "$pid" "$local_start"
  fi
}

# Parses <n>.lock (<pid>|<local start>|<worktree>), optional <n>.meta
# (<pid>|<local start>|<role>|<utc start>|<workers>, kept at 5 fields for older worktrees), and optional <n>.tier
# (<pid>|<utc start>|<tier>). A .meta written before workers existed counts as 1 worker.
parse_slot_lock() {
  local line="" rest meta="${1%.lock}.meta" tier_file="${1%.lock}.tier"
  local m_pid="" m_start="" m_role="" m_utc="" m_workers="" t_pid="" t_utc="" t_tier=""
  slot_pid="" slot_start="" slot_dir="" slot_role="local" slot_utc="" slot_workers=1 slot_tier="local"
  [ -f "$1" ] || return 1
  IFS= read -r line <"$1" || true
  [ -n "$line" ] || return 1
  slot_pid=${line%%|*}
  rest=${line#*|}
  [ "$rest" != "$line" ] || return 0
  slot_start=${rest%%|*}
  slot_dir=${rest#*|}
  if [ "$slot_dir" = "$rest" ]; then slot_dir=""; fi
  if [ -f "$meta" ]; then
    IFS='|' read -r m_pid m_start m_role m_utc m_workers <"$meta" || true
    if [ -n "$m_pid" ] && [ "$m_pid" = "$slot_pid" ] && [ "$m_start" = "$slot_start" ]; then
      if [ "$m_role" = ci ] || [ "$m_role" = local ]; then slot_role="$m_role"; fi
      slot_utc="$m_utc"
      if [[ $m_workers =~ ^[0-9]+$ ]]; then slot_workers=$((10#$m_workers)); fi
    fi
  fi
  slot_tier="$slot_role"
  if [ -n "$slot_utc" ] && [ -f "$tier_file" ]; then
    IFS='|' read -r t_pid t_utc t_tier <"$tier_file" || true
    if [ "$t_pid" = "$slot_pid" ] && [ "$t_utc" = "$slot_utc" ]; then
      case "$t_tier" in
        pr-fast | pr | ci | local | local-heavy | background) slot_tier="$t_tier" ;;
      esac
    fi
  fi
}

# Slot n is the file e2e-slots/<n>.lock. The wrapper holds a kernel flock on it through fd 9 and runs the command as a
# child without fd 9, so a helper the command leaves behind can't hold the slot. <n>.lock records the child as
# <pid>|<local start>|<worktree>; <n>.meta stores <pid>|<local start>|<role>|<utc start>|<workers>.
# If the wrapper is killed first, its flock frees, but the slot stays busy until that child exits.
try_slot() {
  local slot_pid slot_start slot_dir slot_role slot_utc slot_workers slot_tier
  exec 9>>"$1"
  if /usr/bin/perl -MFcntl=:flock -e 'open(my $f, ">&=", 9) or die; exit(flock($f, LOCK_EX|LOCK_NB) ? 0 : 1)'; then
    if parse_slot_lock "$1"; then
      alive_slot "$slot_pid" "$slot_start" "$slot_utc" || return 0
    else
      return 0
    fi
  fi
  exec 9>&-
  return 1
}

acquire_dispatch() {
  exec 8>>"$slots/dispatch.lock"
  /usr/bin/perl -MFcntl=:flock -e 'open(my $f, ">&=", 8) or die; flock($f, LOCK_EX) or die'
}

release_dispatch() {
  exec 8>&-
}

# Parses the slot into the caller's slot_* variables and returns 0 when the slot is currently busy.
slot_busy() {
  [ -f "$1" ] || return 1
  parse_slot_lock "$1" || true
  ! /usr/bin/perl -MFcntl=:flock -e 'open(my $fh, "+<", $ARGV[0]) or exit 1; exit(flock($fh, LOCK_EX|LOCK_NB) ? 0 : 1)' "$1" \
    || alive_slot "$slot_pid" "$slot_start" "$slot_utc"
}

# Prints "<busy slots> <their workers> <busy urgent CI slots> <busy PR slots> <busy non-urgent slots>".
slot_usage() {
  local count=$1 n busy=0 workers=0 urgent=0 pr_busy=0 non_urgent=0
  local slot_pid slot_start slot_dir slot_role slot_utc slot_workers slot_tier
  for ((n = 1; n <= count; n++)); do
    slot_busy "$slots/$n.lock" || continue
    busy=$((busy + 1))
    workers=$((workers + slot_workers))
    case "$slot_tier" in
      pr-fast | pr) urgent=$((urgent + 1)); pr_busy=$((pr_busy + 1)) ;;
      ci) urgent=$((urgent + 1)) ;;
      *) non_urgent=$((non_urgent + 1)) ;;
    esac
  done
  echo "$busy $workers $urgent $pr_busy $non_urgent"
}

clamp() {
  local value=$1 low=$2 high=$3
  if ((value < low)); then value=$low; fi
  if ((value > high)); then value=$high; fi
  echo "$value"
}

# Sets caller's role, tier, base_rank, and is_urgent_ci from existing workflow/stage env vars.
classify_job() {
  local workers=$1 max=$2 single="" prio="${BABYLOG_E2E_PRIORITY:-}"
  local event="${GITHUB_EVENT_NAME:-}" workflow="${GITHUB_WORKFLOW:-}" stage="${BABYLOG_STAGE:-}"
  if { [ "$workers" != auto ] && ((workers == 1)); } || { [ "$workers" = auto ] && ((max == 1)); }; then
    single=1
  fi
  if { [ "${GITHUB_ACTIONS:-}" = true ] && [ "$prio" != local ] && [ "$prio" != local-heavy ]; } \
    || [ "$prio" = pr-fast ] || [ "$prio" = pr ] || [ "$prio" = ci ]; then
    role="ci"
  else
    role="local"
  fi
  if [ -n "$prio" ]; then
    case "$prio" in
      pr-fast | pr | ci | local | local-heavy | background) tier="$prio" ;;
      *) echo "Unknown BABYLOG_E2E_PRIORITY: $prio (expected pr-fast, pr, ci, local, local-heavy, or background)" >&2; exit 64 ;;
    esac
  elif [[ "$stage" == Snapshots || "$stage" == "Compare and record changes" || "$stage" == "Verify all snapshots" ]] \
    || [[ "$workflow" == "Extended UI checks" || "$workflow" == "Post-merge UI checks" || "$workflow" == "PR Snapshots" || "$workflow" == "Update Snapshots" ]] \
    || [ "$event" = schedule ]; then
    tier="background"
  elif [ "${GITHUB_ACTIONS:-}" = true ]; then
    if [ "$event" = pull_request ] && { [ -z "$workflow" ] || [ "$workflow" = CI ]; }; then
      tier=$([ -n "$single" ] && echo pr-fast || echo pr)
    else
      tier="ci"
    fi
  elif [ "$stage" = E2E ] || [ -z "$single" ]; then
    tier="local-heavy"
  else
    tier="local"
  fi
  case "$tier" in
    pr-fast) base_rank=50 is_urgent_ci=1 ;;
    pr) base_rank=40 is_urgent_ci=1 ;;
    ci) base_rank=30 is_urgent_ci=1 ;;
    local) base_rank=20 is_urgent_ci="" ;;
    local-heavy) base_rank=15 is_urgent_ci="" ;;
    background) base_rank=10 is_urgent_ci="" ;;
  esac
}

# Prints how many test workers a run gets, respecting BABYLOG_SIM_BUDGET for auto requests.
compute_slot_workers() {
  local workers=$1 max=$2 role=$3 tier=$4 active_workers=$5 active_urgent=$6 allocated
  local budget=$7 ci_max="${BABYLOG_CI_WORKERS_MAX:-5}"
  local local_max="${BABYLOG_LOCAL_WORKERS_MAX:-2}" remaining
  ((ci_max > budget)) && ci_max=$budget
  ((local_max > budget)) && local_max=$budget
  ((ci_max >= 1)) || ci_max=1
  ((local_max >= 1)) || local_max=1
  remaining=$((budget - active_workers))
  if [ "$workers" != auto ]; then
    allocated=$workers
  elif [ "$role" = ci ] && { [ "$tier" != background ] || ((active_urgent == 0)); }; then
    allocated=$(clamp "$remaining" 1 "$ci_max")
  else
    allocated=$(clamp "$remaining" 1 "$local_max")
  fi
  if ((max > 0 && allocated > max)); then allocated=$max; fi
  echo "$allocated"
}

show_slots() {
  local count="${BABYLOG_E2E_SLOTS:-2}" n tag
  local highest_waiter_rank highest_waiter_tier
  local slot_pid slot_start slot_dir slot_role slot_utc slot_workers slot_tier
  mkdir -p "$slots"
  acquire_dispatch
  for ((n = 1; n <= count; n++)); do
    if slot_busy "$slots/$n.lock"; then
      tag=""
      [ "$slot_tier" = "$slot_role" ] || tag=" [$slot_tier]"
      echo "slot $n: $slot_role, $slot_workers worker(s), pid $slot_pid, $slot_dir$tag"
    else
      echo "slot $n: free"
    fi
  done
  scan_demand show
  release_dispatch
}

now_ms() { /usr/bin/perl -MTime::HiRes=time -e 'printf "%.0f\n", time * 1000'; }

# Prints the grace holder's rank and returns 0 while a CI grace window is active.
ci_grace_rank() {
  local until r_until="" r_rank=""
  [ -f "$slots/ci-grace" ] && IFS= read -r until <"$slots/ci-grace" || return 1
  [[ $until =~ ^[0-9]+$ ]] && ((until > $(now_ms))) || return 1
  if [ -f "$slots/ci-grace.rank" ]; then
    IFS='|' read -r r_until r_rank <"$slots/ci-grace.rank" || true
    if [ "$r_until" = "$until" ] && [[ $r_rank =~ ^[0-9]+$ ]]; then
      echo "$((10#$r_rank))"
      return 0
    fi
  fi
  echo 30
}

set_ci_grace() {
  local grace="${BABYLOG_CI_GRACE_SECONDS:-15}" rank="${1:-30}" until
  [[ $grace =~ ^[0-9]+$ ]] && ((grace > 0)) || return 0
  until=$(($(now_ms) + grace * 1000))
  # Keep ci-grace as a bare millisecond timestamp so older worktrees still read it.
  write_atomic "$slots/ci-grace" "$until"
  write_atomic "$slots/ci-grace.rank" "$until|$rank"
}

# Older worktrees only read ci-demand. Leave the free slot available to short
# builds while a larger run waits for a second worker.
write_demand() {
  local reason=$1
  write_atomic "$demand_file" "$$|$my_utc|$tier|$effective_rank|$reason|$solo_workers|$PWD"
  if [ -n "$legacy_demand_file" ]; then
    if [ "$reason" = workers ]; then
      rm -f "$legacy_demand_file"
    else
      write_atomic "$legacy_demand_file" "$$|$my_utc|$PWD"
    fi
  fi
}

scan_demand() {
  local mode=$1 f pid start d_tier d_rank reason want dir tag
  local -a observed
  highest_waiter_rank=0
  highest_waiter_tier=""
  for f in "$slots"/demand.* "$slots"/ci-demand.*; do
    [ -f "$f" ] || continue
    [[ ${f##*.} != "$$" ]] || continue
    if [[ $f == "$slots"/ci-demand.* ]]; then
      IFS='|' read -r pid start dir <"$f" || continue
      [ ! -f "$slots/demand.$pid" ] || continue
      d_tier=ci d_rank=30 reason=slot want=1
    else
      IFS='|' read -r pid start d_tier d_rank reason want dir <"$f" || continue
    fi
    # Enumerating every process can stall for seconds while the simulator boots.
    if ! [[ $pid =~ ^[1-9][0-9]*$ ]] || ! kill -0 "$pid" 2>/dev/null \
      || ! read -r -a observed < <(LC_ALL=C TZ=UTC ps -p "$pid" -o lstart= 2>/dev/null) \
      || [ "${observed[*]}" != "$start" ]; then
      rm -f "$f"
      continue
    fi
    if [ "$mode" = show ]; then
      tag="$d_tier"
      if [[ $want =~ ^[0-9]+$ ]] && ((10#$want > 1)); then tag+=", wants $((10#$want))"; fi
      if [[ $d_rank =~ ^[0-9]+$ ]] && ((10#$d_rank >= 100)); then tag+=", promoted"; fi
      case "$d_tier" in
        pr-fast | pr | ci) echo "ci waiting: pid $pid, $dir ($tag)" ;;
        *) echo "waiting ($tag): pid $pid, $dir" ;;
      esac
    elif [ "$reason" = workers ] && ((solo_workers == 1)); then
      continue
    elif [[ $d_rank =~ ^[0-9]+$ ]] && ((10#$d_rank > highest_waiter_rank)); then
      highest_waiter_rank=$((10#$d_rank))
      highest_waiter_tier="$d_tier"
    fi
  done
}

# Runs in with_e2e_slot's scope, from its traps.
cleanup_waiter() {
  rm -f "${demand_file:-}" "${legacy_demand_file:-}"
}

cancel_waiter() {
  local sig=$1
  [ -n "${sleep_pid:-}" ] && kill "$sleep_pid" 2>/dev/null || true
  cleanup_waiter
  trap - "$sig" EXIT
  kill -s "$sig" $$
}

stop_child() {
  caught=$1 interrupted=1
  cleanup_waiter
  kill -TERM "$child" 2>/dev/null || true
}

# Prints why the Mac can't take another heavy job and returns 0, or returns 1 when it can. Low disk gates every slot.
# Memory gates only a second or later slot, so one job always runs and a pressured Mac still makes progress.
resource_gate_reason() {
  local busy=$1 min_free_gb="${BABYLOG_MIN_FREE_GB:-10}" max_pct="${BABYLOG_MAX_COMPRESSED_PCT:-25}"
  local avail_kb compressed memsize pressure pct
  if ((min_free_gb > 0)); then
    avail_kb=$(df -Pk "$HOME" 2>/dev/null | awk 'NR == 2 { print $4 }' || true)
    if [[ $avail_kb =~ ^[0-9]+$ ]] && ((avail_kb / 1048576 < min_free_gb)); then
      echo "low-disk ($((avail_kb / 1048576))G free, need ${min_free_gb}G)"
      return 0
    fi
  fi
  ((busy >= 1 && max_pct > 0)) || return 1
  compressed=$(sysctl -n vm.compressor_bytes_used 2>/dev/null || true)
  memsize=$(sysctl -n hw.memsize 2>/dev/null || true)
  pressure=$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null || true)
  [[ $compressed =~ ^[0-9]+$ && $memsize =~ ^[1-9][0-9]*$ && $pressure =~ ^[0-9]+$ ]] || return 1
  pct=$((compressed * 100 / memsize))
  if ((pressure > 1 || pct > max_pct)); then
    echo "high-memory (${pct}% compressed, pressure $pressure)"
    return 0
  fi
  return 1
}

record_wait_event() {
  case ",$wait_events," in
    *,"$1",*) ;;
    ",,") wait_events="$1" ;;
    *) wait_events="$wait_events,$1" ;;
  esac
}

# A canceled Actions step can orphan its entire shell tree without signaling the slot wrapper.
guard_ci_job() {
  local owner=$PPID parent executable
  while ((owner > 1)); do
    read -r parent executable < <(ps -ww -p "$owner" -o ppid=,comm=) || return 0
    [[ ${executable##*/} == Runner.Worker ]] && break
    owner=$parent
  done
  ((owner > 1)) || return 0
  # The runner waits for EOF on both output pipes. A late helper must never keep the step open.
  python3 - "$owner" "$$" >/dev/null 2>&1 <<'PYGUARD' &
import errno, os, select, signal, sys

worker, wrapper = map(int, sys.argv[1:])
if os.getppid() != wrapper:
    sys.exit(0)
events = [select.kevent(pid, filter=select.KQ_FILTER_PROC, flags=select.KQ_EV_ADD,
                        fflags=select.KQ_NOTE_EXIT) for pid in (worker, wrapper)]
try:
    event = select.kqueue().control(events, 1)[0]
except ProcessLookupError:
    event = None
if event and event.flags & select.KQ_EV_ERROR and event.data != errno.ESRCH:
    sys.exit(0)
if (event is None or event.ident == worker) and os.getppid() == wrapper:
    os.kill(wrapper, signal.SIGTERM)
PYGUARD
}

with_e2e_slot() {
  local count="${BABYLOG_E2E_SLOTS:-2}" ci_slots="${BABYLOG_CI_SLOTS:-0}" poll_seconds="${BABYLOG_E2E_POLL_SECONDS:-5}"
  local worker_wait_cap="${BABYLOG_WORKER_WAIT_SECONDS:-30}"
  local starvation_s="${BABYLOG_STARVATION_SECONDS:-300}" budget="${BABYLOG_SIM_BUDGET:-6}"
  local role="local" tier="local" base_rank=20 is_urgent_ci="" n logged_reason="" child="" sleep_pid=""
  local queued_ms acquired my_utc
  local caught="" interrupted="" status demand_file="" legacy_demand_file="" workers=1 max_workers=0
  local effective_rank=0 last_demand="" promoted="" solo_workers
  local worker_wait_start_ms="" worker_waited_s=0 worker_fallback="" wait_events=""
  local usage="Usage: scripts/sim.sh with-e2e-slot [--workers <auto|N>] [--max-workers <M>] [--] <cmd> [args...]"
  while (($#)); do
    case "$1" in
      --workers) workers=${2:-}; shift 2 || shift ;;
      --max-workers) max_workers=${2:-}; shift 2 || shift ;;
      --) shift; break ;;
      *) break ;;
    esac
  done
  if ! (($#)) || ! [[ $workers =~ ^([0-9]+|auto)$ && $max_workers =~ ^[0-9]+$ ]]; then echo "$usage" >&2; exit 64; fi
  if [ "$workers" != auto ]; then
    workers=$((10#$workers))
    ((workers >= 1)) || { echo "$usage" >&2; exit 64; }
  fi
  max_workers=$((10#$max_workers))
  [[ $budget =~ ^[0-9]+$ ]] && ((10#$budget >= 1)) && budget=$((10#$budget)) || budget=6
  [[ $worker_wait_cap =~ ^[0-9]+$ ]] && worker_wait_cap=$((10#$worker_wait_cap)) || worker_wait_cap=30
  [[ $starvation_s =~ ^[0-9]+$ ]] && starvation_s=$((10#$starvation_s)) || starvation_s=300
  classify_job "$workers" "$max_workers"
  solo_workers=$(compute_slot_workers "$workers" "$max_workers" "$role" "$tier" 0 0 "$budget")
  local grace_rank_out=30
  if ((base_rank >= 40)); then grace_rank_out=40; fi
  mkdir -p "$slots"
  queued_ms=$(now_ms)
  my_utc=$(started_utc $$)
  demand_file="$slots/demand.$$"
  if [ -n "$is_urgent_ci" ]; then legacy_demand_file="$slots/ci-demand.$$"; fi
  trap cleanup_waiter EXIT
  trap 'cancel_waiter INT' INT
  trap 'cancel_waiter TERM' TERM
  trap 'cancel_waiter HUP' HUP
  if [[ "${GITHUB_ACTIONS:-}" == true && -n "${GITHUB_RUN_ID:-}" ]]; then guard_ci_job; fi
  while :; do
    local claimed="" wait_reason="" wait_tag="" local_limit="$count"
    local total_busy=0 active_workers=0 active_urgent=0 active_pr=0 active_non_urgent=0
    local highest_waiter_rank=0 highest_waiter_tier="" grace_rank="" gate_reason="" allocated=1 now
    local -a candidates=()
    worker_fallback=""
    now=$(now_ms)
    if ((starvation_s > 0 && now - queued_ms >= starvation_s * 1000)); then
      promoted=1
      effective_rank=$((100 + base_rank))
    else
      effective_rank=$base_rank
    fi
    acquire_dispatch
    read -r total_busy active_workers active_urgent active_pr active_non_urgent < <(slot_usage "$count")
    scan_demand priority
    if ((highest_waiter_rank > effective_rank)); then
      case "$highest_waiter_tier" in
        pr-fast | pr | ci) wait_reason="ci-waiting:$highest_waiter_tier" wait_tag="ci-waiting" ;;
        *) wait_reason="priority:$highest_waiter_tier" wait_tag="priority" ;;
      esac
    elif [ -z "$is_urgent_ci" ] && [ -z "$promoted" ] && ((ci_slots > 0 && count > 1)); then
      local_limit=$((count - ci_slots))
      ((local_limit >= 1)) || local_limit=1
      if ((active_non_urgent >= local_limit)); then
        wait_reason="ci-reserved" wait_tag="ci-reserved"
      fi
    fi
    if [ -z "$wait_reason" ] && ((total_busy >= count)); then
      wait_reason="slots" wait_tag="slots"
    fi
    if [ -z "$wait_reason" ] && grace_rank=$(ci_grace_rank) && ((effective_rank < grace_rank)); then
      # Both slots can be free between CI steps. A five-worker job would leave the next step just one worker.
      if ((total_busy >= count - 1 || solo_workers > 1)) || [[ $tier == background || $tier == local-heavy ]]; then
        wait_reason="ci-grace" wait_tag="ci-grace"
      fi
    fi
    if [ -z "$wait_reason" ] && [ -z "$promoted" ]; then
      if [ "$tier" = local-heavy ] && ((active_pr > 0)); then
        wait_reason="pr-active" wait_tag="pr-active"
      elif [ "$tier" = background ] && ((active_urgent > 0)); then
        wait_reason="ci-active" wait_tag="ci-active"
      fi
    fi
    if [ -z "$wait_reason" ] && gate_reason=$(resource_gate_reason "$total_busy"); then
      wait_reason="resource:$gate_reason" wait_tag="resource"
    fi
    if [[ -z "$wait_reason" && "$workers" == auto ]] && ((active_workers >= budget)); then
      wait_reason="budget" wait_tag="budget"
    fi
    if [ -z "$wait_reason" ]; then
      allocated=$(compute_slot_workers "$workers" "$max_workers" "$role" "$tier" "$active_workers" "$active_urgent" "$budget")
      if [ "$workers" = auto ] && ((allocated == 1 && solo_workers > 1 && active_workers > 0 && worker_wait_cap > 0)); then
        if [ -z "$worker_wait_start_ms" ]; then worker_wait_start_ms=$now; fi
        worker_waited_s=$(((now - worker_wait_start_ms + 500) / 1000))
        if ((now - worker_wait_start_ms < worker_wait_cap * 1000)); then
          wait_reason="workers ($allocated available of $budget; waiting up to ${worker_wait_cap}s for >=2 of $solo_workers)"
          wait_tag="workers"
        else
          worker_fallback=1
        fi
      fi
    fi
    if [ -z "$wait_reason" ]; then
      if [ "$role" = ci ]; then
        # CI claims from the top slot downward so slot 2 maps to babylog-*-BabyLog and leaves slot 1 free for local runs.
        for ((n = count; n >= 1; n--)); do candidates+=("$n"); done
      else
        for ((n = 1; n <= count; n++)); do candidates+=("$n"); done
      fi
      for n in ${candidates[@]+"${candidates[@]}"}; do
        try_slot "$slots/$n.lock" || continue
        # A background child ignores SIGINT, so the wrapper stops it with TERM and holds the slot until it exits.
        trap 'stop_child INT' INT
        trap 'stop_child TERM' TERM
        trap 'stop_child HUP' HUP
        acquired=$SECONDS
        if [ -n "$worker_wait_start_ms" ]; then
          worker_waited_s=$(((now - worker_wait_start_ms + 500) / 1000))
        fi
        BABYLOG_SLOT_ID="$n" BABYLOG_SLOT_WORKERS="$allocated" "$@" 8>&- 9>&- &
        child=$!
        local local_start utc_start
        local_start=$(started "$child")
        utc_start=$(started_utc "$child")
        write_atomic "$slots/$n.meta" "$child|$local_start|$role|$utc_start|$allocated"
        write_atomic "$slots/$n.tier" "$child|$utc_start|$tier"
        echo "$child|$local_start|$PWD" >"$slots/$n.lock"
        cleanup_waiter
        claimed=1
        break
      done
      if [ -z "$claimed" ]; then wait_reason="slots" wait_tag="slots"; fi
    fi
    if [ -n "$wait_reason" ]; then
      local demand_kind=slot
      if [ -n "$worker_wait_start_ms" ] && ((now - worker_wait_start_ms < worker_wait_cap * 1000)); then
        demand_kind=workers
      fi
      if [ "$last_demand" != "$effective_rank:$demand_kind" ]; then
        write_demand "$demand_kind"
        last_demand="$effective_rank:$demand_kind"
      fi
    fi
    release_dispatch
    if [ -n "$claimed" ]; then
      local queue=0
      if [ -n "$wait_events" ]; then queue=$(((now - queued_ms + 500) / 1000)); fi
      if [ -n "$worker_fallback" ]; then
        echo "E2E: slot $n granted $allocated worker(s) ($tier; fell back after ${worker_waited_s}s worker wait, wanted >=2 of $solo_workers)" >&2
      elif [ -n "$worker_wait_start_ms" ]; then
        echo "E2E: slot $n granted $allocated worker(s) ($tier; after ${worker_waited_s}s worker wait)" >&2
      elif [ -n "$logged_reason" ]; then
        echo "E2E: slot $n granted $allocated worker(s) ($tier; waited ${queue}s${promoted:+, promoted after starvation cap})" >&2
      fi
      # A trapped signal ends wait early, so wait again until the child itself has exited.
      while :; do
        interrupted=""
        wait "$child" && status=0 || status=$?
        [ -n "$interrupted" ] || break
      done
      # Hold a short grace window before unlocking the slot so back-to-back urgent CI steps keep their slot.
      # Serialize the grace write + slot release under dispatch.lock so no concurrent claimer sees the slot free first.
      if [ -n "$is_urgent_ci" ] && [ -z "$caught" ]; then
        acquire_dispatch
        set_ci_grace "$grace_rank_out"
        exec 9>&-
        release_dispatch
      else
        exec 9>&-
      fi
      if [[ -n "${GITHUB_STEP_SUMMARY:-}" && -n "${BABYLOG_STAGE:-}" ]]; then
        local elapsed=$((SECONDS - acquired)) summary_note=" · Priority $tier" formatted_events="${wait_events//,/, }"
        if [ -n "$worker_fallback" ]; then
          summary_note+=" · Waited: ${formatted_events} (worker wait ${worker_waited_s}s, fell back to ${allocated}/${solo_workers})"
        elif [ -n "$worker_wait_start_ms" ]; then
          summary_note+=" · Waited: ${formatted_events} (worker wait ${worker_waited_s}s)"
        elif [ -n "$wait_events" ]; then
          summary_note+=" · Waited: ${formatted_events}${promoted:+ (promoted)}"
        fi
        printf -- '- **%s** · %dm %02ds · Workers %d · Slot wait %dm %02ds%s\n' \
          "$BABYLOG_STAGE" "$((elapsed / 60))" "$((elapsed % 60))" "$allocated" "$((queue / 60))" "$((queue % 60))" "$summary_note" \
          >>"$GITHUB_STEP_SUMMARY" || true
      fi
      # Die of the same signal, so a caller such as e2e-test.sh stops too.
      if [ -n "$caught" ]; then
        trap - "$caught"
        kill -s "$caught" $$
      fi
      exit "$status"
    fi
    record_wait_event "$wait_tag"
    # Log once per kind of wait, not each time the memory, disk, or worker numbers move.
    if [ "${wait_reason%% (*}" != "$logged_reason" ]; then
      logged_reason=${wait_reason%% (*}
      local holders
      holders=$(for ((n = 1; n <= count; n++)); do
        local slot_pid slot_start slot_dir slot_role slot_utc slot_workers slot_tier
        if slot_busy "$slots/$n.lock"; then
          printf '%s\n' "$slot_dir"
        fi
      done | paste -sd ' ' -)
      case "$wait_reason" in
        resource:*)
          echo "E2E: waiting for the Mac to free up: ${wait_reason#resource:}${holders:+, slots held by $holders}" >&2 ;;
        ci-waiting:*)
          echo "E2E: waiting for CI to claim a slot (${wait_reason#ci-waiting:} queued)${holders:+, held by $holders}" >&2 ;;
        priority:*)
          echo "E2E: waiting for higher-priority ${wait_reason#priority:} job to claim a slot${holders:+, held by $holders}" >&2 ;;
        ci-grace)
          echo "E2E: waiting for CI grace window ($tier)${holders:+, held by $holders}" >&2 ;;
        ci-reserved)
          echo "E2E: waiting for one of $local_limit local slot(s) ($((count - local_limit)) reserved for CI)${holders:+, held by $holders}" >&2 ;;
        pr-active)
          echo "E2E: deferring $tier run while PR check runs${holders:+, held by $holders}" >&2 ;;
        ci-active)
          echo "E2E: deferring $tier run while CI runs${holders:+, held by $holders}" >&2 ;;
        budget)
          echo "E2E: waiting for a free worker ($active_workers of $budget in use)" >&2 ;;
        workers*)
          echo "E2E: waiting up to ${worker_wait_cap}s for >=2 workers ($allocated available of $budget; want up to $solo_workers)${holders:+, slots held by $holders}" >&2 ;;
        *)
          echo "E2E: waiting for one of $count slots${holders:+, held by $holders}" >&2 ;;
      esac
    fi
    sleep "$poll_seconds" &
    sleep_pid=$!
    wait "$sleep_pid" 2>/dev/null || true
    sleep_pid=""
  done
}

# agent-device's runner for a simulator: "none" without a live runner, "busy <why>", or "idle <runner pid>".
agent_device() {
  local file="$agent_device_leases/$1.json" pid start log last at
  [ -f "$file" ] || { echo none; return; }
  IFS=$'\t' read -r pid start log < <(jq -r '[.runnerPid, .runnerStartTime, .runnerLogPath] | map(. // "") | @tsv' "$file" 2>/dev/null) \
    || { echo "busy, its lease file doesn't parse"; return; }
  alive "$pid" "$start" || { echo none; return; }
  # The runner logs an idle heartbeat each minute. Any other timestamped line is real use.
  last=$(grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{8}' "$log" 2>/dev/null \
    | grep -vE 'AGENT_DEVICE_RUNNER_IDLE_KEEPALIVE$|[] ]LIVE$' | tail -1 || true)
  at=$(sed -nE 's/^([0-9-]{10} [0-9:]{8})[.0-9]*([+-][0-9]{4}).*/\1\2/p' <<<"$last")
  at=$(date -j -f '%Y-%m-%d %H:%M:%S%z' "$at" +%s 2>/dev/null) || { echo "busy, its runner log doesn't parse"; return; }
  if ((now - at < lease_minutes * 60)); then
    echo "busy, agent-device used it $(((now - at) / 60))m ago"
  else
    echo "idle $pid"
  fi
}

# A clone can't be traced back to the run that made it, so any parallel xcodebuild test keeps every clone.
# agent-device's runner tests with -parallel-testing-enabled NO, never clones, and lives for hours, so it doesn't count.
parallel_xcodebuild_running() {
  awk '/ (test|test-without-building)( |$)/ && !/-parallel-testing-enabled NO/ { found = 1 } END { exit !found }' <<<"$xcodebuilds"
}

# The reap rules, first match wins. Prints "<keep|shutdown|ignore> <runner pid to stop, or -> <reason>".
decide() {
  local set=$1 udid=$2 name=$3 lease ended device
  if [ "$set" = clones ] && [[ $name != "Clone "*" of babylog-"* ]]; then echo "ignore - not a babylog clone"; return; fi
  if grep -q -- "-destination id=$udid" <<<"$xcodebuilds"; then echo "keep - an xcodebuild runs on it"; return; fi
  if [ "$set" = clones ]; then
    if parallel_xcodebuild_running; then
      echo "keep - an xcodebuild test is running"
    else
      echo "shutdown - XCTest clone and no xcodebuild test is running"
    fi
    return
  fi
  case $name in
    babylog-e2e-* | babylog-snapshots-*) echo "shutdown - test simulator and no xcodebuild runs on it"; return ;;
    babylog-*) ;;
    *) echo "ignore - not a babylog simulator"; return ;;
  esac
  lease=$(lease_of "$udid")
  if [ "$lease" = forever ]; then echo "keep - leased forever"; return; fi
  if [[ $lease =~ ^[0-9]+$ ]] && ((lease > now)); then echo "keep - leased until $(date -r "$lease" '+%H:%M')"; return; fi
  ended="no lease"
  if [ -n "$lease" ]; then ended="lease ended"; fi
  device=$(agent_device "$udid")
  case $device in
    busy*) echo "keep - ${device#busy, }" ;;
    idle*) echo "shutdown ${device#idle } $ended and its agent-device runner is idle" ;;
    *) echo "shutdown - $ended" ;;
  esac
}

# launchd opens the watcher's log for appending, so rewriting it in place shrinks the file simslim writes to.
trim_watcher_log() {
  local max="${BABYLOG_WATCHER_LOG_MAX_BYTES:-5242880}" log tmp
  log="$HOME/Library/Logs/$(tr . - <<<"${watcher_label#local.}").log"
  [[ $max =~ ^[0-9]+$ ]] && ((max > 0)) && [ -f "$log" ] && [ "$(stat -f %z "$log")" -gt "$max" ] || return 0
  tmp=$(mktemp)
  tail -n 500 "$log" | tail -c "$max" >"$tmp" && cat "$tmp" >"$log"
  rm -f "$tmp"
}

reap() {
  local quiet="${1:-}" only="${BABYLOG_REAP_ONLY:-}" set udid name action runner reason simctl
  trim_watcher_log
  now=$(date +%s)
  xcodebuilds=$(ps -axo command= | grep -E '^[^ ]*xcodebuild ' || true)
  while read -r set udid name; do
    [ -z "$only" ] || [ "$udid" = "$only" ] || continue
    read -r action runner reason < <(decide "$set" "$udid" "$name")
    case $action in
      keep) [ "$quiet" = --quiet ] || echo "$(date '+%F %T') Keep $name ($udid): $reason" ;;
      shutdown)
        if [ "$runner" != - ]; then kill "$runner" 2>/dev/null || true; fi
        simctl=(xcrun simctl)
        if [ "$set" = clones ]; then simctl+=(--set "$clones"); fi
        "${simctl[@]}" shutdown "$udid" 2>/dev/null || true
        echo "$(date '+%F %T') Shut down $name ($udid): $reason"
        ;;
    esac
  done < <(
    xcrun simctl list devices booted -j | jq -r '.devices[][] | "default \(.udid) \(.name)"'
    if [ -d "$clones" ]; then xcrun simctl --set "$clones" list devices booted -j | jq -r '.devices[][] | "clones \(.udid) \(.name)"'; fi
  )
}

prune_decide() {
  local udid=$1 name=$2 device_state=$3 active_worktrees=$4 lease folder
  [[ $name == babylog-* ]] || { echo "ignore not a babylog simulator"; return; }
  [ "$device_state" = Shutdown ] || { echo "keep state is $device_state"; return; }
  if grep -q -- "-destination id=$udid" <<<"$xcodebuilds"; then echo "keep an xcodebuild runs on it"; return; fi
  lease=$(lease_of "$udid")
  if [ "$lease" = forever ]; then echo "keep leased forever"; return; fi
  if [[ $lease =~ ^[0-9]+$ ]] && ((lease > now)); then echo "keep leased until $(date -r "$lease" '+%H:%M')"; return; fi
  case $name in
    babylog-BabyLog | babylog-babylog | babylog-e2e-BabyLog | babylog-e2e-ipad-BabyLog | babylog-snapshots-BabyLog | \
    babylog-e2e-template-BabyLog | babylog-e2e-ipad-template-BabyLog | babylog-e2e-template-slot-* | babylog-e2e-ipad-template-slot-* | \
    babylog-e2e-slot-* | babylog-e2e-ipad-slot-* | babylog-snapshots-slot-*)
      echo "keep shared runner or slot simulator"; return ;;
  esac
  # Check active worktree names before disposable-prefix patterns so a worktree named `e2e-*` or `snapshots-*` is kept.
  folder="${name#babylog-}"
  if grep -Fqx -- "$folder" <<<"$active_worktrees"; then
    echo "keep worktree $folder exists"; return
  fi
  case $name in
    babylog-e2e-* | babylog-snapshots-*)
      echo "delete disposable per-worktree test simulator"; return ;;
    babylog-duo-*)
      folder="${name#babylog-duo-}"
      if grep -Fqx -- "$folder" <<<"$active_worktrees"; then
        echo "keep worktree $folder exists"; return
      fi ;;
  esac
  echo "delete worktree $folder no longer exists"
}

prune_clone_decide() {
  local name=$1 device_state=$2
  [[ $name == "Clone "*" of babylog-"* ]] || { echo "ignore not a babylog clone"; return; }
  [ "$device_state" = Shutdown ] || { echo "keep state is $device_state"; return; }
  if parallel_xcodebuild_running; then echo "keep an xcodebuild test is running"; return; fi
  echo "delete XCTest clone and no xcodebuild test is running"
}

prune() {
  local dry_run="" quiet="" set udid device_state name action reason simctl worktree_list active_worktrees
  while (($#)); do
    case "$1" in
      --dry-run) dry_run=1 ;;
      --quiet) quiet=1 ;;
      *) echo "Usage: scripts/sim.sh prune [--dry-run] [--quiet]" >&2; exit 64 ;;
    esac
    shift
  done
  now=$(date +%s)
  xcodebuilds=$(ps -axo command= | grep -E '^[^ ]*xcodebuild ' || true)
  worktree_list=$(git worktree list --porcelain 2>/dev/null) || {
    echo "Refusing to prune: git worktree list failed in $PWD" >&2
    return 1
  }
  active_worktrees=$(
    {
      sed -n 's/^worktree //p' <<<"$worktree_list" | while IFS= read -r dir; do
        [ -d "$dir" ] && basename "$dir"
      done
      basename "$PWD"
    } | sort -u
  )
  while IFS=$'\t' read -r set udid device_state name; do
    [ -n "$udid" ] || continue
    simctl=(xcrun simctl)
    if [ "$set" = clones ]; then
      simctl+=(--set "$clones")
      read -r action reason < <(prune_clone_decide "$name" "$device_state")
    else
      read -r action reason < <(prune_decide "$udid" "$name" "$device_state" "$active_worktrees")
    fi
    case $action in
      keep) [ -n "$quiet" ] || echo "$(date '+%F %T') Keep $name ($udid): $reason" ;;
      delete)
        if [ -n "$dry_run" ]; then
          echo "$(date '+%F %T') Would delete $name ($udid): $reason"
        else
          rm -f "$state/leases/$udid"
          "${simctl[@]}" delete "$udid" 2>/dev/null || true
          echo "$(date '+%F %T') Deleted $name ($udid): $reason"
        fi
        ;;
    esac
  done < <(
    xcrun simctl list devices -j | jq -r '.devices[][] | "default\t\(.udid)\t\(.state)\t\(.name)"'
    if [ -d "$clones" ]; then
      xcrun simctl --set "$clones" list devices -j | jq -r '.devices[][] | "clones\t\(.udid)\t\(.state)\t\(.name)"'
    fi
  )
}

reaper_label="${BABYLOG_REAPER_LABEL:-local.babylog.sim-reaper}"
reaper_plist="$HOME/Library/LaunchAgents/$reaper_label.plist"
watcher_label="${BABYLOG_WATCHER_LABEL:-local.babylog.sim-watcher}"
# WidgetKit needs linkd and siriactionsd to resolve App Intents. Without them, placed widgets stay redacted.
default_dev_slim_args="--except widgets --keep com.apple.wcd,com.apple.companiond,com.apple.identityservicesd,com.apple.ids_simd,com.apple.linkd,com.apple.siriactionsd"
watcher_plist="$HOME/Library/LaunchAgents/$watcher_label.plist"

xml_escape() {
  local s=${1//&/&amp;}
  s=${s//</&lt;}
  printf '%s' "${s//>/&gt;}"
}

case "${1:-}" in
  udid)
    udid
    ;;
  build)
    id=$(udid --no-boot)
    (cd App && xcodegen generate --quiet)
    # with_e2e_slot exits when its command does, so it runs in a subshell.
    (with_e2e_slot nice -n 10 xcodebuild build -project App/babylog.xcodeproj -scheme "${2:-babylog-dev}" \
      -destination "id=$id" -derivedDataPath "$derived" -quiet)
    echo "Built ${2:-babylog-dev} for $name ($id)"
    ;;
  install)
    id=$(udid)
    app=$(build_settings "${2:-babylog-dev}" "$id")
    if [ ! -d "$app" ]; then
      echo "No build at $app. Run scripts/sim.sh build ${2:-babylog-dev} first." >&2
      exit 1
    fi
    xcrun simctl install "$id" "$app"
    echo "Installed $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist") on $name ($id)"
    echo "URL scheme $(/usr/libexec/PlistBuddy -c 'Print :BabylogURLScheme' "$app/Info.plist")"
    ;;
  keep)
    span="${2:-2h}"
    if [ "$span" = forever ]; then
      until=forever
    elif [[ $span =~ ^([0-9]+)m$ ]]; then
      until=$(($(date +%s) + 10#${BASH_REMATCH[1]} * 60))
    elif [[ $span =~ ^([0-9]+)h$ ]]; then
      until=$(($(date +%s) + 10#${BASH_REMATCH[1]} * 3600))
    else
      echo "Usage: scripts/sim.sh keep [<minutes>m|<hours>h|forever]" >&2
      exit 64
    fi
    id=$(udid)
    set_lease "$id" "$until"
    if [ "$until" = forever ]; then
      echo "Keeping $name ($id) booted until scripts/sim.sh release"
    else
      echo "Keeping $name ($id) booted until $(date -r "$until" '+%H:%M')"
    fi
    ;;
  release)
    for id in $(devices); do
      rm -f "$state/leases/$id"
      xcrun simctl shutdown "$id" 2>/dev/null || true
      echo "Released and shut down $name ($id)"
    done
    ;;
  cleanup)
    for id in $(devices); do
      rm -f "$state/leases/$id"
      xcrun simctl shutdown "$id" 2>/dev/null || true
      xcrun simctl delete "$id"
      echo "Deleted $name ($id)"
    done
    ;;
  reap)
    reap "${@:2}"
    ;;
  prune)
    prune "${@:2}"
    ;;
  slots)
    show_slots
    ;;
  with-e2e-slot)
    with_e2e_slot "${@:2}"
    ;;
  install-reaper)
    # launchd runs the main checkout's copy, which outlives any worktree.
    main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
    log="$HOME/Library/Logs/$(tr . - <<<"${reaper_label#local.}").log"
    mkdir -p "$(dirname "$reaper_plist")" "$(dirname "$log")"
    cat >"$reaper_plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$reaper_label</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>-c</string><string>"\$1" reap --quiet &amp;&amp; "\$1" prune --quiet</string><string>--</string><string>$main/scripts/sim.sh</string></array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    <key>BABYLOG_STATE_DIR</key><string>$state</string>
  </dict>
  <key>StartInterval</key><integer>600</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$log</string>
  <key>StandardErrorPath</key><string>$log</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$UID/$reaper_label" 2>/dev/null || true
    launchctl bootstrap "gui/$UID" "$reaper_plist"
    echo "Installed $reaper_label: $main/scripts/sim.sh reap and prune every 10 minutes, logging to $log"
    ;;
  uninstall-reaper)
    launchctl bootout "gui/$UID/$reaper_label" 2>/dev/null || true
    rm -f "$reaper_plist"
    echo "Removed $reaper_label"
    ;;
  install-watcher)
    if ! simslim_bin=$(command -v simslim); then
      echo "simslim isn't installed. Run: brew install mobai-app/tap/simslim" >&2
      exit 1
    fi
    if [ $# -gt 1 ]; then
      watch_args=("${@:2}")
    else
      read -ra watch_args <<<"${BABYLOG_WATCHER_SLIM_ARGS-$default_dev_slim_args}"
    fi
    log="$HOME/Library/Logs/$(tr . - <<<"${watcher_label#local.}").log"
    mkdir -p "$(dirname "$watcher_plist")" "$(dirname "$log")"
    program="<string>$(xml_escape "$simslim_bin")</string><string>watch</string>"
    for arg in ${watch_args[@]+"${watch_args[@]}"}; do
      program+="<string>$(xml_escape "$arg")</string>"
    done
    cat >"$watcher_plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$(xml_escape "$watcher_label")</string>
  <key>ProgramArguments</key>
  <array>$program</array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$(xml_escape "$log")</string>
  <key>StandardErrorPath</key><string>$(xml_escape "$log")</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$UID/$watcher_label" 2>/dev/null || true
    # bootout tears down a KeepAlive job asynchronously; wait so bootstrap doesn't race it with errno 5.
    for ((i = 0; i < 50; i++)); do
      launchctl print "gui/$UID/$watcher_label" >/dev/null 2>&1 || break
      sleep 0.2
    done
    launchctl bootstrap "gui/$UID" "$watcher_plist"
    echo "Installed $watcher_label: $simslim_bin watch${watch_args[*]+ ${watch_args[*]}}, logging to $log"
    ;;
  uninstall-watcher)
    launchctl bootout "gui/$UID/$watcher_label" 2>/dev/null || true
    rm -f "$watcher_plist"
    echo "Removed $watcher_label"
    ;;
  *)
    sed -n '2,/^set -euo/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//' >&2
    exit 64
    ;;
esac
