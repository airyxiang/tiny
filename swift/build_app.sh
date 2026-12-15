#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
swift build -c release --product Tiny
APP="$ROOT/Tiny.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Tiny "$APP/Contents/MacOS/Tiny"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/tiny_logo.png "$APP/Contents/Resources/tiny_logo.png"

# Package the same upper-right mark used by AppDelegate.statusIcon().
ICONSET=".build/Tiny.iconset"
mkdir -p "$ICONSET"
sips --cropToHeightWidth 440 440 --cropOffset 51 1222 Resources/tiny_logo.png --out .build/Tiny.png >/dev/null
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" .build/Tiny.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" .build/Tiny.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Tiny.icns"
codesign --force --deep --sign - "$APP" >/dev/null
echo "Built $APP"
