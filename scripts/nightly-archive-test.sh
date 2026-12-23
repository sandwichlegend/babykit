#!/bin/bash
# Exercise the Nightly handoff without a signing identity, a simulator, or an upload.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/scripts" "$tmp/bin"
cp scripts/{ci.sh,ci-paths.sh,testflight.sh} "$tmp/scripts"
cd "$tmp"
unset CI_BASE_REF BABYLOG_NIGHTLY_E2E BABYLOG_NIGHTLY_ARCHIVE_JOBS
export PATH="$tmp/bin:$PATH" ASC_ENV="$tmp/asc.env" BUILD_NUMBER=123.4 GITHUB_STEP_SUMMARY="$tmp/summary"
echo 'ASC_KEY_PATH=test ASC_KEY_ID=test ASC_ISSUER_ID=test' > "$ASC_ENV"
for script in lint test check-cloudkit-schema signing; do
  printf '#!/bin/bash\nexit 0\n' >"scripts/$script.sh"
done
cat >scripts/e2e-test.sh <<'EOF'
#!/bin/bash
echo "$*" >testing
for i in {1..100}; do
  if [[ -f archiving ]]; then exit "${E2E_STATUS:-0}"; fi
  sleep 0.05
done
exit 99
EOF
cat >bin/xcodebuild <<'EOF'
#!/bin/bash
set -eu
case " $* " in
  *" -showBuildSettings "*)
    echo '[{"buildSettings":{"WRAPPER_EXTENSION":"app","PLATFORM_NAME":"iphoneos","PRODUCT_BUNDLE_IDENTIFIER":"fixture","PROVISIONING_PROFILE_SPECIFIER":"profile","DEVELOPMENT_TEAM":"team"}}]' ;;
  *" archive "*)
    echo " $* " >archive-args
    touch archiving
    for i in {1..100}; do
      [[ ! -f testing ]] || break
      sleep 0.05
    done
    [[ -f testing ]] || exit 98
    mkdir -p build/testflight/prod/babylog.xcarchive/Products/Applications/fixture.app
    echo "$BUILD_NUMBER" >version
    exit "${ARCHIVE_STATUS:-0}" ;;
  *" -exportArchive "*) echo exported >>exports ;;
  *) exit 1 ;;
esac
EOF
cat >bin/plutil <<'EOF'
#!/bin/bash
case "$2" in
  CFBundleIdentifier) echo fixture ;;
  CFBundleVersion) cat version ;;
  ITSAppUsesNonExemptEncryption) echo false ;;
esac
EOF
cat >scripts/asc.sh <<'EOF'
#!/bin/bash
echo '{"data":[{"id":"1","attributes":{"bundleId":"fixture","processingState":"VALID"}}]}'
EOF
echo 'echo "Authority=Apple Distribution: fixture"' >bin/codesign
echo 'echo "${REVISION:-first}"' >bin/git
chmod +x bin/* scripts/*.sh

expect_failure() {
  if "$@" >failure.log 2>&1; then echo "Unexpected success: $*" >&2; exit 1; fi
  test ! -e exports
}
upload() { scripts/testflight.sh --channel prod --upload-archive; }
expect_failure upload
BABYLOG_NIGHTLY_ARCHIVE_JOBS=bogus expect_failure scripts/testflight.sh --channel prod --archive-only
grep -Fq 'Invalid archive job limit' failure.log
BABYLOG_NIGHTLY_ARCHIVE_JOBS=default ARCHIVE_STATUS=65 expect_failure scripts/ci.sh --nightly
expect_failure upload
grep -qx -- '--test-without-building --changed-since ' testing
grep -Fq 'Nightly E2E gate: **full**' summary
grep -Fq ' -jobs 2 ' archive-args
rm -f testing archiving
BABYLOG_NIGHTLY_E2E=critical E2E_STATUS=42 expect_failure scripts/ci.sh --nightly
grep -q -- ' --smoke$' testing
grep -Fq 'Nightly E2E gate: **critical**' summary
grep -Fq 'Archive jobs **2**' summary
grep -Fq ' -jobs 2 ' archive-args
expect_failure upload
rm -f testing archiving
BABYLOG_NIGHTLY_E2E=critical BABYLOG_NIGHTLY_ARCHIVE_JOBS=default scripts/ci.sh --nightly
if grep -Fq ' -jobs ' archive-args; then echo "Expected Xcode to choose the job count"; exit 1; fi
grep -q -- ' --smoke$' testing
test ! -e exports
REVISION=other expect_failure upload
BUILD_NUMBER=999 expect_failure upload
upload
test "$(cat exports)" = exported
grep -q 'App Store Connect wait' summary
echo "Nightly overlap, failure gates, archive identity and upload passed"
