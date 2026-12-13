#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/version.sh
app="dist/Drive Speed.app"
codesign --verify --deep --strict "$app"
[[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == "$version" ]]
arch="$(lipo -archs "$app/Contents/MacOS/DriveSpeed")"
[[ "$arch" == arm64 || "$arch" == x86_64 ]]
# Archive the same signed bundle for Homebrew without mounting a disk image.
archive="dist/DriveSpeed-$version-macos-$arch.tar.gz"
COPYFILE_DISABLE=1 tar -czf "$archive" -C dist "Drive Speed.app"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
tar -xzf "$archive" -C "$stage"
codesign --verify --deep --strict "$stage/Drive Speed.app"
cmp "$app/Contents/MacOS/DriveSpeed" "$stage/Drive Speed.app/Contents/MacOS/DriveSpeed"
ln -s /Applications "$stage/Applications"
image="dist/DriveSpeed-$version-macos-$arch.dmg"
hdiutil create -volname "Drive Speed $version" -srcfolder "$stage" -format UDZO -ov "$image"
hdiutil verify "$image"
