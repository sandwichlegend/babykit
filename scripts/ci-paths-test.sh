#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GITHUB_ACTIONS=true BABYLOG_DERIVED_DATA="$tmp/Dev products/"
source scripts/ci-paths.sh
cd "$tmp"
git init -q
git config user.name Fixture
git config user.email fixture@example.com
git config commit.gpgsign false
git config core.hooksPath /dev/null
mkdir -p Sources/BabylogCore
echo v1 >Sources/BabylogCore/Entry.swift
git add Sources
git commit -qm first

app="$tmp/Dev products/Build"
target=Intermediates.noindex/babylog.build
phone="$app/$target/DevDebug-iphonesimulator/BabylogCore-t.build"
watch="$app/$target/DevDebug-watchsimulator/BabylogCore-t.build"
standalone="$tmp/Dev products-Watch/Build/$target/DevDebug-watchsimulator/BabylogCore-t.build"
products="$app/Products/DevDebug-watchsimulator"
framework="$products/PackageFrameworks/BabylogCore.framework"
module="$products/BabylogCore.swiftmodule"

babylog_prepare_dev_cache
mkdir -p "$phone" "$watch" "$standalone" "$framework"
touch "$app/Products/Dev.xctestrun" "$phone/MangoImport.o" "$watch/MangoImport.o" "$standalone/Entry.o"
git commit --allow-empty -qm unrelated
babylog_prepare_dev_cache
test -f "$phone/MangoImport.o"
test -f "$watch/MangoImport.o"
test -f "$standalone/Entry.o"

echo v2 >Sources/BabylogCore/Entry.swift
git commit -qam changed
babylog_prepare_dev_cache
test ! -e "$phone/MangoImport.o"
test ! -e "$watch/MangoImport.o"
test ! -e "$standalone/Entry.o"
mkdir -p "$module" "$watch"
touch "$watch/stale.o"
babylog_prepare_dev_cache
test ! -e "$module"
test ! -e "$watch/stale.o"
test -d "$framework"
test -f "$app/Products/Dev.xctestrun"
echo "Dev cache branch switch and legacy Watch upgrade passed"
