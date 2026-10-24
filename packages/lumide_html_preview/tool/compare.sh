#!/bin/bash
# Renders SITE_DIR/index.html with Chrome and with the fluffy engine at the
# same viewport and writes chrome.png, fluffy.png and side.png beside it.
#   tool/compare.sh SITE_DIR [WIDTH] [HEIGHT] [full]
set -euo pipefail
dir=$(realpath "$1")
width=${2:-1280}
height=${3:-800}
full=${4:-}
here=$(cd "$(dirname "$0")/.." && pwd)
page="$dir/index.html"
shoot() {
  timeout 40 google-chrome --headless=new --disable-gpu --no-sandbox \
    --hide-scrollbars --force-device-scale-factor=1 "$@" \
    --screenshot="$dir/chrome.png" --window-size="$width,$height" \
    "file://$page" >/dev/null 2>&1 || true
}
rm -f "$dir/chrome.png"
shoot --virtual-time-budget=4000
# Pages with endless timers never finish under virtual time.
[ -f "$dir/chrome.png" ] || shoot --timeout=4000
cd "$here"
SHOT_HTML="$page" SHOT_OUT="$dir/fluffy.png" SHOT_W="$width" SHOT_H="$height" \
  SHOT_FULL="$([ "$full" = full ] && echo 1 || echo 0)" \
  flutter test tool/shot_test.dart 2>&1 | grep -E "^(Shell: )?(SHOT|BOX|CONSOLE|REPORT)|Error|Exception" || true
python3 "$here/tool/side_by_side.py" "$dir"
