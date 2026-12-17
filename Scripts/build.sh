#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product GomiClean
bin="$(swift build -c release --show-bin-path)/GomiClean"
app="dist/GomiClean.app"
icons=".build/GomiClean.iconset"
mkdir -p "$icons" "$app/Contents/MacOS" "$app/Contents/Resources"
for side in 16 32 128 256 512; do
    sips -s format png -z "$side" "$side" Resources/GomiClean.png \
        --out "$icons/icon_${side}x${side}.png" >/dev/null
    sips -s format png -z "$((2*side))" "$((2*side))" Resources/GomiClean.png \
        --out "$icons/icon_${side}x${side}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/GomiClean.icns"
install -m 755 "$bin" "$app/Contents/MacOS/GomiClean"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
# Build the isolated WidgetKit extension with just the sampler and card.
widget="$app/Contents/PlugIns/GomiCleanWidget.appex"
mkdir -p "$widget/Contents/MacOS"
swiftc -O -swift-version 6 -parse-as-library -application-extension -D WIDGET \
    -target "$(uname -m)-apple-macos14.0" -module-name GomiCleanWidget \
    Widget/GomiCleanWidget.swift Sources/GomiCleanCore/Metrics.swift Sources/GomiClean/StatusCard.swift \
    -o "$widget/Contents/MacOS/GomiCleanWidget"
info="$widget/Contents/Info.plist"
install -m 644 Widget/Info.plist "$info"
for key in CFBundleShortVersionString CFBundleVersion; do
    plutil -insert "$key" -string "$(plutil -extract "$key" raw Resources/Info.plist)" "$info"
done
plutil -lint "$info"
identity="${SIGNING_IDENTITY:--}"
codesign --force --sign "$identity" --options runtime --entitlements Widget/Widget.entitlements "$widget"
codesign --force --sign "$identity" --options runtime "$app"
codesign --verify --deep --strict --verbose=2 "$app"
echo "$PWD/$app"
