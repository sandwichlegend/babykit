#!/bin/bash
# Rewrites the String Catalog from the strings the app's source uses.
# Run it after scripts/test.sh, which produces the build this reads.
set -euo pipefail
cd "$(dirname "$0")/.."

strings=()
while IFS= read -r file; do
  strings+=(--stringsdata "$file")
done < <(find build/DerivedData/Build/Intermediates.noindex/babylog.build -name '*.stringsdata')

if [ ${#strings[@]} -eq 0 ]; then
  echo "No build found. Run scripts/test.sh first." >&2
  exit 1
fi

xcrun xcstringstool sync App/iOS/Localizable.xcstrings "${strings[@]}"
