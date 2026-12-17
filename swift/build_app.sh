#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
swift build -c release --product Tiny
APP="${TINY_BUILD_DIR:-$ROOT}/Tiny.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Tiny "$APP/Contents/MacOS/Tiny"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/tiny_logo.png "$APP/Contents/Resources/tiny_logo.png"

revision="$(git rev-parse --short HEAD 2>/dev/null || echo dev)"
if [[ -n "$(git status --porcelain -- . 2>/dev/null)" ]]; then
    revision="${revision}+dirty"
fi
echo "$(date '+%Y-%m-%d %H:%M:%S %z') · $revision" > "$APP/Contents/Resources/TinyBuild.txt"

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
identity="${TINY_SIGN_IDENTITY:-Apple Development}"
mkdir -p "$APP/Contents/Frameworks"
framework="$APP/Contents/Frameworks/SQLCipher.framework"
ditto .build/release/SQLCipher.framework "$framework"
license="$APP/Contents/Resources/SQLCipher-LICENSE.md"
if [[ -f "$license" && ! -w "$license" ]]; then
    chmod u+w "$license"
fi
cp .build/checkouts/SQLCipher.swift/LICENSE.md "$license"
codesign --force --sign "$identity" "$framework"
codesign --force --options runtime --entitlements Resources/Tiny.entitlements --sign "$identity" "$APP" >/dev/null
codesign --verify --strict --deep "$APP"
if [[ "$identity" != "-" ]]; then
    codesign --verify -R='anchor apple generic and identifier "com.airyxiang.tiny"' "$APP"
fi
echo "Built $APP"
