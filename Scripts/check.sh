#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test
swift test -c release
./Scripts/build.sh
app=dist/GomiClean.app
widget="$app/Contents/PlugIns/GomiCleanWidget.appex"
test -x "$widget/Contents/MacOS/GomiCleanWidget"
test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$widget/Contents/Info.plist")" = com.apple.widgetkit-extension
for key in CFBundleVersion CFBundleShortVersionString; do
    test "$(plutil -extract "$key" raw "$widget/Contents/Info.plist")" = "$(plutil -extract "$key" raw "$app/Contents/Info.plist")"
done
codesign --verify --strict "$widget"
