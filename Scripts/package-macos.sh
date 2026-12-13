#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/version.sh
app="dist/Drive Speed.app"
codesign --verify --deep --strict "$app"
[[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == "$version" ]]
arch="$(lipo -archs "$app/Contents/MacOS/DriveSpeed")"
[[ "$arch" == arm64 || "$arch" == x86_64 ]]
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Drive Speed.app"
ln -s /Applications "$stage/Applications"
image="dist/DriveSpeed-$version-macos-$arch.dmg"
hdiutil create -volname "Drive Speed $version" -srcfolder "$stage" -format UDZO -ov "$image"
hdiutil verify "$image"
