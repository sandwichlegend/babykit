#!/bin/bash
# Captures one screen in light and dark, at the default text size and at XXXL, into build/shots/<name>/.
#   screenshot-set.sh <agent-device> <bundle-id> <name> [step ...]
# Each step is one agent-device command, quoted, that leads from a relaunched Home to the screen:
#   screenshot-set.sh "$AD" "$APP" settings-trash 'press label="Settings" --settle' 'press label="Trash" --settle'
set -euo pipefail
if [ $# -lt 3 ]; then
  sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 64
fi
ad=$1 bundle=$2 name=$3
shift 3
cd "$(git rev-parse --show-toplevel)"
out="build/shots/$name"
mkdir -p "$out"

restore() {
  "$ad" settings appearance light >/dev/null
  "$ad" settings text-size large >/dev/null
}
trap restore EXIT

for appearance in light dark; do
  for size in large extra-extra-extra-large; do
    "$ad" settings appearance "$appearance" >/dev/null
    "$ad" settings text-size "$size" >/dev/null
    "$ad" open "$bundle" --relaunch >/dev/null
    for step in "$@"; do
      eval "args=($step)"
      "$ad" "${args[@]}" >/dev/null
    done
    label=$([ "$size" = large ] && echo default || echo xxxl)
    "$ad" screenshot "$out/$appearance-$label.png" --pixel-density 2 --normalize-status-bar >/dev/null
    echo "$out/$appearance-$label.png"
  done
done
