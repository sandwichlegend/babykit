#!/bin/bash
# Usage:
#   scripts/check-cloudkit-schema.sh [base-ref]
#     Fails when App/CloudKit/schema.ckdb drops or changes anything that <base-ref> has
#     (default: where HEAD forked from origin/main, else HEAD).
#   scripts/check-cloudkit-schema.sh --covered-by <required.ckdb> <actual.ckdb>
#     Fails when <actual.ckdb> is missing or retypes anything <required.ckdb> defines.
set -euo pipefail

schema=App/CloudKit/schema.ckdb
mode=git
base=""
required_file=""
actual_file=""
if [ "${1:-}" = "--covered-by" ]; then
  [ $# -eq 3 ] || { echo "Usage: scripts/check-cloudkit-schema.sh --covered-by <required.ckdb> <actual.ckdb>" >&2; exit 2; }
  mode=files
  required_file="$2"
  actual_file="$3"
else
  cd "$(dirname "$0")/.."
  base="${1:-}"
  if [ -z "$base" ]; then
    base="$(git merge-base HEAD origin/main 2>/dev/null)" || base=HEAD
  fi
fi

# Prints one line per record type ("Type") and per field ("Type<TAB>field<TAB>type").
# Index keywords are dropped because indexes can change in Production. ENCRYPTED stays part of the type.
fields() {
  awk '
    function unquote(s) { gsub(/"/, "", s); return s }
    /^[[:space:]]*RECORD TYPE/ {
      line = $0
      sub(/^[[:space:]]*RECORD TYPE[[:space:]]+/, "", line)
      sub(/[[:space:]]*\($/, "", line)
      type = unquote(line)
      print type
      next
    }
    /^[[:space:]]*\);/ { type = ""; next }
    type == "" { next }
    {
      line = $0
      sub(/,[[:space:]]*$/, "", line)
      sub(/^[[:space:]]+/, "", line)
      if (line == "" || line ~ /^GRANT /) next
      if (line ~ /^"/) {
        name = substr(line, 2)
        name = substr(name, 1, index(name, "\"") - 1)
        rest = substr(line, length(name) + 3)
      } else {
        name = line
        sub(/[[:space:]].*/, "", name)
        rest = substr(line, length(name) + 1)
      }
      if (name ~ /^___/) next
      gsub(/[[:space:]](QUERYABLE|SORTABLE|SEARCHABLE)/, "", rest)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", rest)
      gsub(/[[:space:]]+/, " ", rest)
      print type "\t" name "\t" rest
    }
  '
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if [ "$mode" = files ]; then
  fields <"$required_file" >"$work/base"
  fields <"$actual_file" >"$work/head"
else
  if git cat-file -e "$base:$schema" 2>/dev/null; then
    git show "$base:$schema" | fields >"$work/base"
  else
    echo "No $schema at $base; treating its schema as empty."
    : >"$work/base"
  fi
  fields <"$schema" >"$work/head"
fi

awk -F'\t' '
  FILENAME == ARGV[1] { base[$1 FS $2] = $3; if (NF == 1) baseTypes[$1] = 1; next }
  { head[$1 FS $2] = $3; if (NF == 1) headTypes[$1] = 1 }
  END {
    for (t in baseTypes) if (!(t in headTypes)) { print "removed record type " t; bad++ }
    for (k in base) {
      split(k, p, FS)
      if (p[2] == "" || !(p[1] in headTypes)) continue
      if (!(k in head)) { print "removed field " p[1] "." p[2] " (" base[k] ")"; bad++ }
      else if (head[k] != base[k]) { print "changed field " p[1] "." p[2] ": " base[k] " -> " head[k]; bad++ }
    }
    for (t in headTypes) if (!(t in baseTypes)) print "added record type " t
    for (k in head) {
      split(k, p, FS)
      if (p[2] != "" && (p[1] in baseTypes) && !(k in base)) print "added field " p[1] "." p[2] " (" head[k] ")"
    }
    exit bad > 0
  }
' "$work/base" "$work/head" | sort >"$work/diff" || status=$?

if [ "$mode" = files ]; then
  if [ "${status:-0}" -ne 0 ]; then
    grep -v '^added ' "$work/diff" | sed -e 's/^removed /missing /' -e 's/^changed /mismatched /' -e 's/^/  /' >&2
    exit 1
  fi
  exit 0
fi

if [ "${status:-0}" -ne 0 ]; then
  echo "CloudKit schema change is not additive against $base. Production schemas are append-only:" >&2
  grep -v '^added ' "$work/diff" | sed 's/^/  /' >&2
  exit 1
fi
if [ -s "$work/diff" ]; then
  echo "Additive CloudKit schema changes detected; deploy to CloudKit Console Production before promoting Nightly:"
  sed 's/^/  /' "$work/diff"
else
  echo "CloudKit schema unchanged against $base."
fi
