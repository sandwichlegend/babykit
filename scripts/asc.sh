#!/usr/bin/env bash
# Calls the App Store Connect API: scripts/asc.sh METHOD PATH [JSON]. Prints the response body and fails on
# an HTTP error. The team's API key stays outside the repo, in ASC_ENV (default ~/.appstoreconnect/babykit.env).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"

env_file="${ASC_ENV:-$HOME/.appstoreconnect/babykit.env}"
if [[ -f "$env_file" ]]; then set -a; . "$env_file"; set +a; fi
if [[ -z "${ASC_KEY_ID:-}" || -z "${ASC_ISSUER_ID:-}" || ! -f "${ASC_KEY_PATH/#\~/$HOME}" ]]; then
  echo "asc: no App Store Connect API key. Make an Admin key at appstoreconnect.apple.com > Users and Access > Integrations > App Store Connect API, save the .p8 under ~/.appstoreconnect/private_keys/, and put ASC_KEY_ID, ASC_ISSUER_ID, and ASC_KEY_PATH in $env_file." >&2
  exit 1
fi

bin="$root/build/asc"
if [[ ! -x "$bin" || "$root/scripts/asc.swift" -nt "$bin" ]]; then
  mkdir -p "$root/build"
  xcrun swiftc -O "$root/scripts/asc.swift" -o "$bin"
fi
exec "$bin" "$@"
