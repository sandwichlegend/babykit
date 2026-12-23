#!/bin/bash
set -euo pipefail

echo '### Runner queue'
gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/attempts/$GITHUB_RUN_ATTEMPT/jobs" |
  jq -r '.jobs[] | select(.started_at and .conclusion != "skipped") |
    "- \(.name) waited \((.started_at | fromdateiso8601) - (.created_at | fromdateiso8601))s"' ||
  echo "Queue times unavailable."

for family in iPhone iPad; do
  results=build/e2e/E2E.xcresult
  if [[ "$family" == iPad ]]; then results=build/e2e/E2E-iPad.xcresult; fi
  [[ -d "$results" ]] || continue
  echo
  echo "### $family E2E"
  xcrun xcresulttool get test-results summary --path "$results" |
    jq -r '((.finishTime - .startTime) | round) as $seconds |
      "\(.totalTestCount) tests in \($seconds / 60 | floor)m \($seconds % 60)s. \(.failedTests) failed, \(.skippedTests) skipped."' ||
    echo "Test totals unavailable."
  xcrun xcresulttool get test-results tests --path "$results" | jq -r '
    [.. | objects | select(.nodeType? == "Test Case") |
      [.children[]? | select(.nodeType == "Repetition")] as $runs |
      {test: .nodeIdentifier, recovered: (.result == "Passed" and any($runs[]; .result == "Failed")),
       retries: ([0, ($runs | length) - 1] | max),
       seconds: (([$runs[].durationInSeconds] | add) // .durationInSeconds // 0)}] |
    "Extra attempts · \(map(.retries) | add // 0)",
    (.[] | select(.recovered) | "- Passed on retry · `\(.test)`"),
    "", "Slowest tests including retries", "",
    (sort_by(-.seconds)[:5][] | "- \(.seconds | round)s \u00b7 `\(.test)`")' ||
    echo "Test timings unavailable."
done
