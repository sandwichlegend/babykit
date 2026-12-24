#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/ci-paths-test.sh
swift format lint --strict --parallel --debug-disable-pretty-print --recursive App Sources Tests Package.swift

control_kinds='App/Widgets/Controls\.swift:[0-9]+:.*kind: "com\.sandwichlegend\.babykit\.(breastfeed|diaper)"'
hardcoded=$(
  grep -rnE --include='*.swift' 'com\.sandwichlegend|(babylog|babykit)(-dev|-r2)?://' App Sources \
    | grep -v '^App/Shared/AppConfig\.swift:' \
    | grep -vE "^$control_kinds" \
    || true
)
if [ -n "$hardcoded" ]; then
  echo "$hardcoded" >&2
  echo "Hardcoded channel identifier. Read it from AppConfig and set the per-channel value in App/Config/Channels/{Prod,Dev}.xcconfig." >&2
  exit 1
fi

date_pickers=$(grep -rnE --include='*.swift' '(^|[^A-Za-z])DatePicker\(' App || true)
if [ -n "$date_pickers" ]; then
  echo "$date_pickers" >&2
  echo "Use DateField. SwiftUI's compact DatePicker sizes itself from today's date, so a row's date flips between \"Jun 17, 2026\" and \"6/17/26\" from day to day." >&2
  exit 1
fi

device_clock=$(grep -rnE --include='*.swift' 'Date\.now|Date\(\)|(^|[^A-Za-z0-9_)?!\]])\.now([^A-Za-z0-9_]|$)|isDateIn(Today|Yesterday)|timerInterval:|style: \.(timer|relative)' App/iOS || true)
if [ -n "$device_clock" ]; then
  echo "$device_clock" >&2
  echo "Read \"now\" from the store's clock (model.store.now) so snapshot tests can fix it. Redraw a live time with TimelineView and read the store inside it." >&2
  exit 1
fi

slow_waits=$(grep -rnE --include='*.swift' 'waitFor(Non)?Existence\(|XCTNSPredicateExpectation\(' App/UITests || true)
if [ -n "$slow_waits" ]; then
  echo "$slow_waits" >&2
  echo "XCTest's waits check about once a second, so each costs a second even when the element is already there. Use appears(within:), disappears(within:), becomesHittable(within:), firstToAppear, or eventually from BabylogUITestCase.swift." >&2
  exit 1
fi

timer_zoom='openEntryEditor\(\.editing\(([[:alnum:]_.]+)\),zoomingFrom:\.timer\(\1\.id\),?\)'
for file in App/iOS/Timers/TimerBarCard.swift App/iOS/Home/QuickActionsSection.swift; do
  source=$(sed 's|//.*||' "$file" | tr -d '[:space:]')
  if ! grep -Eq "$timer_zoom" <<<"$source"; then
    echo "$file: Open the timer with zoomingFrom: .timer(entry.id) so the editor grows out of its card and shrinks back into it." >&2
    exit 1
  fi
done

presenter=App/iOS/Home/EntryEditorPresenter.swift
editor=$(sed 's|//.*||' "$presenter" | tr -d '[:space:]')
if [[ "$editor" != *'.sheet('* || "$editor" == *'.fullScreenCover'* || "$editor" != *'.navigationTransition(.zoom('* ]]; then
  echo "$presenter: Keep the Entry editor in a sheet with a zoom transition to and from the Timer bar." >&2
  exit 1
fi
if [[ "$editor" == *'.interactiveDismissDisabled('* ]]; then
  echo "$presenter: Keep interactive dismissal enabled so the Entry editor shrinks with the drag toward the Timer bar." >&2
  exit 1
fi

scripts/check-ui-test-ids.py --self-test
scripts/check-ui-test-ids.py

# Use Xcode's Swift parser so comments, strings and multiline calls follow Swift syntax.
swift_host="$(dirname "$(xcrun -f swiftc)")/../lib/swift/host"
xcrun swift -I "$swift_host" -L "$swift_host" scripts/check-lock-screen-fixedsize.swift

scripts/e2e-test.sh --check-table
scripts/e2e-selection-test.sh
scripts/ci-timings-test.py

scripts/local-ci-test.py
