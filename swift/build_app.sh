#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
swift build -c release
APP="$ROOT/DevBox.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/DevBox "$APP/Contents/MacOS/DevBox"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$ROOT/../assets/images/logo.png" "$APP/Contents/Resources/DevBoxLogo.png"
codesign --force --deep --sign - "$APP" >/dev/null
echo "Built $APP"
