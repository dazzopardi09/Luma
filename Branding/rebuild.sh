#!/bin/bash
# Optional only. Installation uses the supplied original icon.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/environment.sh
work=$(mktemp -d "$PWD/.build/art-XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/Icon.app"
xcrun --sdk macosx swiftc Branding/Icon.swift -o "$work/Render"
"$work/Render" "$work"
xcrun actool --compile "$work/Icon.app" --platform appletvos --target-device tv \
    --minimum-deployment-target 18.0 --app-icon Luma --output-partial-info-plist "$work/icons.plist" \
    --output-format human-readable-text "$work/Luma.xcassets"
cp "$work/icons.plist" "$work/Icon.app/Info.plist"
plutil -insert UIDeviceFamily -json '[3]' "$work/Icon.app/Info.plist"
python3 -B Tests/Icon.py "$work/Icon.app"
cp "$work/Icon.app/Assets.car" Branding/Assets.car
shasum -a 256 Branding/Assets.car
