#!/usr/bin/env bash
# Builds this checkout as Babylog R2, Ad Hoc signed, uploads it to Cloudflare R2, and prints an https link. Open the
# link on a registered iPhone and tap Install. No TestFlight, no App Store Connect processing.
# Babylog R2 installs next to babylog Dev and syncs Dev's iCloud data. Each link replaces the previous R2 build.
# (iOS won't let an Ad Hoc build replace an app TestFlight installed, so it can't reuse Dev's bundle ID.)
# Uncommitted changes are included. R2 settings live in ~/.babylog/r2.env (BABYLOG_R2_ENV overrides); see the
# "Install links" section of docs/testflight.md for the one-time setup.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

fail() { printf '\ninstall-link: %s\n' "$*" >&2; exit 1; }

env_file="${BABYLOG_R2_ENV:-$HOME/.babylog/r2.env}"
[[ -f "$env_file" ]] || fail "$env_file is missing. Set up R2 per the \"Install links\" section of docs/testflight.md."
set -a; . "$env_file"; set +a
for var in R2_ACCOUNT_ID R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY R2_BUCKET R2_PUBLIC_URL; do
  [[ -n "${!var:-}" ]] || fail "$env_file doesn't set $var."
done

put() { # put <file> <key> <content type>
  curl -fsS --aws-sigv4 "aws:amz:auto:s3" --user "$R2_ACCESS_KEY_ID:$R2_SECRET_ACCESS_KEY" \
    -H "Content-Type: $3" -T "$1" "https://$R2_ACCOUNT_ID.r2.cloudflarestorage.com/$R2_BUCKET/$2" >/dev/null ||
    fail "Uploading $2 to R2 bucket $R2_BUCKET failed. Check the keys in $env_file."
}

scripts/testflight.sh --channel r2 --adhoc

out="$root/build/testflight/r2-adhoc"
ipa="$(find "$out/export" -maxdepth 1 -name '*.ipa' | head -n 1)"
info="$(find "$out/babylog.xcarchive/Products/Applications" -maxdepth 1 -name '*.app' | head -n 1)/Info.plist"
plist() { plutil -extract "$1" raw -o - "$info"; }
bundle_id="$(plist CFBundleIdentifier)"
version="$(plist CFBundleShortVersionString)"
build="$(plist CFBundleVersion)"
name="$(plist CFBundleDisplayName 2>/dev/null || plist CFBundleName)"
branch="$(git rev-parse --abbrev-ref HEAD)"
commit="$(git rev-parse --short HEAD)"
git diff --quiet HEAD || commit+=" + uncommitted changes"

# The random part keeps a link from being guessed. The .ipa still installs only on registered devices.
prefix="builds/$build-$(openssl rand -hex 8)"
base="${R2_PUBLIC_URL%/}/$prefix"
escape() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g' <<<"$1"; }
manifest_url="$(jq -rn --arg u "$base/manifest.plist" '$u | @uri')"

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cat >"$stage/manifest.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>items</key>
  <array>
    <dict>
      <key>assets</key>
      <array>
        <dict>
          <key>kind</key><string>software-package</string>
          <key>url</key><string>$(escape "$base/babylog.ipa")</string>
        </dict>
      </array>
      <key>metadata</key>
      <dict>
        <key>bundle-identifier</key><string>$(escape "$bundle_id")</string>
        <key>bundle-version</key><string>$(escape "$version")</string>
        <key>kind</key><string>software</string>
        <key>title</key><string>$(escape "$name")</string>
      </dict>
    </dict>
  </array>
</dict>
</plist>
EOF
cat >"$stage/index.html" <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="format-detection" content="telephone=no">
<title>Install $(escape "$name") $(escape "$build")</title>
<style>
  body { font: 17px -apple-system, system-ui, sans-serif; max-width: 30rem; margin: 3rem auto; padding: 0 1.25rem; color: #1c1c1e; }
  a.install { display: block; margin: 2rem 0 1rem; padding: 1rem; border-radius: 14px; background: #0a84ff; color: #fff; text-align: center; font-weight: 600; text-decoration: none; }
  dt { color: #6e6e73; font-size: 14px; margin-top: .75rem; }
  dd { margin: 0; word-break: break-word; }
  @media (prefers-color-scheme: dark) { body { background: #000; color: #f2f2f7; } dt { color: #98989d; } }
</style>
</head>
<body>
<h1>$(escape "$name")</h1>
<dl>
  <dt>Branch</dt><dd>$(escape "$branch")</dd>
  <dt>Commit</dt><dd>$(escape "$commit")</dd>
  <dt>Build</dt><dd>$(escape "$version") ($(escape "$build"))</dd>
</dl>
<a class="install" href="itms-services://?action=download-manifest&amp;url=$manifest_url">Install</a>
<p>Installs next to BabyKit Dev and syncs the same iCloud data. Replaces any earlier $(escape "$name") build.</p>
</body>
</html>
EOF

put "$ipa" "$prefix/babylog.ipa" application/octet-stream
put "$stage/manifest.plist" "$prefix/manifest.plist" application/xml
put "$stage/index.html" "$prefix/index.html" "text/html; charset=utf-8"
echo "Install link: $base/index.html"
