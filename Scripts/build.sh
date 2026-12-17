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
codesign --force --sign - --options runtime "$app"
codesign --verify --strict --verbose=2 "$app"
echo "$PWD/$app"
