#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SDK="$(xcrun --show-sdk-path)"
TARGET="arm64-apple-macosx14.0"
swiftc -O -sdk "$SDK" -target "$TARGET" \
  -framework CoreGraphics -framework ImageIO -framework UniformTypeIdentifiers \
  scripts/render_demo.swift -o /tmp/sable-render-demo
/tmp/sable-render-demo
python3 scripts/render_audio.py
if command -v ffmpeg >/dev/null 2>&1; then
  ffmpeg -y -loglevel error -i "demo-media/木琴.wav" -c:a aac -b:a 160k "demo-media/木琴.m4a"
  rm -f "demo-media/木琴.wav"
  ffmpeg -y -loglevel error -framerate 12 -start_number 1 -i /tmp/sable-frames/%02d.png \
    -c:v libx264 -pix_fmt yuv420p -movflags +faststart "demo-media/光缝.mp4"
  ffmpeg -y -loglevel error -framerate 10 -start_number 1 -i /tmp/sable-gif/%02d.png \
    -loop 0 "demo-media/灯火.gif"
fi
rm -rf /tmp/sable-frames /tmp/sable-gif
echo "demo ready"
