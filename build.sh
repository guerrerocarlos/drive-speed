#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
app="dist/Drive Speed.app"
icons=".build/DriveSpeed.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
cp .build/release/DriveSpeed "$app/Contents/MacOS/"
cp Scripts/Info.plist "$app/Contents/"
swift Scripts/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/DriveSpeed.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app"
