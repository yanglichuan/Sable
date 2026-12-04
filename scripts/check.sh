#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
line="$(dist/Sable.app/Contents/MacOS/Sable --dump demo-media)"
printf '%s\n' "$line"
printf '%s\n' "$line" | grep -E 'images=(8|9)' >/dev/null
printf '%s\n' "$line" | grep -E 'audio=(1|2)' >/dev/null
echo "check ok"
