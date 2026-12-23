#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

fixture=Tests/BabylogCoreTests/Fixtures/lock-screen-glance.png
check=scripts/check-lock-screen-glance.sh
if [[ -n "${1:-}" ]] && git diff --quiet --merge-base "$1" -- "$fixture" "$check" scripts/lock-screen-glance-{ocr.swift,test.sh}; then
  exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp"/{scripts,App/Widgets} "$tmp/$(dirname "$fixture")"
cp "$check" scripts/lock-screen-glance-ocr.swift "$tmp/scripts/"
cp "$fixture" "$tmp/$fixture"

swift - "$fixture" "$tmp" <<'SWIFT'
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil)!
let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
func sample(_ name: String, covering mask: CGRect) {
    let ctx = CGContext(data: nil, width: 324, height: 144, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: 324, height: 144))
    ctx.setFillColor(CGColor(gray: 0.2, alpha: 1))
    ctx.fill(mask)
    let url = URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent(name)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dest))
}
sample("blank.png", covering: CGRect(x: 0, y: 0, width: 324, height: 144))
sample("missing.png", covering: CGRect(x: 0, y: 52, width: 324, height: 34))
sample("fresh.png", covering: CGRect(x: 0, y: 0, width: 2, height: 2))
SWIFT

reject() {
  local message=$1 output
  shift
  if output=$("$check" "$@" 2>&1) || [[ "$output" != *"$message"* ]]; then
    echo "Expected '$message' for $*, got $output" >&2
    exit 1
  fi
}

cd "$tmp"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
git init -q
git config user.name Fixture
git config user.email fixture@example.com
git config commit.gpgsign false
git config core.hooksPath /dev/null
widget=App/Widgets/GlanceWidget.swift
echo "// original" >"$widget"
git add .
git commit -qm base
base=$(git rev-parse HEAD)

echo "unrelated" >README.md
[[ $("$check" "$base") == *skipped* ]]
echo "// changed" >>"$widget"
reject "unchanged" "$base"
reject "visible Feed" --extract blank.png --rect 0,0,324,144
git diff --exit-code -- "$fixture"
cp missing.png "$fixture"
reject "visible Diaper" "$base"
"$check" --extract fresh.png --rect 0,0,324,144
git commit -qam "Capture changed widget"
"$check" "$base"
echo "// later change" >>"$widget"
git commit -qam "Edit widget again"
reject "after the screenshot" "$base"
echo "Lock Screen At a glance evidence tests passed"
