#!/bin/bash
# Proves the sim.sh E2E slot cap, CI reservation, worker scaling, and resource gate, the reap and prune rules, simslim wiring, and simulator leases
# against the real scripts, in a throwaway BABYLOG_STATE_DIR. Boots and shuts down only this worktree's own simulator,
# babylog-<worktree folder>; the clone, gate, and simslim checks run against a fake xcrun, ps, sysctl, df, and simslim.
# Takes about a minute.
#   scripts/sim-selftest.sh [--no-device]
set -euo pipefail
cd "$(dirname "$0")/.."

no_device=""
case "${1:-}" in
  "") ;;
  --no-device) no_device=1 ;;
  *) echo "Usage: scripts/sim-selftest.sh [--no-device]" >&2; exit 64 ;;
esac

BABYLOG_STATE_DIR=$(mktemp -d)
unset GITHUB_ACTIONS GITHUB_RUN_ID GITHUB_EVENT_NAME GITHUB_WORKFLOW BABYLOG_STAGE GITHUB_STEP_SUMMARY \
  BABYLOG_E2E_PRIORITY BABYLOG_CI_SLOTS BABYLOG_SIM_BUDGET \
  BABYLOG_WORKER_WAIT_SECONDS BABYLOG_STARVATION_SECONDS
export BABYLOG_STATE_DIR BABYLOG_E2E_SLOTS=2 BABYLOG_CI_SLOTS=0 BABYLOG_REAP_ONLY=none
# The slot checks must not depend on this Mac's real memory and disk, and the lease checks must not slim a simulator.
export BABYLOG_MAX_COMPRESSED_PCT=0 BABYLOG_MIN_FREE_GB=0 BABYLOG_SIM_SLIM=0
slots="$BABYLOG_STATE_DIR/e2e-slots"
# Job control puts each background job in its own process group, so killing the group also kills what it started.
set -m
groups=()
spawn() {
  "$@" &
  groups+=($!)
}
alive_groups() { ((${#groups[@]})) && pgrep -g "$(IFS=,; echo "${groups[*]}")"; }
cleanup() {
  for group in "${groups[@]}"; do kill -9 -- "-$group" 2>/dev/null || true; done
  wait 2>/dev/null || true
  rm -rf "$BABYLOG_STATE_DIR"
}
trap cleanup EXIT

check() {
  if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1" && exit 1; fi
}
booted() { xcrun simctl list devices -j | jq -e --arg id "$id" '.devices[][] | select(.udid == $id and .state == "Booted")' >/dev/null; }
held() { ! /usr/bin/perl -MFcntl=:flock -e 'open(my $f, ">>", $ARGV[0]) or die; exit(flock($f, LOCK_EX|LOCK_NB) ? 0 : 1)' "$slots/$1.lock"; }
reap() { scripts/sim.sh reap; }
# Runs a command, killing it if it outlives the given seconds. The alarm survives exec.
within() { /usr/bin/perl -e 'alarm shift; exec @ARGV or die' "$@"; }

echo "E2E slots"
out="$BABYLOG_STATE_DIR/slots.log"
for run in 1 2 3; do
  spawn scripts/sim.sh with-e2e-slot bash -c "echo start $run \$(date +%s); sleep 5; echo end $run \$(date +%s)" >>"$out" 2>&1
  sleep 0.5
done
wait
time_of() { awk -v what="$1 $2" '$1 " " $2 == what { print $3 }' "$out"; }
check "the third run waits, saying who holds the slots" "grep -q 'E2E: waiting for one of 2 slots, held by $PWD $PWD' '$out'"
check "the third run starts after one of the first two ends" \
  "(( $(time_of start 3) >= $(time_of end 1) || $(time_of start 3) >= $(time_of end 2) ))"
check "every slot is free after the runs" "! held 1 && ! held 2"
check "the command's exit status passes through" "scripts/sim.sh with-e2e-slot sh -c 'exit 7'; [ \$? = 7 ]"

ln -s "1|old|$PWD" "$slots/1"
check "a slot symlink from the old design changes nothing" "scripts/sim.sh with-e2e-slot true"

export BABYLOG_E2E_SLOTS=1 BABYLOG_E2E_POLL_SECONDS=0.2
spawn scripts/sim.sh with-e2e-slot bash -c 'sleep 600 & exit 0'
run=$!
wait "$run"
check "a helper the command leaves running doesn't hold the slot" \
  "pgrep -g $run sleep >/dev/null && within 5 scripts/sim.sh with-e2e-slot true"
pkill -g "$run" sleep

spawn scripts/sim.sh with-e2e-slot sleep 600
wrapper=$!
sleep 1
kill -9 "$wrapper"
wait "$wrapper" 2>/dev/null || true
spawn scripts/sim.sh with-e2e-slot touch "$BABYLOG_STATE_DIR/claimed" 2>"$BABYLOG_STATE_DIR/claimer.log"
sleep 1
check "kill -9 of a run's wrapper keeps its slot busy while its child lives" \
  "[ ! -e '$BABYLOG_STATE_DIR/claimed' ] && grep -q 'held by $PWD' '$BABYLOG_STATE_DIR/claimer.log'"
pkill -g "$wrapper" sleep
sleep 1
check "the next claimer gets the slot once the child exits" "[ -e '$BABYLOG_STATE_DIR/claimed' ]"

for signal in TERM INT; do
  spawn scripts/sim.sh with-e2e-slot sleep 600
  wrapper=$!
  sleep 1
  kill -s "$signal" "$wrapper"
  sleep 1
  check "SIG$signal to the wrapper stops its command and frees the slot" \
    "! pgrep -g $wrapper sleep >/dev/null && within 5 scripts/sim.sh with-e2e-slot true"
  check "the wrapper then dies of SIG$signal, so its caller stops too" \
    "wait $wrapper 2>/dev/null; [ \$? = $((128 + $(kill -l "$signal"))) ]"
done
export BABYLOG_E2E_SLOTS=2
unset BABYLOG_E2E_POLL_SECONDS

runs="$BABYLOG_STATE_DIR/runs.log"
for run in $(seq 20); do
  spawn env BABYLOG_E2E_SLOTS=1 BABYLOG_E2E_POLL_SECONDS=0.5 scripts/sim.sh with-e2e-slot \
    bash -c "mkdir '$BABYLOG_STATE_DIR/running' || echo overlap; sleep 0.2; rmdir '$BABYLOG_STATE_DIR/running'; echo ran" >>"$runs" 2>/dev/null
done
wait
check "20 claimers of 1 slot run one at a time" "[ \$(grep -c ran '$runs') = 20 ] && ! grep -q overlap '$runs'"

gate="$BABYLOG_STATE_DIR/gates"
mkdir -p "$gate"
wait_for_log() {
  local pattern=$1 file=$2 deadline=$(($(date +%s) + ${3:-8}))
  while ! grep -qs "$pattern" "$file"; do
    (( $(date +%s) < deadline )) || { echo "Timed out waiting for '$pattern' in $file" >&2; cat "$file" >&2 2>/dev/null || true; return 1; }
    sleep 0.05
  done
}
ci_line() { awk -v what="$1" '$0 == what { print NR; exit }' "$2"; }
# Runs <sim.sh with-e2e-slot ...> (after any env assignments) on 2 slots. The command logs
# <name>_slot_<id>_workers_<n> to <log> and holds its slot until $gate/release_<name> exists.
held_run() {
  local name=$1 log=$2
  shift 2
  spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=0 "$@" bash -c \
    "echo ${name}_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$log'
     while [ ! -e '$gate/release_$name' ]; do sleep 0.05; done
     echo ${name}_end >>'$log'" 2>>"$log"
}
release() { for name in "$@"; do touch "$gate/release_$name"; done; wait; }
meta_workers() { awk -F'|' '{ print $5 }' "$slots/$1.meta"; }

echo "Dynamic CI sharing (default, BABYLOG_CI_SLOTS unset)"
unset BABYLOG_CI_SLOTS
ci_out="$BABYLOG_STATE_DIR/ci-slots.log"
spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.2 scripts/sim.sh with-e2e-slot bash -c "echo idle1_start >>'$ci_out'; sleep 2; echo idle1_end >>'$ci_out'" 2>>"$ci_out"
sleep 0.3
spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.2 scripts/sim.sh with-e2e-slot bash -c "echo idle2_start >>'$ci_out'; sleep 0.5; echo idle2_end >>'$ci_out'" 2>>"$ci_out"
wait
check "when CI is idle, two local runs use both slots concurrently" \
  "(( $(ci_line idle2_start "$ci_out") < $(ci_line idle1_end "$ci_out") ))"

# Local A (slot 1) and Local B (slot 2) fill both slots; CI waits, then Local C queues.
# When A exits, CI must get slot 1 ahead of C; when B exits, C must immediately get slot 2 while CI is still running.
ci_out2="$BABYLOG_STATE_DIR/ci-slots-order.log"
spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 scripts/sim.sh with-e2e-slot \
  bash -c "echo A_start_slot_\$BABYLOG_SLOT_ID >>'$ci_out2'; while [ ! -e '$gate/release_A' ]; do sleep 0.05; done; echo A_end >>'$ci_out2'" 2>>"$ci_out2"
wait_for_log A_start_slot_1 "$ci_out2"
spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 scripts/sim.sh with-e2e-slot \
  bash -c "echo B_start_slot_\$BABYLOG_SLOT_ID >>'$ci_out2'; while [ ! -e '$gate/release_B' ]; do sleep 0.05; done; echo B_end >>'$ci_out2'" 2>>"$ci_out2"
wait_for_log B_start_slot_2 "$ci_out2"
spawn env TZ=UTC GITHUB_ACTIONS=true BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 scripts/sim.sh with-e2e-slot \
  bash -c "echo CI_start_slot_\$BABYLOG_SLOT_ID >>'$ci_out2'; while [ ! -e '$gate/release_CI' ]; do sleep 0.05; done; echo CI_end >>'$ci_out2'" 2>>"$ci_out2"
wait_for_log 'waiting for one of 2 slots' "$ci_out2"
slot_status=$(BABYLOG_E2E_SLOTS=2 scripts/sim.sh slots)
check "sim.sh slots lists busy slots and waiting CI" \
  "grep -q 'slot 1: local, 1 worker(s)' <<<\"\$slot_status\" && grep -q 'slot 2: local, 1 worker(s)' <<<\"\$slot_status\" && grep -q 'ci waiting:' <<<\"\$slot_status\""
spawn env TZ=America/New_York BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 scripts/sim.sh with-e2e-slot \
  bash -c "echo C_start_slot_\$BABYLOG_SLOT_ID >>'$ci_out2'; echo C_end >>'$ci_out2'" 2>>"$ci_out2"
wait_for_log 'waiting for CI to claim a slot' "$ci_out2"
touch "$gate/release_A"
wait_for_log CI_start_slot_1 "$ci_out2"
touch "$gate/release_B"
wait_for_log C_start_slot_2 "$ci_out2"
touch "$gate/release_CI"
wait
check "waiting CI gets the next freed slot ahead of queued local runs" \
  "(( $(ci_line CI_start_slot_1 "$ci_out2") < $(ci_line C_start_slot_2 "$ci_out2") ))"
check "while CI holds slot 1, a local run uses free slot 2 immediately" \
  "(( $(ci_line C_start_slot_2 "$ci_out2") < $(ci_line CI_end "$ci_out2") ))"

# Between consecutive CI steps (e.g. test.sh -> e2e-test.sh), the grace window keeps 1 slot reserved for CI while 1 local holds the other.
ci_out3="$BABYLOG_STATE_DIR/ci-slots-grace.log"
spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 scripts/sim.sh with-e2e-slot \
  bash -c "echo L1_start_slot_\$BABYLOG_SLOT_ID >>'$ci_out3'; while [ ! -e '$gate/release_L1' ]; do sleep 0.05; done; echo L1_end >>'$ci_out3'" 2>>"$ci_out3"
wait_for_log L1_start_slot_1 "$ci_out3"
spawn env GITHUB_ACTIONS=true BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=3 scripts/sim.sh with-e2e-slot \
  bash -c "echo CI1_start_slot_\$BABYLOG_SLOT_ID >>'$ci_out3'; sleep 0.5; echo CI1_end >>'$ci_out3'" 2>>"$ci_out3"
wait_for_log CI1_start_slot_2 "$ci_out3"
spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 scripts/sim.sh with-e2e-slot \
  bash -c "echo L2_start_slot_\$BABYLOG_SLOT_ID >>'$ci_out3'; echo L2_end >>'$ci_out3'" 2>>"$ci_out3"
wait_for_log CI1_end "$ci_out3"
sleep 0.4
spawn env GITHUB_ACTIONS=true BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=1 scripts/sim.sh with-e2e-slot \
  bash -c "echo CI2_start_slot_\$BABYLOG_SLOT_ID >>'$ci_out3'; sleep 0.3; echo CI2_end >>'$ci_out3'" 2>>"$ci_out3"
wait_for_log CI2_end "$ci_out3"
wait_for_log L2_start_slot_2 "$ci_out3"
touch "$gate/release_L1"
wait
check "CI grace window keeps a slot between back-to-back CI steps, then yields after expiry" \
  "(( $(ci_line CI2_start_slot_2 "$ci_out3") < $(ci_line L2_start_slot_2 "$ci_out3") ))"

# 1-slot CI grace holds slot 1 for CI's next step, then yields after expiry.
ci_out4="$BABYLOG_STATE_DIR/ci-slots-1slot.log"
spawn env GITHUB_ACTIONS=true BABYLOG_E2E_SLOTS=1 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=2 scripts/sim.sh with-e2e-slot \
  bash -c "echo CI1_start >>'$ci_out4'; sleep 0.3; echo CI1_end >>'$ci_out4'" 2>>"$ci_out4"
wait_for_log CI1_start "$ci_out4"
spawn env BABYLOG_E2E_SLOTS=1 BABYLOG_E2E_POLL_SECONDS=0.1 scripts/sim.sh with-e2e-slot \
  bash -c "echo L1_start >>'$ci_out4'; echo L1_end >>'$ci_out4'" 2>>"$ci_out4"
wait_for_log CI1_end "$ci_out4"
sleep 0.4
spawn env GITHUB_ACTIONS=true BABYLOG_E2E_SLOTS=1 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=1 scripts/sim.sh with-e2e-slot \
  bash -c "echo CI2_start >>'$ci_out4'; sleep 0.2; echo CI2_end >>'$ci_out4'" 2>>"$ci_out4"
wait_for_log L1_end "$ci_out4"
wait
check "1-slot CI grace holds slot 1 between CI steps, then yields after expiry" \
  "(( $(ci_line CI2_start "$ci_out4") < $(ci_line L1_start "$ci_out4") ))"

# When CI 1 holds slot 2 and CI 2 finishes step 1 on slot 1 with grace, a local run must not steal slot 1.
ci_out5="$BABYLOG_STATE_DIR/ci-slots-two-ci-grace.log"
held_run GCI1 "$ci_out5" GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot
wait_for_log GCI1_slot_2 "$ci_out5"
spawn env GITHUB_ACTIONS=true BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=3 scripts/sim.sh with-e2e-slot \
  bash -c "echo GCI2_s1_slot_\$BABYLOG_SLOT_ID >>'$ci_out5'; sleep 0.2; echo GCI2_s1_end >>'$ci_out5'" 2>>"$ci_out5"
wait_for_log GCI2_s1_end "$ci_out5"
spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 scripts/sim.sh with-e2e-slot \
  bash -c "echo GLOCAL_slot_\$BABYLOG_SLOT_ID >>'$ci_out5'; echo GLOCAL_end >>'$ci_out5'" 2>>"$ci_out5"
sleep 0.4
spawn env GITHUB_ACTIONS=true BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=1 scripts/sim.sh with-e2e-slot \
  bash -c "echo GCI2_s2_slot_\$BABYLOG_SLOT_ID >>'$ci_out5'; sleep 0.2; echo GCI2_s2_end >>'$ci_out5'" 2>>"$ci_out5"
wait_for_log GLOCAL_end "$ci_out5"
release GCI1
check "CI grace keeps slot 1 free for CI 2 even while CI 1 holds slot 2" \
  "(( $(ci_line GCI2_s2_slot_1 "$ci_out5") < $(ci_line GLOCAL_slot_1 "$ci_out5") ))"

echo "Static CI reservation (BABYLOG_CI_SLOTS=1)"
res="$BABYLOG_STATE_DIR/reserved.log"
held_run RA "$res" BABYLOG_CI_SLOTS=1 scripts/sim.sh with-e2e-slot
wait_for_log RA_slot_1 "$res"
held_run RB "$res" BABYLOG_CI_SLOTS=1 scripts/sim.sh with-e2e-slot
wait_for_log 'waiting for one of 1 local slot(s) (1 reserved for CI)' "$res"
check "with BABYLOG_CI_SLOTS=1, a second local run waits for the reserved slot" "! grep -q RB_slot '$res'"
held_run RCI "$res" BABYLOG_CI_SLOTS=1 GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot
wait_for_log RCI_slot_2 "$res" 2
check "with BABYLOG_CI_SLOTS=1, CI claims slot 2 at once" "! grep -q 'waiting for CI\|waiting for one of 2' '$res'"
release RA RB RCI

echo "Worker scaling (BABYLOG_SIM_BUDGET 6, CI up to 5, local up to 2)"
workers_of() {
  env BABYLOG_E2E_SLOTS=2 BABYLOG_CI_GRACE_SECONDS=0 "$@" sh -c 'echo "$BABYLOG_SLOT_WORKERS"'
}
check "a solo CI run gets its cap: 4 of max 4" \
  "[ \$(workers_of GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot --workers auto --max-workers 4) = 4 ]"
check "a solo CI run gets its cap: 5 of max 5" \
  "[ \$(workers_of GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot --workers auto --max-workers 5) = 5 ]"
check "a solo local run gets 2" \
  "[ \$(workers_of scripts/sim.sh with-e2e-slot --workers auto --max-workers 2) = 2 ]"
check "a run without --workers gets 1" "[ \$(workers_of scripts/sim.sh with-e2e-slot) = 1 ]"
check "--workers N passes N through" "[ \$(workers_of scripts/sim.sh with-e2e-slot --workers 3) = 3 ]"
check "-- ends the options" "[ \$(workers_of scripts/sim.sh with-e2e-slot --workers 2 -- sh -c 'echo \$BABYLOG_SLOT_WORKERS') = 2 ]"
check "a bad --workers value is a usage error" "scripts/sim.sh with-e2e-slot --workers lots true 2>/dev/null; [ \$? = 64 ]"
check "--workers 0 is a usage error" "scripts/sim.sh with-e2e-slot --workers 0 true 2>/dev/null; [ \$? = 64 ]"

wk="$BABYLOG_STATE_DIR/workers.log"
held_run LA "$wk" scripts/sim.sh with-e2e-slot --workers auto --max-workers 2
wait_for_log LA_slot_1_workers_2 "$wk"
held_run LB "$wk" scripts/sim.sh with-e2e-slot --workers auto --max-workers 2
wait_for_log LB_slot_2_workers_2 "$wk"
check "when CI is idle, two local runs each get 2 workers" "grep -q LB_slot_2_workers_2 '$wk'"
release LA LB

held_run L2 "$wk" scripts/sim.sh with-e2e-slot --workers auto --max-workers 2
wait_for_log L2_slot_1_workers_2 "$wk"
held_run C4 "$wk" GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot --workers auto --max-workers 5
wait_for_log C4_slot_2_workers_4 "$wk"
scripts/sim.sh slots >/dev/null
check "CI arriving while a local run holds 2 gets 4 on slot 2" "grep -q C4_slot_2_workers_4 '$wk'"
check "the slot meta records each run's workers" "[ \$(meta_workers 1) = 2 ] && [ \$(meta_workers 2) = 4 ]"
release L2 C4

for ci in 5 4; do
  held_run "CI$ci" "$wk" GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot --workers auto --max-workers "$ci"
  wait_for_log "CI${ci}_slot_2_workers_$ci" "$wk"
  held_run "L$ci" "$wk" scripts/sim.sh with-e2e-slot --workers auto --max-workers 4
  wait_for_log "L${ci}_slot_1" "$wk"
  check "a local run arriving while CI holds $ci gets $((6 - ci))" "grep -q L${ci}_slot_1_workers_$((6 - ci)) '$wk'"
  release "CI$ci" "L$ci"
done

for ci in 4 5; do
  held_run "First$ci" "$wk" GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot --workers auto --max-workers "$ci"
  wait_for_log "First${ci}_slot_2_workers_$ci" "$wk"
  held_run "Second$ci" "$wk" GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot --workers auto --max-workers 5
  wait_for_log "Second${ci}_slot_1" "$wk"
  check "a second CI run arriving while the first holds $ci gets $((6 - ci))" "grep -q Second${ci}_slot_1_workers_$((6 - ci)) '$wk'"
  release "First$ci" "Second$ci"
done

held_run Fixed "$wk" scripts/sim.sh with-e2e-slot
wait_for_log Fixed_slot_1_workers_1 "$wk"
scripts/sim.sh slots >/dev/null
check "a run without --workers records weight 1" "[ \$(meta_workers 1) = 1 ]"
release Fixed
held_run Capped "$wk" GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot --workers auto --max-workers 3
wait_for_log Capped_slot_2_workers_3 "$wk"
scripts/sim.sh slots >/dev/null
check "--max-workers caps the recorded weight" "[ \$(meta_workers 2) = 3 ]"
release Capped
held_run Old "$wk" scripts/sim.sh with-e2e-slot --workers 3
wait_for_log Old_slot_1_workers_3 "$wk"
scripts/sim.sh slots >/dev/null
cut -d'|' -f1-4 "$slots/1.meta" >"$slots/1.meta.old" && mv "$slots/1.meta.old" "$slots/1.meta"
check "a 4-field meta from before workers counts as 1 worker" \
  "[ \$(workers_of GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot --workers auto --max-workers 5) = 5 ]"
release Old
export BABYLOG_CI_SLOTS=0

echo "Priority tiers, deferral, cancellation, and starvation prevention (#398)"
check "an invalid BABYLOG_E2E_PRIORITY is a usage error" \
  "BABYLOG_E2E_PRIORITY=bogus scripts/sim.sh with-e2e-slot true 2>/dev/null; [ \$? = 64 ]"

wait_for_waiters() {
  local expected=$1 deadline=$(($(date +%s) + 8)) count
  while :; do
    count=$(find "$slots" -maxdepth 1 -name 'demand.*' | wc -l | tr -d ' ')
    ((count >= expected)) && return 0
    (( $(date +%s) < deadline )) || { echo "Timed out waiting for $expected demand files (saw $count)" >&2; scripts/sim.sh slots >&2; return 1; }
    sleep 0.05
  done
}

# Priority queue order under full contention: pr-fast > pr > ci (Nightly) > local > local-heavy > background.
prio_log="$BABYLOG_STATE_DIR/priority-order.log"
held_run PA "$prio_log" scripts/sim.sh with-e2e-slot
wait_for_log PA_slot_1 "$prio_log"
held_run PB "$prio_log" scripts/sim.sh with-e2e-slot
wait_for_log PB_slot_2 "$prio_log"
spawn env GITHUB_ACTIONS=true GITHUB_WORKFLOW="Post-merge UI checks" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=0 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 bash -c "echo BG_start >>'$prio_log'; echo BG_end >>'$prio_log'" 2>>"$prio_log"
spawn env BABYLOG_STAGE="E2E" BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_WORKER_WAIT_SECONDS=0 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 bash -c "echo LH_start >>'$prio_log'; echo LH_end >>'$prio_log'" 2>>"$prio_log"
spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 \
  scripts/sim.sh with-e2e-slot bash -c "echo LF_start >>'$prio_log'; echo LF_end >>'$prio_log'" 2>>"$prio_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=workflow_dispatch GITHUB_WORKFLOW="Nightly TestFlight" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=0 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 bash -c "echo NIGHTLY_start >>'$prio_log'; while [ ! -e '$gate/release_NIGHTLY' ]; do sleep 0.05; done; echo NIGHTLY_end >>'$prio_log'" 2>>"$prio_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=0 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 bash -c "echo PRE2E_start >>'$prio_log'; while [ ! -e '$gate/release_PRE2E' ]; do sleep 0.05; done; echo PRE2E_end >>'$prio_log'" 2>>"$prio_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="Dev build" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 \
  scripts/sim.sh with-e2e-slot bash -c "echo PRFAST_start >>'$prio_log'; while [ ! -e '$gate/release_PRFAST' ]; do sleep 0.05; done; echo PRFAST_end >>'$prio_log'" 2>>"$prio_log"
wait_for_waiters 6
prio_slots=$(BABYLOG_E2E_SLOTS=2 scripts/sim.sh slots)
check "sim.sh slots reports queued priority tiers" \
  "grep -q 'pr-fast' <<<'$prio_slots' && grep -q 'background' <<<'$prio_slots' && grep -q 'local-heavy' <<<'$prio_slots'"
touch "$gate/release_PA"
wait_for_log PRFAST_start "$prio_log"
touch "$gate/release_PB"
wait_for_log PRE2E_start "$prio_log"
touch "$gate/release_PRFAST"
wait_for_log NIGHTLY_start "$prio_log"
touch "$gate/release_PRE2E"
wait_for_log LF_start "$prio_log"
touch "$gate/release_NIGHTLY"
wait_for_log LH_start "$prio_log"
wait_for_log BG_start "$prio_log"
wait
check "queued tiers claim slots in priority order: pr-fast > pr > Nightly > local > local-heavy > background" \
  "(( $(ci_line PRFAST_start "$prio_log") < $(ci_line PRE2E_start "$prio_log") && $(ci_line PRE2E_start "$prio_log") < $(ci_line NIGHTLY_start "$prio_log") && $(ci_line NIGHTLY_start "$prio_log") < $(ci_line LF_start "$prio_log") && $(ci_line LF_start "$prio_log") < $(ci_line LH_start "$prio_log") && $(ci_line LH_start "$prio_log") < $(ci_line BG_start "$prio_log") ))"

# While a PR check runs on slot 2, new expensive local and advisory background jobs defer, while a short local build can use slot 1.
defer_log="$BABYLOG_STATE_DIR/defer.log"
held_run PRRUN "$defer_log" GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4
wait_for_log PRRUN_slot_2_workers_4 "$defer_log"
check "slot meta stays 5 fields for compatibility with older worktrees" "[ \$(awk -F'|' '{ print NF }' '$slots/2.meta') = 5 ]"
spawn env BABYLOG_STAGE="E2E" BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_WORKER_WAIT_SECONDS=0 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 bash -c "echo LHEAVY_start >>'$defer_log'; echo LHEAVY_end >>'$defer_log'" 2>>"$defer_log"
wait_for_log 'deferring local-heavy run while PR check runs' "$defer_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="PR Snapshots" BABYLOG_STAGE="Snapshots" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_WORKER_WAIT_SECONDS=0 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 2 bash -c "echo PRSNAP_start >>'$defer_log'; echo PRSNAP_end >>'$defer_log'" 2>>"$defer_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=schedule GITHUB_WORKFLOW="Extended UI checks" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_WORKER_WAIT_SECONDS=0 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 5 bash -c "echo EXT_start >>'$defer_log'; echo EXT_end >>'$defer_log'" 2>>"$defer_log"
spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 \
  scripts/sim.sh with-e2e-slot bash -c "echo SHORTLOC_slot_\$BABYLOG_SLOT_ID >>'$defer_log'" 2>>"$defer_log"
wait_for_log SHORTLOC_slot_1 "$defer_log"
check "while a PR check runs, a short local build uses slot 1 while expensive local, PR Snapshots, and Extended defer" \
  "! grep -qE '^(LHEAVY|PRSNAP|EXT)_start$' '$defer_log'"
release PRRUN
wait_for_log LHEAVY_end "$defer_log"
wait_for_log PRSNAP_end "$defer_log"
wait_for_log EXT_end "$defer_log"
wait
check "deferred local-heavy and advisory jobs start once PR finishes" \
  "(( $(ci_line PRRUN_end "$defer_log") < $(ci_line LHEAVY_start "$defer_log") && $(ci_line PRRUN_end "$defer_log") < $(ci_line PRSNAP_start "$defer_log") && $(ci_line PRRUN_end "$defer_log") < $(ci_line EXT_start "$defer_log") ))"

# Background workflows get full CI capacity and clean slot 2 when idle, and never preempt or get preempted once running.
bg_idle_log="$BABYLOG_STATE_DIR/bg-idle.log"
held_run BGIDLE "$bg_idle_log" GITHUB_ACTIONS=true GITHUB_WORKFLOW="Post-merge UI checks" BABYLOG_STAGE="E2E" \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 5
wait_for_log BGIDLE_slot_2_workers_5 "$bg_idle_log"
check "Post-merge UI checks uses slot 2 with 5 workers when CI is idle" "grep -q BGIDLE_slot_2_workers_5 '$bg_idle_log'"
held_run PRCONC "$bg_idle_log" GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="Dev build" \
  scripts/sim.sh with-e2e-slot
wait_for_log PRCONC_slot_1_workers_1 "$bg_idle_log"
check "arriving PR does not preempt a running background job and takes the free slot" \
  "! grep -q BGIDLE_end '$bg_idle_log' && grep -q PRCONC_slot_1_workers_1 '$bg_idle_log'"
release BGIDLE PRCONC

# Consecutive PR steps (pr-fast BabylogAppTests -> pr E2E) do not block each other on PR grace, while blocking Nightly and local.
pr_grace_log="$BABYLOG_STATE_DIR/pr-grace.log"
held_run LHOLD "$pr_grace_log" scripts/sim.sh with-e2e-slot
wait_for_log LHOLD_slot_1 "$pr_grace_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="BabylogAppTests" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=3 \
  scripts/sim.sh with-e2e-slot bash -c "echo PRAPP_slot_\$BABYLOG_SLOT_ID >>'$pr_grace_log'; sleep 0.2; echo PRAPP_end >>'$pr_grace_log'" 2>>"$pr_grace_log"
wait_for_log PRAPP_end "$pr_grace_log"
check "ci-grace file stays a bare integer timestamp for older worktrees" "[[ \$(cat '$slots/ci-grace') =~ ^[0-9]+$ ]]"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=workflow_dispatch GITHUB_WORKFLOW="Nightly TestFlight" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 \
  scripts/sim.sh with-e2e-slot bash -c "echo NGRACE_slot_\$BABYLOG_SLOT_ID >>'$pr_grace_log'" 2>>"$pr_grace_log"
wait_for_log 'waiting for CI grace window' "$pr_grace_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=0 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 bash -c "echo PRE2E_grace_slot_\$BABYLOG_SLOT_ID >>'$pr_grace_log'" 2>>"$pr_grace_log"
wait_for_log PRE2E_grace_slot_2 "$pr_grace_log"
wait_for_log NGRACE_slot_2 "$pr_grace_log"
release LHOLD
check "PR grace holds slot 2 for the PR's E2E step ahead of Nightly, without self-blocking" \
  "(( $(ci_line PRE2E_grace_slot_2 "$pr_grace_log") < $(ci_line NGRACE_slot_2 "$pr_grace_log") ))"

gap_log="$BABYLOG_STATE_DIR/step-gap.log"
env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request BABYLOG_CI_GRACE_SECONDS=30 scripts/sim.sh with-e2e-slot true
held_run POST "$gap_log" GITHUB_ACTIONS=true GITHUB_WORKFLOW="Post-merge UI checks" \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 5
wait_for_log 'waiting for CI grace window' "$gap_log"
check "a short local build can use a spare slot between PR steps" "within 8 scripts/sim.sh with-e2e-slot true"
check "post-merge work cannot take five workers between a PR build and its UI tests" \
  "[ $(workers_of GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request BABYLOG_WORKER_WAIT_SECONDS=0 scripts/sim.sh with-e2e-slot --workers auto --max-workers 4) = 4 ]"
rm -f "$slots/ci-grace" "$slots/ci-grace.rank"
release POST

# Cancellation and stale demand cleanup: SIGTERM removes demand files immediately without waiting for poll; dead-PID demand is cleaned up.
cancel_log="$BABYLOG_STATE_DIR/cancel-wait.log"
held_run CA "$cancel_log" scripts/sim.sh with-e2e-slot
wait_for_log CA_slot_1 "$cancel_log"
held_run CB "$cancel_log" scripts/sim.sh with-e2e-slot
wait_for_log CB_slot_2 "$cancel_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=30 \
  scripts/sim.sh with-e2e-slot true 2>>"$cancel_log"
waiter=$!
wait_for_log 'waiting for one of 2 slots' "$cancel_log"
t0=$(date +%s)
kill -TERM "$waiter"
cancel_status=0
wait "$waiter" 2>/dev/null || cancel_status=$?
t1=$(date +%s)
check "SIGTERM while waiting exits promptly with 143 and removes demand files" \
  "[ '$cancel_status' = 143 ] && (( $t1 - $t0 < 5 )) && ! ls '$slots'/demand.* '$slots'/ci-demand.* >/dev/null 2>&1"
echo "999999|Thu Jan  1 00:00:00 1970|pr-fast|50|0|1|$PWD" >"$slots/demand.999999"
echo "999999|Thu Jan  1 00:00:00 1970|$PWD" >"$slots/ci-demand.999999"
release CA CB
check "stale dead-PID demand files are cleaned up and do not block new runs" \
  "within 5 scripts/sim.sh with-e2e-slot true && [ ! -e '$slots/demand.999999' ] && [ ! -e '$slots/ci-demand.999999' ]"

# A timed-out runner can exit without sending a signal to a grandchild that owns the lock.
ln -s /bin/bash "$BABYLOG_STATE_DIR/Runner.Worker"
spawn env GITHUB_ACTIONS=true GITHUB_RUN_ID=fixture BABYLOG_CI_GRACE_SECONDS=0 "$BABYLOG_STATE_DIR/Runner.Worker" -c '
  scripts/sim.sh with-e2e-slot bash -c "touch \"\$BABYLOG_STATE_DIR/claimed-by-runner\"; exec sleep 30" &
  echo $! >"$BABYLOG_STATE_DIR/runner-wrapper"
  for _ in {1..100}; do
    if test -e "$BABYLOG_STATE_DIR/claimed-by-runner"; then exit 0; fi
    sleep 0.05
  done
  exit 1
'
wait "$!"
wrapper=$(cat "$BABYLOG_STATE_DIR/runner-wrapper")
for _ in {1..50}; do
  kill -0 "$wrapper" 2>/dev/null || break
  sleep 0.1
done
check "runner exit releases an abandoned CI slot" "! kill -0 '$wrapper' 2>/dev/null && ! held 2"

# Force the guard to initialize after a fast step exits. The runner cannot finish until both pipes close.
cat >"$BABYLOG_STATE_DIR/python3" <<'EOF'
#!/bin/bash
echo $$ >"$BABYLOG_STATE_DIR/guard-pid"
while [ ! -e "$BABYLOG_STATE_DIR/drained" ]; do sleep 0.05; done
exec "$REAL_PYTHON" "$@"
EOF
chmod +x "$BABYLOG_STATE_DIR/python3"
spawn env GITHUB_ACTIONS=true GITHUB_RUN_ID=fixture BABYLOG_CI_GRACE_SECONDS=0 \
  REAL_PYTHON="$(command -v python3)" PATH="$BABYLOG_STATE_DIR:$PATH" "$BABYLOG_STATE_DIR/Runner.Worker" -c '
  set -eo pipefail
  scripts/sim.sh with-e2e-slot true 2>&1 | cat >/dev/null
  touch "$BABYLOG_STATE_DIR/drained"
  while [ ! -e "$BABYLOG_STATE_DIR/finish" ]; do sleep 0.05; done
'
runner=$!
wait_for_log '[0-9]' "$BABYLOG_STATE_DIR/guard-pid"
guard=$(cat "$BABYLOG_STATE_DIR/guard-pid")
for _ in {1..100}; do
  kill -0 "$guard" 2>/dev/null || break
  sleep 0.05
done
check "a late guard exits without holding the runner pipes open" "[ -e '$BABYLOG_STATE_DIR/drained' ] && ! kill -0 '$guard' 2>/dev/null"
touch "$BABYLOG_STATE_DIR/finish"
wait "$runner"

# Background runs set no CI grace window.
rm -f "$slots/ci-grace" "$slots/ci-grace.rank"
env GITHUB_ACTIONS=true GITHUB_WORKFLOW="Extended UI checks" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_CI_GRACE_SECONDS=30 scripts/sim.sh with-e2e-slot true
check "background workflows do not write a CI grace window" "[ ! -e '$slots/ci-grace' ]"

# Legacy ci-demand.<pid> from an older worktree (no demand.<pid>) still makes local runs yield.
leg_log="$BABYLOG_STATE_DIR/legacy-demand.log"
sleep 60 &
leg_pid=$!
groups+=("$leg_pid")
echo "$leg_pid|$(LC_ALL=C TZ=UTC ps -o lstart= -p "$leg_pid" | xargs)|$PWD" >"$slots/ci-demand.$leg_pid"
spawn env BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 \
  scripts/sim.sh with-e2e-slot bash -c "echo LEG_ran >>'$leg_log'" 2>>"$leg_log"
wait_for_log 'waiting for CI to claim a slot' "$leg_log"
check "a legacy ci-demand file from an older worktree still makes local yield" "! grep -q LEG_ran '$leg_log'"
kill -9 "$leg_pid" 2>/dev/null || true
wait "$leg_pid" 2>/dev/null || true
wait_for_log LEG_ran "$leg_log"
wait
check "local runs as soon as the legacy ci-demand process exits" "[ ! -e '$slots/ci-demand.$leg_pid' ]"

# Eventual service: starvation cap promotes a deferred background run even while a PR stays active.
starve_log="$BABYLOG_STATE_DIR/starve.log"
held_run PRLONG "$starve_log" GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="Dev build" \
  scripts/sim.sh with-e2e-slot
wait_for_log PRLONG_slot_2_workers_1 "$starve_log"
spawn env GITHUB_ACTIONS=true GITHUB_WORKFLOW="Extended UI checks" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_STARVATION_SECONDS=1 BABYLOG_WORKER_WAIT_SECONDS=0 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 5 \
  bash -c "echo PROMO_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$starve_log'" 2>>"$starve_log"
wait_for_log 'deferring background run while CI runs' "$starve_log"
wait_for_log PROMO_slot_1_workers_2 "$starve_log"
wait_for_log 'promoted after starvation cap' "$starve_log"
check "starvation cap promotes a deferred background run and caps its shared workers to 2" \
  "grep -q 'promoted after starvation cap' '$starve_log' && grep -q PROMO_slot_1_workers_2 '$starve_log'"
release PRLONG

echo "Bounded worker wait when 1 worker remains (#399)"
# 1. Idle start: large PR suite claims full workers immediately with zero wait.
idle_w_log="$BABYLOG_STATE_DIR/worker-idle.log"
idle_summary="$BABYLOG_STATE_DIR/worker-idle-summary.md"
env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  GITHUB_STEP_SUMMARY="$idle_summary" BABYLOG_E2E_SLOTS=2 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=5 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 \
  bash -c "echo IDLE_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$idle_w_log'" 2>>"$idle_w_log"
check "idle large PR suite starts immediately with 4 workers and zero wait" \
  "grep -q IDLE_slot_2_workers_4 '$idle_w_log' && ! grep -q 'waiting' '$idle_w_log' && grep -q 'Workers 4 · Slot wait 0m 00s · Priority pr$' '$idle_summary'"

# 2. Five-plus-one early release (Run 408 case): holder has 5/6 workers; arriving PR E2E waits without holding slot 1,
#    a short pr-fast build can still use free slot 1 meanwhile, and when the 5-worker holder finishes early, PR E2E gets 4 workers.
early_log="$BABYLOG_STATE_DIR/worker-early.log"
early_summary="$BABYLOG_STATE_DIR/worker-early-summary.md"
held_run N5 "$early_log" GITHUB_ACTIONS=true GITHUB_EVENT_NAME=workflow_dispatch GITHUB_WORKFLOW="Nightly TestFlight" BABYLOG_STAGE="E2E" \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 5
wait_for_log N5_slot_2_workers_5 "$early_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  GITHUB_STEP_SUMMARY="$early_summary" BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=30 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 \
  bash -c "echo PR408_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$early_log'" 2>>"$early_log"
wait_for_log 'waiting up to 30s for >=2 workers (1 available of 6; want up to 4)' "$early_log"
check "PR E2E waiting for more workers does not hold slot 1" "! held 1"
env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="Dev build" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 \
  scripts/sim.sh with-e2e-slot bash -c "echo SHORT_PR_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$early_log'" 2>>"$early_log"
check "a short pr-fast build uses free slot 1 while PR E2E waits for workers" \
  "grep -q SHORT_PR_slot_1_workers_1 '$early_log' && ! grep -q PR408_slot '$early_log'"
within 8 env BABYLOG_E2E_SLOTS=2 BABYLOG_STAGE="Dev build" scripts/sim.sh with-e2e-slot \
  bash -c "echo LOCAL_slot_\${BABYLOG_SLOT_ID} >>'$early_log'" 2>>"$early_log"
check "a worker wait leaves the spare slot free even for lower-priority single-worker builds" \
  "grep -q LOCAL_slot_1 '$early_log' && ! grep -q PR408_slot '$early_log'"
release N5
wait_for_log PR408_slot_2_workers_4 "$early_log"
wait
check "early release of the 5-worker holder grants the waiting PR suite 4 workers on slot 2" \
  "grep -q PR408_slot_2_workers_4 '$early_log' && grep -q 'granted 4 worker(s) (pr; after .* worker wait)' '$early_log' && grep -q 'Workers 4 .*Waited: workers' '$early_summary'"

# 3. Five-plus-one no release (bounded fallback): holder stays busy past the cap, waiter falls back to 1 worker and runs.
fb_log="$BABYLOG_STATE_DIR/worker-fallback.log"
fb_summary="$BABYLOG_STATE_DIR/worker-fallback-summary.md"
held_run N5LONG "$fb_log" GITHUB_ACTIONS=true GITHUB_EVENT_NAME=workflow_dispatch GITHUB_WORKFLOW="Nightly TestFlight" BABYLOG_STAGE="E2E" \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 5
wait_for_log N5LONG_slot_2_workers_5 "$fb_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  GITHUB_STEP_SUMMARY="$fb_summary" BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=1 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 \
  bash -c "echo PRFB_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$fb_log'" 2>>"$fb_log"
wait_for_log PRFB_slot_1_workers_1 "$fb_log"
wait_for_log 'fell back to 1/4' "$fb_summary"
check "without release, the wait expires and the suite falls back to 1 worker while holder still runs" \
  "! grep -q N5LONG_end '$fb_log' && grep -q 'fell back after .* worker wait, wanted >=2 of 4' '$fb_log' && grep -q 'fell back to 1/4' '$fb_summary'"
release N5LONG

# 4. Cancellation while waiting for workers leaves no demand files or held slot.
wcancel_log="$BABYLOG_STATE_DIR/worker-cancel.log"
held_run N5C "$wcancel_log" GITHUB_ACTIONS=true GITHUB_WORKFLOW="Nightly TestFlight" \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 5
wait_for_log N5C_slot_2_workers_5 "$wcancel_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=30 BABYLOG_WORKER_WAIT_SECONDS=60 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 true 2>>"$wcancel_log"
wwaiter=$!
wait_for_log 'waiting up to 60s for >=2 workers' "$wcancel_log"
t0=$(date +%s)
kill -TERM "$wwaiter"
wcancel_status=0
wait "$wwaiter" 2>/dev/null || wcancel_status=$?
t1=$(date +%s)
check "cancellation during worker wait exits 143 promptly, frees demand, and never holds slot 1" \
  "[ '$wcancel_status' = 143 ] && (( $t1 - $t0 < 5 )) && ! held 1 && ! ls '$slots'/demand.* '$slots'/ci-demand.* >/dev/null 2>&1"
release N5C

# 5. Single-class (--max-workers 1), explicit --workers 1 override, 4+2 capacity, and 2-class iPhone+iPad split.
edge_log="$BABYLOG_STATE_DIR/worker-edges.log"
held_run N5E "$edge_log" GITHUB_ACTIONS=true GITHUB_WORKFLOW="Nightly TestFlight" \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 5
wait_for_log N5E_slot_2_workers_5 "$edge_log"
env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=10 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 1 \
  bash -c "echo ONECLASS_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$edge_log'" 2>>"$edge_log"
check "a single-class suite (--max-workers 1) starts immediately with 1 worker even under 5+1" \
  "grep -q ONECLASS_slot_1_workers_1 '$edge_log' && ! grep -q 'waiting up to' '$edge_log'"
env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=10 \
  scripts/sim.sh with-e2e-slot --workers 1 \
  bash -c "echo FIXED1_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$edge_log'" 2>>"$edge_log"
check "an explicit --workers 1 override starts immediately without worker wait" \
  "grep -q FIXED1_slot_1_workers_1 '$edge_log' && ! grep -q 'waiting up to' '$edge_log'"
# Two-class iPhone+iPad suite (--max-workers 2) waits on 5+1 so both families can run in parallel once freed.
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=5 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 2 \
  bash -c "echo SPLIT2_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$edge_log'" 2>>"$edge_log"
wait_for_log 'waiting up to 5s for >=2 workers (1 available of 6; want up to 2)' "$edge_log"
release N5E
wait_for_log SPLIT2_slot_2_workers_2 "$edge_log"
wait
check "a 2-class suite waits on 5+1 and gets 2 workers for parallel iPhone+iPad once freed" \
  "grep -q SPLIT2_slot_2_workers_2 '$edge_log'"

# 6. 4+2 starts immediately with 2 workers (no worker wait when >= 2 remain).
held_run N4 "$edge_log" GITHUB_ACTIONS=true GITHUB_WORKFLOW="Nightly TestFlight" \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4
wait_for_log N4_slot_2_workers_4 "$edge_log"
env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  BABYLOG_E2E_SLOTS=2 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=10 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 5 \
  bash -c "echo FOURTWO_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$edge_log'" 2>>"$edge_log"
check "when 2 workers remain (4+2), a large suite starts immediately with 2 workers" \
  "grep -q FOURTWO_slot_1_workers_2 '$edge_log'"
release N4

# 7. Reduced capacity: BABYLOG_SIM_BUDGET=1 respects budget and never waits; BABYLOG_SIM_BUDGET=2 waits for 2nd worker.
cap_log="$BABYLOG_STATE_DIR/worker-cap.log"
env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  BABYLOG_SIM_BUDGET=1 BABYLOG_E2E_SLOTS=2 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=10 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 5 \
  bash -c "echo B1_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$cap_log'" 2>>"$cap_log"
check "a 1-worker budget grants 1 worker and starts immediately without waiting" \
  "grep -q B1_slot_2_workers_1 '$cap_log' && ! grep -q 'waiting' '$cap_log'"
held_run B2HOLD "$cap_log" BABYLOG_SIM_BUDGET=2 GITHUB_ACTIONS=true BABYLOG_STAGE="Dev build" \
  scripts/sim.sh with-e2e-slot
wait_for_log B2HOLD_slot_2_workers_1 "$cap_log"
spawn env GITHUB_ACTIONS=true GITHUB_EVENT_NAME=pull_request GITHUB_WORKFLOW="CI" BABYLOG_STAGE="E2E" \
  BABYLOG_SIM_BUDGET=2 BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 BABYLOG_CI_GRACE_SECONDS=0 BABYLOG_WORKER_WAIT_SECONDS=5 \
  scripts/sim.sh with-e2e-slot --workers auto --max-workers 4 \
  bash -c "echo B2WAIT_slot_\${BABYLOG_SLOT_ID}_workers_\${BABYLOG_SLOT_WORKERS} >>'$cap_log'" 2>>"$cap_log"
wait_for_log 'waiting up to 5s for >=2 workers (1 available of 2; want up to 2)' "$cap_log"
release B2HOLD
wait_for_log B2WAIT_slot_2_workers_2 "$cap_log"
wait
check "a 2-worker budget waits for the busy 1-worker slot to free and then grants 2 workers" \
  "grep -q B2WAIT_slot_2_workers_2 '$cap_log'"

held_run ONLY "$cap_log" BABYLOG_SIM_BUDGET=1 scripts/sim.sh with-e2e-slot
wait_for_log ONLY_slot_1 "$cap_log"
held_run QUEUED "$cap_log" BABYLOG_SIM_BUDGET=1 GITHUB_ACTIONS=true scripts/sim.sh with-e2e-slot --workers auto
wait_for_log 'waiting for a free worker' "$cap_log"
check "a one-worker budget never grants a second automatic worker" "! grep -q QUEUED_slot_ '$cap_log'"
release ONLY QUEUED
check "the queued run starts once the sole worker is free" "grep -q QUEUED_slot_2_workers_1 '$cap_log'"

echo "Resource gate, against a fake sysctl and df"
gate_bin="$BABYLOG_STATE_DIR/gate-bin"
mkdir -p "$gate_bin"
# hw.memsize is 100 bytes, so the compressed byte count is the percentage.
cat >"$gate_bin/sysctl" <<'EOF'
#!/bin/bash
case "$2" in
  vm.compressor_bytes_used) cat "$GATE/compressed" ;;
  hw.memsize) echo 100 ;;
  kern.memorystatus_vm_pressure_level) echo 1 ;;
esac
EOF
cat >"$gate_bin/df" <<'EOF'
#!/bin/bash
echo "Filesystem 1024-blocks Used Available Capacity Mounted on"
echo "/dev/disk3s5 1 1 $(($(cat "$GATE/free_gb") * 1048576)) 1% /"
EOF
chmod +x "$gate_bin/"*
gated_slot() {
  GATE=$gate_bin PATH="$gate_bin:$PATH" BABYLOG_E2E_SLOTS=2 BABYLOG_E2E_POLL_SECONDS=0.1 \
    BABYLOG_MAX_COMPRESSED_PCT=25 BABYLOG_MIN_FREE_GB=10 scripts/sim.sh with-e2e-slot "$@"
}
gate_out="$BABYLOG_STATE_DIR/gate.log"
echo 40 >"$gate_bin/compressed"
echo 50 >"$gate_bin/free_gb"
spawn gated_slot bash -c "echo M1_start_slot_\$BABYLOG_SLOT_ID >>'$gate_out'; while [ ! -e '$gate/release_M1' ]; do sleep 0.05; done" 2>>"$gate_out"
wait_for_log M1_start_slot_1 "$gate_out"
BABYLOG_STARVATION_SECONDS=1 spawn gated_slot bash -c "echo M2_start_slot_\$BABYLOG_SLOT_ID >>'$gate_out'" 2>>"$gate_out"
wait_for_log 'high-memory (40% compressed, pressure 1)' "$gate_out"
sleep 1.2
check "under high compressed RAM, slot 1 still starts and slot 2 waits even past the starvation cap" "! grep -q M2_start '$gate_out'"
echo 10 >"$gate_bin/compressed"
wait_for_log M2_start_slot_2 "$gate_out"
check "slot 2 starts once compressed RAM drops" "grep -q M2_start_slot_2 '$gate_out'"
touch "$gate/release_M1"
wait
echo 5 >"$gate_bin/free_gb"
spawn gated_slot bash -c "echo D1_start_slot_\$BABYLOG_SLOT_ID >>'$gate_out'" 2>>"$gate_out"
wait_for_log 'low-disk (5G free, need 10G)' "$gate_out"
check "under low disk, even slot 1 waits" "! grep -q D1_start '$gate_out'"
echo 50 >"$gate_bin/free_gb"
wait_for_log D1_start_slot_1 "$gate_out"
check "slot 1 starts once disk frees up" "grep -q D1_start_slot_1 '$gate_out'"
wait

echo "simslim wiring, against a fake simslim"
slim_bin="$BABYLOG_STATE_DIR/slim-bin"
mkdir -p "$slim_bin"
cat >"$slim_bin/simslim" <<'EOF'
#!/bin/bash
echo "simslim says hi"
echo "$*" >>"$SLIM/calls"
exit "$(cat "$SLIM/status" 2>/dev/null || echo 0)"
EOF
chmod +x "$slim_bin/simslim"
slim() {
  rm -f "$slim_bin/calls"
  SLIM=$slim_bin PATH="$slim_bin:$PATH" BABYLOG_SIM_SLIM="$1" \
    bash -c 'source scripts/ci-paths.sh; babylog_slim_simulator SIM-1 "${@:2}"' _ "$@" >"$slim_bin/out" 2>"$slim_bin/err"
}
check "babylog_slim_simulator runs simslim on with its args and keeps stdout clean" \
  "slim 1 --except widgets && [ \"\$(cat '$slim_bin/calls')\" = 'on SIM-1 --except widgets' ] && [ ! -s '$slim_bin/out' ] && grep -q 'simslim says hi' '$slim_bin/err'"
check "BABYLOG_SIM_SLIM=0 skips simslim" "slim 0 && [ ! -e '$slim_bin/calls' ]"
echo 3 >"$slim_bin/status"
check "a simslim failure warns and still returns 0" \
  "slim 1 && grep -q 'Warning: simslim failed for SIM-1; continuing stock' '$slim_bin/err' && [ ! -s '$slim_bin/out' ]"

echo "Clone rule, against a fake xcrun and ps"
fake="$BABYLOG_STATE_DIR/fake"
mkdir -p "$fake/bin" "$fake/home/Library/Developer/XCTestDevices"
cat >"$fake/bin/xcrun" <<'EOF'
#!/bin/bash
case "$*" in
  "simctl list devices booted -j") echo '{"devices": {}}' ;;
  "simctl --set "*" list devices booted -j")
    echo '{"devices": {"ios": [{"udid": "BABYLOG-CLONE", "name": "Clone 1 of babylog-e2e-x"}, {"udid": "OTHER-CLONE", "name": "Clone 1 of iPhone 17"}]}}' ;;
  *" shutdown "*) echo "${*: -1}" >>"$FAKE/shutdowns" ;;
esac
EOF
cat >"$fake/bin/ps" <<'EOF'
#!/bin/bash
cat "$FAKE/ps"
EOF
chmod +x "$fake/bin/"*
fake_reap() {
  printf '%s\n' "$@" >"$fake/ps"
  rm -f "$fake/shutdowns"
  FAKE=$fake HOME=$fake/home PATH="$fake/bin:$PATH" BABYLOG_REAP_ONLY='' scripts/sim.sh reap >"$fake/out"
  ! grep -qs OTHER-CLONE "$fake/shutdowns" "$fake/out"
}
reaped() { grep -q "$1 .*BABYLOG-CLONE" "$fake/out"; }
xcodebuild=/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild
check "xcodebuild test keeps babylog clones" "fake_reap '$xcodebuild test -scheme babylog-dev -destination id=E2E' && reaped Keep"
check "xcodebuild -scheme X ... test keeps them" "fake_reap '$xcodebuild -scheme babylog-dev -destination id=E2E test' && reaped Keep"
check "xcodebuild test-without-building keeps them" \
  "fake_reap '$xcodebuild test-without-building -xctestrun x.xctestrun -parallel-testing-enabled YES' && reaped Keep"
check "agent-device's runner (-parallel-testing-enabled NO) doesn't" \
  "fake_reap '$xcodebuild test-without-building -only-testing R -parallel-testing-enabled NO' && reaped 'Shut down'"
check "with no xcodebuild test they shut down, and other projects' clones are never touched" \
  "fake_reap '$xcodebuild build -scheme x' && reaped 'Shut down'"

echo "Prune rule, against a fake xcrun, git, and ps"
mkdir -p "$fake/wt/e2e-review" "$fake/wt/snapshots-fix"
cat >"$fake/bin/git" <<EOF
#!/bin/bash
if [ "\$*" = "worktree list --porcelain" ]; then
  printf 'worktree %s\nworktree %s\nworktree %s\n' "$PWD" "$fake/wt/e2e-review" "$fake/wt/snapshots-fix"
else
  exec /usr/bin/git "\$@"
fi
EOF
cat >"$fake/bin/xcrun" <<'EOF'
#!/bin/bash
case "$*" in
  "simctl list devices -j")
    cat <<'JSON'
{"devices":{"ios":[
  {"udid":"CI-SIM","state":"Shutdown","name":"babylog-e2e-BabyLog"},
  {"udid":"SLOT-SIM","state":"Shutdown","name":"babylog-e2e-slot-1"},
  {"udid":"PHONE-TEMPLATE","state":"Shutdown","name":"babylog-e2e-template-slot-1"},
  {"udid":"PAD-TEMPLATE","state":"Shutdown","name":"babylog-e2e-ipad-template-BabyLog"},
  {"udid":"DISP-SIM","state":"Shutdown","name":"babylog-e2e-t3-dead"},
  {"udid":"DEAD-WT","state":"Shutdown","name":"babylog-t3-definitely-deleted-worktree"},
  {"udid":"LIVE-WT","state":"Shutdown","name":"babylog-CURRENT_WT"},
  {"udid":"LIVE-E2E-WT","state":"Shutdown","name":"babylog-e2e-review"},
  {"udid":"LIVE-SNAP-WT","state":"Shutdown","name":"babylog-snapshots-fix"},
  {"udid":"BOOTED-SIM","state":"Booted","name":"babylog-e2e-t3-booted"},
  {"udid":"LEASED-SIM","state":"Shutdown","name":"babylog-e2e-t3-leased"},
  {"udid":"OTHER-SIM","state":"Shutdown","name":"iPhone 17 Pro"}
]}}
JSON
    ;;
  "simctl --set "*" list devices -j")
    cat <<'JSON'
{"devices":{"ios":[
  {"udid":"BABYLOG-CLONE","state":"Shutdown","name":"Clone 1 of babylog-e2e-x"},
  {"udid":"BOOTED-CLONE","state":"Booted","name":"Clone 2 of babylog-e2e-x"},
  {"udid":"OTHER-CLONE","state":"Shutdown","name":"Clone 1 of iPhone 17"}
]}}
JSON
    ;;
  *" delete "*) echo "${*: -1}" >>"$FAKE/deletes" ;;
esac
EOF
sed -i '' "s/CURRENT_WT/$(basename "$PWD")/" "$fake/bin/xcrun"
chmod +x "$fake/bin/"*
: >"$fake/ps"
rm -f "$fake/deletes"
mkdir -p "$BABYLOG_STATE_DIR/leases"
echo forever >"$BABYLOG_STATE_DIR/leases/LEASED-SIM"
FAKE=$fake HOME=$fake/home PATH="$fake/bin:$PATH" scripts/sim.sh prune >"$fake/prune.out"
check "prune deletes disposable per-worktree test simulators and dead worktree simulators" \
  "grep -qx DISP-SIM '$fake/deletes' && grep -qx DEAD-WT '$fake/deletes'"
check "prune keeps CI, slot, active worktree (even e2e-*/snapshots-*), booted, leased, and non-babylog simulators" \
  "! grep -qE '^(CI-SIM|SLOT-SIM|PHONE-TEMPLATE|PAD-TEMPLATE|LIVE-WT|LIVE-E2E-WT|LIVE-SNAP-WT|BOOTED-SIM|LEASED-SIM|OTHER-SIM)$' '$fake/deletes'"
check "prune deletes shutdown babylog XCTest clones when no xcodebuild test runs" "grep -qx BABYLOG-CLONE '$fake/deletes'"
check "prune keeps booted clones and never touches other projects' clones" \
  "! grep -qE '^(BOOTED-CLONE|OTHER-CLONE)$' '$fake/deletes' && ! grep -q OTHER-CLONE '$fake/prune.out'"
echo "$xcodebuild test -scheme babylog-dev -destination id=E2E -parallel-testing-enabled YES" >"$fake/ps"
rm -f "$fake/deletes"
FAKE=$fake HOME=$fake/home PATH="$fake/bin:$PATH" scripts/sim.sh prune >"$fake/prune.out"
check "prune keeps babylog clones while a parallel xcodebuild test runs" \
  "! grep -qs BABYLOG-CLONE '$fake/deletes' && grep -q 'Keep .*BABYLOG-CLONE.*an xcodebuild test is running' '$fake/prune.out'"
rm -f "$BABYLOG_STATE_DIR/leases/LEASED-SIM"

echo "Reaper plist generation, against a fake launchctl"
cat >"$fake/bin/launchctl" <<'EOF'
#!/bin/bash
[ "${1:-}" = print ] && exit 1
exit 0
EOF
chmod +x "$fake/bin/launchctl"
HOME=$fake/home PATH="$fake/bin:$PATH" BABYLOG_REAPER_LABEL=local.babylog.selftest scripts/sim.sh install-reaper >/dev/null
reaper_plist="$fake/home/Library/LaunchAgents/local.babylog.selftest.plist"
check "install-reaper preserves literal \$1 in ProgramArguments" \
  "/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:2' '$reaper_plist' | grep -Fq '\"\$1\" reap --quiet && \"\$1\" prune --quiet'"

echo "Watcher plist generation, against a fake launchctl and simslim"
watcher() { HOME=$fake/home PATH="$slim_bin:$fake/bin:$PATH" BABYLOG_WATCHER_LABEL=local.babylog.selftest-watcher scripts/sim.sh "$@" >/dev/null; }
watcher_plist="$fake/home/Library/LaunchAgents/local.babylog.selftest-watcher.plist"
watcher_args() {
  /usr/libexec/PlistBuddy -c 'Print :ProgramArguments' "$watcher_plist" | sed -e '1d' -e '$d' -e 's/^ *//' | paste -sd ' ' -
}
watcher install-watcher
check "install-watcher keeps widgets, App Intents and WatchConnectivity available by default" \
  "[ \"\$(watcher_args)\" = '$slim_bin/simslim watch --except widgets --keep com.apple.wcd,com.apple.companiond,com.apple.identityservicesd,com.apple.ids_simd,com.apple.linkd,com.apple.siriactionsd' ] && [ \"\$(/usr/libexec/PlistBuddy -c 'Print :KeepAlive' '$watcher_plist')\" = true ]"
watcher install-watcher --except widgets,icloud
check "install-watcher passes its args through to simslim watch" \
  "[ \"\$(watcher_args)\" = '$slim_bin/simslim watch --except widgets,icloud' ]"
BABYLOG_WATCHER_SLIM_ARGS="" watcher install-watcher
check "an empty BABYLOG_WATCHER_SLIM_ARGS installs a full slim" "[ \"\$(watcher_args)\" = '$slim_bin/simslim watch' ]"
watcher uninstall-watcher
check "uninstall-watcher removes the plist" "[ ! -e '$watcher_plist' ]"
watcher_log="$fake/home/Library/Logs/babylog-selftest-watcher.log"
mkdir -p "$(dirname "$watcher_log")"
seq 1 2000 >"$watcher_log"
watcher_inode=$(stat -f %i "$watcher_log")
FAKE=$fake HOME=$fake/home PATH="$fake/bin:$PATH" BABYLOG_REAP_ONLY='' BABYLOG_WATCHER_LABEL=local.babylog.selftest-watcher \
  BABYLOG_WATCHER_LOG_MAX_BYTES=4000 scripts/sim.sh reap >/dev/null
check "reap trims an oversized watcher log to its last 500 lines in place" \
  "[ \"\$(wc -l <'$watcher_log' | tr -d ' ')\" = 500 ] && [ \"\$(head -n 1 '$watcher_log')\" = 1501 ] && [ \"\$(stat -f %i '$watcher_log')\" = '$watcher_inode' ]"
head -c 2000 /dev/zero | tr '\0' a >"$watcher_log"
FAKE=$fake HOME=$fake/home PATH="$fake/bin:$PATH" BABYLOG_REAP_ONLY='' BABYLOG_WATCHER_LABEL=local.babylog.selftest-watcher \
  BABYLOG_WATCHER_LOG_MAX_BYTES=1000 scripts/sim.sh reap >/dev/null
check "reap caps a single-line oversized watcher log to max bytes in place" \
  "[ \"\$(stat -f %z '$watcher_log')\" -le 1000 ] && [ \"\$(stat -f %i '$watcher_log')\" = '$watcher_inode' ]"
seq 1 2000 >"$watcher_log"
FAKE=$fake HOME=$fake/home PATH="$fake/bin:$PATH" BABYLOG_REAP_ONLY='' BABYLOG_WATCHER_LABEL=local.babylog.selftest-watcher \
  BABYLOG_WATCHER_LOG_MAX_BYTES=0 scripts/sim.sh reap >/dev/null
check "BABYLOG_WATCHER_LOG_MAX_BYTES=0 leaves the watcher log alone" "[ \"\$(wc -l <'$watcher_log' | tr -d ' ')\" = 2000 ]"

if [ -z "$no_device" ]; then
  echo "Leases on $(basename "$PWD")'s simulator"
  id=$(scripts/sim.sh udid)
  export BABYLOG_REAP_ONLY=$id
  check "udid leases it for 30 minutes" "reap | grep -q 'Keep .*leased until'"
  BABYLOG_SIM_LEASE_MINUTES=0 scripts/sim.sh udid >/dev/null
  check "udid never shortens a lease" "reap | grep -q 'Keep .*leased until'"
  echo 1 >"$BABYLOG_STATE_DIR/leases/$id"
  check "reap shuts it down once the lease ends" "reap | grep -q 'Shut down .*lease ended' && ! booted"
  rm "$BABYLOG_STATE_DIR/leases/$id"
  BABYLOG_SIM_LEASE_MINUTES=0 scripts/sim.sh udid >/dev/null
  check "a lease of 0 minutes ends at once" "reap | grep -q 'Shut down .*lease ended' && ! booted"
  scripts/sim.sh keep forever >/dev/null
  scripts/sim.sh udid >/dev/null
  check "keep forever survives udid and reap" "reap | grep -q 'Keep .*leased forever' && booted"
  echo 1 >"$BABYLOG_STATE_DIR/leases/$id"
  spawn bash -c 'exec -a xcodebuild /bin/sh -c "sleep 600; :" sim-selftest test -destination "id=$0"' "$id"
  fake_xcodebuild=$!
  sleep 1
  check "an xcodebuild naming it keeps it booted past its lease" "reap | grep -q 'Keep .*an xcodebuild runs on it' && booted"
  kill -9 -- "-$fake_xcodebuild"
  wait "$fake_xcodebuild" 2>/dev/null || true
  check "keep 08m reads 08 as decimal" "scripts/sim.sh keep 08m | grep -q 'booted until'"
  check "release drops the lease and shuts it down" \
    "scripts/sim.sh release | grep -q 'Released' && [ ! -e '$BABYLOG_STATE_DIR/leases/$id' ] && ! booted"
fi

cleanup
check "no process the self-test started is still alive" "! alive_groups"
