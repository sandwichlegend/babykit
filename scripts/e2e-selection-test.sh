#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/scripts" "$tmp/App/iOS/"{Babies,Data,Goals,Home,Timers} "$tmp/Sources/BabylogCore/"{Store,Goals} "$tmp/Sources/BabylogSync"
cp scripts/{e2e-test,ci-paths,ios-runtime}.sh scripts/{e2e-select,e2e-results}.py "$tmp/scripts/"
cp -R App/UITests "$tmp/App/"
cd "$tmp"
git init -q
git config user.name Fixture
git config user.email fixture@example.com
git config commit.gpgsign false
git config core.hooksPath /dev/null
commit() { git add -A; git commit -qm "$1"; }
pr() { scripts/e2e-test.sh --dry-run --affected-since "${1:-HEAD}"; }
post() { scripts/e2e-test.sh --dry-run --deferred-since "$@"; }
fail() { echo "$1" >&2; exit 1; }
reset_tree() { git reset -q --hard "$base"; git clean -qfd; mkdir -p App/iOS/{Data,Goals,Home} Sources/BabylogCore/{Store,Goals}; }

catalog=App/iOS/Localizable.xcstrings
bottle=Sources/BabylogCore/Store/BabyLog+Bottle.swift
chart=App/iOS/Data/DailyChartsSection.swift
echo '{"sourceLanguage":"en","strings":{}}' >"$catalog"
touch App/iOS/Timers/TimerBarOverlay.swift
commit baseline
base=$(git rev-parse HEAD)

touch Sources/BabylogSync/Sync.swift
[[ "$(pr)" == *"regular (none)"*"skipped"* && "$(post HEAD)" == *skipped* ]] || fail "Sync-only PR should skip UI"
touch "$bottle"
out=$(pr)
[[ "$out" == *"regular (deferred-to-main)"*testLogBottleFeed*skipped* ]] || fail "Store logic should run on main: $out"
[[ "$(post HEAD)" == *testEditExistingEntry*testLogBottleFeed* ]] || fail "Lost deferred Bottle checks"
touch App/iOS/Babies/Emojis.tsv
[[ "$(post HEAD)" == *testEmojiAvatar* ]] || fail "Lost emoji selection"
reset_tree

touch App/iOS/Goals/DataGoalsSection.swift
out=$(pr)
[[ "$out" == *"iPhone GoalTests"*"iPad "*testRotationKeepsArchivedGoalDetail*testRotationKeepsEditGoalSheet*testRotationKeepsNewGoalSheet* ]] || fail "Goals navigation missed iPad rotation: $out"
reset_tree

touch "$chart" Sources/BabylogCore/Store/DailyPatterns.swift
out=$(pr)
[[ "$out" == *"ui-risk"* && "$out" == *"E2E: iPhone DataChartsTests/testFeedingDetailPages DataChartsTests/testPressAndHoldScrubsAChart"* ]] || fail "Missing chart interactions: $out"
remaining=$(post HEAD)
[[ "$remaining" == *testGrowthPercentiles* && "$remaining" != *testPressAndHoldScrubsAChart* ]] || fail "Partial class duplicated or dropped: $remaining"
[[ "${remaining/E2E: /E2E deferred: }" == "$(grep '^E2E deferred:' <<<"$out")" ]] || fail "Deferred preview disagrees with main"
reset_tree

touch "$chart"
commit charts
touch App/iOS/AppModel.swift
echo >>App/UITests/LayoutDataRotationTests.swift
commit shared
out=$(pr "$base")
[[ "$out" == *"shared"* && "$out" == *testLogBottleFeed* && "$out" == *testPressAndHoldScrubsAChart* && "$out" == *testFeedingDetailPages* && "$out" == *"iPad LayoutDataRotationTests"* ]] || fail "Shared change lost gestures or the edited iPad class: $out"
[[ "$(post "$base" --strict-base)" == *skipped* ]] || fail "Rebased PR duplicated blocking work"
reset_tree

git mv App/iOS/Timers/TimerBarOverlay.swift App/iOS/Goals/GoalFormatting.swift
[[ "$(pr)" == *testTimerBarStacksTwoTimers* && "$(post HEAD)" == *GoalTests* ]] || fail "Rename lost old or new path"
reset_tree
touch App/iOS/Unknown.swift
[[ "$(pr)" == *unmapped*testLogBottleFeed* ]] || fail "Unmapped path did not trigger smoke"
reset_tree

echo '{"sourceLanguage":"en","strings":{"%@ %@":{"localizations":{"en":{"stringUnit":{"value":"%1$@ %2$@"}}}}}}' >"$catalog"
[[ "$(pr)" == *skipped* ]] || fail "Default-only string sync should skip"
echo '{"sourceLanguage":"en","strings":{"Hi":{"localizations":{"en":{"stringUnit":{"value":"Hello"}}}}}}' >"$catalog"
[[ "$(pr)" == *testLogBottleFeed* ]] || fail "English override did not trigger smoke"
reset_tree

touch "$bottle"
commit store
touch App/iOS/Home/EntryEditorScreen.swift
[[ "$(post "$base")" == *skipped* ]] || fail "Local preview omitted the uncommitted editor change"
commit editor
[[ "$(pr "$base")" != *"E2E deferred:"* && "$(post "$base")" == *skipped* ]] || fail "Branch previews disagree"
[[ "$(post "$base" --strict-base)" == *testLogBottleFeed* ]] || fail "Later PR obscured earlier deferred work"
other=$(git rev-parse HEAD)
reset_tree
git checkout -qb goals
mkdir -p Sources/BabylogCore/Goals App/iOS/Data
touch Sources/BabylogCore/Goals/GoalEvaluation.swift
commit goals
touch "$chart"
commit charts
git checkout -q -
git merge --no-ff -qm "Merge Goals and charts" goals
merged=$(post "$base" --strict-base)
[[ "$merged" == *GoalTests* && "$merged" != *DataChartsTests* ]] || fail "Merge commit ran wrong checks: $merged"
for invalid in 0000000000000000000000000000000000000000 deadbeef "$other"; do
  [[ "$(post "$invalid" --strict-base)" == *"running critical journeys"*testLogBottleFeed* ]] || fail "Invalid push base missed smoke"
done

python3 - >report.log <<'PY'
import os
import runpy
from pathlib import Path

results = runpy.run_path("scripts/e2e-results.py")
report = results["report"]
a = "LoggingTests/testLogDose"
b = "LoggingTests/testLogBottleFeed"
passed = {"result": "Passed"}
retry = {"result": "Passed", "children": [
    {"nodeType": "Repetition", "result": result} for result in ("Failed", "Passed")
]}
failed_with_msg = {
    "result": "Failed",
    "children": [{
        "nodeType": "Failure Message",
        "name": "Assertion failed",
        "sourceLocation": {"filePath": "/tmp/LoggingTests.swift", "lineNumber": 42},
    }],
}

# Missing single method, missing method from selected class, failed method, skipped method
assert not report({}, [a], [], [])
assert not report({a: passed}, [a, b], [], [])
assert not report({a: passed}, ["LoggingTests"], [], [])
assert not report({a: failed_with_msg}, [a], [], [])
assert report({a: passed}, [a], [], [])
assert report({a: {"result": "Expected Failure"}}, [a], [], [])
assert not report({a: {"result": "Skipped"}}, [a], [], [])

os.environ["GITHUB_STEP_SUMMARY"] = "summary"
cases = dict.fromkeys(results["expected_tests"](), passed)
cases[a] = retry
cases[b] = {"result": "Failed"}
assert not report(cases, [], [a], [a, b])
summary = Path("summary").read_text()
assert "| Critical | 0/1 | Passed |" in summary
assert "| Extended | 0/2 | Failed |" in summary
assert f"Outside critical journeys: `{b}`" in summary
Path("summary").write_text("")
del cases[a]
assert not report(cases, [], [a], [a, b])
summary = Path("summary").read_text()
assert "| Critical | 0/1 | Incomplete |" in summary
assert "| Extended | 0/2 | Failed |" in summary

PY
grep -Fq "Assertion failed (LoggingTests.swift:42)" report.log || fail "Missing failure details in e2e-results output"
grep -Fq "No E2E result for LoggingTests/testLogBottleFeed" report.log || fail "Missing absent class-method report in e2e-results output"
echo "E2E selection, post-merge policy, and missing results passed"
