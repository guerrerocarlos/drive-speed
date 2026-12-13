#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source Scripts/version.sh
if [[ $# == 0 ]]; then set -- -c release; fi
swift build "$@"
app="dist/Drive Speed.app"
icons=".build/DriveSpeed.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
cp .build/release/DriveSpeed "$app/Contents/MacOS/DriveSpeed.new"
mv "$app/Contents/MacOS/DriveSpeed.new" "$app/Contents/MacOS/DriveSpeed"
cp Scripts/Info.plist "$app/Contents/"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
swift Scripts/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/DriveSpeed.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app"
