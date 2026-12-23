#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

fixture=Tests/BabylogCoreTests/Fixtures/lock-screen-glance.png
ocr=scripts/lock-screen-glance-ocr.swift
widget_paths=(
  'App/Widgets/*.swift'
  App/Shared/KindStyle.swift App/Shared/KindIcons.xcassets/
  Sources/BabylogCore/Store/BabyLog+HandsFree.swift
  Sources/BabylogCore/QuickActions/{ActivityWidget,GlanceItems}.swift
)

case "${1:-}" in
  --validate) swift "$ocr" --validate "${2:-$fixture}"; exit ;;
  --extract)
    shift
    swift "$ocr" --extract "$fixture" "$@"
    exit ;;
  -h|--help)
    echo "Usage: $0 [base-ref] | --validate [crop.png] | --extract screenshot.png [--rect x,y,w,h] [--output crop.png]"
    exit ;;
esac

base=$(git merge-base HEAD "${1:-origin/main}")
changed=$(git diff --name-only --no-renames "$base" -- "${widget_paths[@]}")
new=$(git ls-files --others --exclude-standard -- "${widget_paths[@]}")
checks=$(git diff --name-only "$base" -- "$fixture" "$ocr" scripts/{check-lock-screen-glance,lock-screen-glance-test}.sh)

stale() {
  echo "Lock Screen At a glance evidence is stale: $1" >&2
  echo "Capture the placed widget with the English week seed and run:" >&2
  echo "  scripts/check-lock-screen-glance.sh --extract <screenshot.png>" >&2
  exit 1
}

if [[ -n "$changed$new" ]]; then
  [[ -f "$fixture" ]] || stale "missing $fixture"
  blob=$(git hash-object "$fixture")
  if [[ "$(git rev-parse --verify -q "$base:$fixture" || true)" == "$blob" ]]; then
    stale "the screenshot is unchanged since $base"
  fi
  if [[ "$(git rev-parse --verify -q "HEAD:$fixture" || true)" == "$blob" ]]; then
    capture=$(git log -1 --format=%H -- "$fixture")
    if [[ -n "$new" ]] || ! git diff --quiet "$capture" -- "${widget_paths[@]}"; then
      stale "widget code changed after the screenshot in $capture"
    fi
  fi
elif [[ -z "$checks" ]]; then
  echo "Lock Screen At a glance evidence check skipped: no widget changes."
  exit 0
fi

swift "$ocr" --validate "$fixture"
