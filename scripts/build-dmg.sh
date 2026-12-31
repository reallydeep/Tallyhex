#!/bin/bash
# Builds the download: a disk image that runs on Apple silicon and Intel, and its checksum.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(cat VERSION)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir -p dist "$work/disk"
scripts/build-app.sh "$work/disk" --arch arm64 --arch x86_64
ln -s /Applications "$work/disk/Applications"
hdiutil create -quiet -ov -volname "Tallyhex $version" -srcfolder "$work/disk" -format UDZO "dist/Tallyhex-$version.dmg"
(cd dist && shasum -a 256 "Tallyhex-$version.dmg" | tee "Tallyhex-$version.dmg.sha256")

# The website shows the same version and checksum.
sum="$(cut -d' ' -f1 "dist/Tallyhex-$version.dmg.sha256")"
sed -i '' -E -e "s|(id=\"checksum\">)[^<]*|\1$sum|" -e "s|(id=\"version\">)[^<]*|\1$version|" site/index.html
