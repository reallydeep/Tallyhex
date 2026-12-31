#!/bin/bash
# Builds Tallyhex.app. Used by the Homebrew formula and by scripts/build-dmg.sh.
# Usage: scripts/build-app.sh <output folder> [extra "swift build" flags, such as --arch arm64 --arch x86_64]
set -euo pipefail
cd "$(dirname "$0")/.."
out="$1"; shift
app="$out/Tallyhex.app"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

swift build -c release --product Tallyhex "$@"
binary="$(swift build -c release --product Tallyhex "$@" --show-bin-path)/Tallyhex"
swift packaging/icon.swift "$work/Tallyhex.iconset"
iconutil --convert icns "$work/Tallyhex.iconset" --output "$work/Tallyhex.icns"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Tallyhex"
strip -S -x "$app/Contents/MacOS/Tallyhex" 2>/dev/null # drops debug records, which hold folder names from this Mac
cp "$work/Tallyhex.icns" LICENSE "$app/Contents/Resources/"
sed "s/VERSION/$(cat VERSION)/" packaging/Info.plist > "$app/Contents/Info.plist"

# Signed for this Mac only. Without a paid Apple account, macOS asks before the first launch of a download.
codesign --force --sign - --options runtime "$app"
codesign --verify --strict "$app"
echo "Built $app"
