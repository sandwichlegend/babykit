#!/bin/bash
# Runs the Ask evals: each case in scripts/ask-evals/Cases.swift goes through the real Apple Intelligence Ask session on
# this Mac's on-device model, then numeric checks and Claude Opus 5.5 grade each answer.
# Uses synthetic logs on Apple Silicon with macOS 27 and Apple Intelligence enabled. Claude Code needs a login.
#
#   scripts/ask-evals.sh                            send synthetic replies to Opus, write build/ask-evals/results.json
#   scripts/ask-evals.sh --generate-only PATH       save on-device answers and checks without sending them to Opus
#   scripts/ask-evals.sh --case ID [--case ID] ...  run only those cases (judge controls always run)
#
# Exits 0 when every case and judge control passes, 1 when any fails, 2 when the run can't start or can't finish
# (model unavailable, bad case file, build failure). The JSON holds every question, answer, reference, check, and
# judge rationale.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/ask-evals.sh"
cd "$(dirname "$script")/.."

output=build/ask-evals/results.json
generate_only=false
case_args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --generate-only)
      generate_only=true
      shift
      ;;
    --case)
      [ $# -ge 2 ] || { echo "ask-evals: --case needs an id" >&2; exit 2; }
      case_args+=(--case "$2")
      shift 2
      ;;
    -h|--help)
      sed -n '2,12p' "$script" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    -*)
      echo "ask-evals: unknown option $1" >&2
      exit 2
      ;;
    *)
      output=$1
      shift
      ;;
  esac
done

if [ ! -f scripts/ask-evals/Cases.swift ]; then
  echo "ask-evals: scripts/ask-evals/Cases.swift is missing" >&2
  exit 2
fi

if [ "${GITHUB_ACTIONS:-}" = true ]; then
  scratch="${BABYLOG_CI_CACHE_DIR:-$HOME/Library/Caches/babylog-ci}/${RUNNER_NAME:-ci}/ask-evals-spm"
else
  scratch=build/ask-evals/spm
fi
work=build/ask-evals
mkdir -p "$work" "$(dirname "$output")"
report=$(mktemp "${output}.XXXXXX")
trap 'rm -f "$report"' EXIT

fail_without_results() {
  local reason=$1
  printf '{\n  "passed" : false,\n  "failures" : [\n    "%s"\n  ]\n}\n' "$reason" >"$report"
  mv "$report" "$output"
  echo "ask-evals: $reason" >&2
  echo "Results: $output"
  exit 2
}

if ! swift build --target BabylogCore --scratch-path "$scratch" >"$work/build.log" 2>&1; then
  cat "$work/build.log" >&2
  fail_without_results "swift build of BabylogCore failed"
fi

intelligence=App/iOS/Intelligence
sources=(
  scripts/ask-evals/*.swift
  Tests/BabylogCoreTests/Support.swift
  App/Shared/AppConfig.swift
  "$intelligence/AppleIntelligenceBackend.swift"
  "$intelligence/AskAnalyticsTools.swift"
  "$intelligence/AskPrompt.swift"
  "$intelligence/IntelligenceBoundary.swift"
  "$intelligence/StubIntelligenceBackend.swift"
)

binary="$work/ask-evals"
if ! swiftc -target arm64-apple-macosx27.0 -swift-version 6 -parse-as-library \
  -I "$scratch/debug" "$scratch/debug/BabylogCore.o" "${sources[@]}" -o "$binary" >"$work/compile.log" 2>&1; then
  cat "$work/compile.log" >&2
  fail_without_results "swiftc of the Ask eval runner failed"
fi

status=0
ASK_EVALS_COMMIT="$(git rev-parse HEAD 2>/dev/null || echo unknown)" \
  "$binary" --output "$report" ${case_args[@]+"${case_args[@]}"} || status=$?

[ -s "$report" ] || fail_without_results "runner exited with status $status without writing results"
if [ "$status" -ne 0 ] || "$generate_only"; then
  mv "$report" "$output"
  echo "Results: $output"
  exit "$status"
fi
python3 scripts/ask-evals/judge.py "$report" "$output"
