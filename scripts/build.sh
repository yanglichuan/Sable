#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

SDK="$(xcrun --show-sdk-path)"
TARGET="arm64-apple-macosx14.0"
APP="dist/Sable.app"
BIN="$APP/Contents/MacOS/Sable"

rm -rf /tmp/sable.iconset
mkdir -p /tmp/sable.iconset
sips -z 16 16 Resources/AppIcon.png --out /tmp/sable.iconset/icon_16x16.png >/dev/null
sips -z 32 32 Resources/AppIcon.png --out /tmp/sable.iconset/icon_16x16@2x.png >/dev/null
sips -z 32 32 Resources/AppIcon.png --out /tmp/sable.iconset/icon_32x32.png >/dev/null
sips -z 64 64 Resources/AppIcon.png --out /tmp/sable.iconset/icon_32x32@2x.png >/dev/null
sips -z 128 128 Resources/AppIcon.png --out /tmp/sable.iconset/icon_128x128.png >/dev/null
sips -z 256 256 Resources/AppIcon.png --out /tmp/sable.iconset/icon_128x128@2x.png >/dev/null
sips -z 256 256 Resources/AppIcon.png --out /tmp/sable.iconset/icon_256x256.png >/dev/null
sips -z 512 512 Resources/AppIcon.png --out /tmp/sable.iconset/icon_256x256@2x.png >/dev/null
sips -z 512 512 Resources/AppIcon.png --out /tmp/sable.iconset/icon_512x512.png >/dev/null
sips -z 1024 1024 Resources/AppIcon.png --out /tmp/sable.iconset/icon_512x512@2x.png >/dev/null
iconutil -c icns /tmp/sable.iconset -o /tmp/sable-AppIcon.icns

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp /tmp/sable-AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

swiftc -Osize -whole-module-optimization -parse-as-library \
  -sdk "$SDK" -target "$TARGET" \
  -Xlinker -dead_strip \
  -framework SwiftUI -framework AppKit -framework AVFoundation -framework AVKit \
  -framework AVFAudio -framework CoreGraphics -framework ImageIO \
  -framework UniformTypeIdentifiers -framework CoreMedia -framework QuartzCore \
  Sources/*.swift -o "$BIN"

strip -x -S "$BIN" || true
codesign --force --sign - "$APP"
echo "built $APP"
wc -c < "$BIN" | awk '{printf "binary %s bytes\n", $1}'
du -sh "$APP"
