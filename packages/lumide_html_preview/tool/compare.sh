#!/bin/bash
# Renders SITE_DIR/index.html with Chrome and with the fluffy engine at the
# same viewport and writes chrome.png, fluffy.png and side.png beside it.
#   tool/compare.sh SITE_DIR [WIDTH] [HEIGHT] [full]
# SHOT_NET=0 keeps both browsers offline, so a saved page renders the same
# from one run to the next. SHOT_HTTP=1 serves the folder to Chrome from a
# server on loopback instead of file://, where Chrome refuses module scripts
# and fetches the engine runs.
set -euo pipefail
dir=$(realpath "$1")
width=${2:-1280}
height=${3:-800}
full=${4:-}
here=$(cd "$(dirname "$0")/.." && pwd)
page="$dir/index.html"
url="file://$page"
except=""
server=""
stop_server() { [ -z "$server" ] || kill "$server" 2>/dev/null || true; }
trap stop_server EXIT
if [ "${SHOT_HTTP:-0}" = 1 ]; then
  port=$(python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
  python3 -I -m http.server "$port" --bind 127.0.0.1 --directory "$dir" >/dev/null 2>&1 &
  server=$!
  for _ in $(seq 50); do
    curl -s -o /dev/null "http://127.0.0.1:$port/" && break
    sleep 0.1
  done
  url="http://127.0.0.1:$port/index.html"
  except=", EXCLUDE 127.0.0.1"
fi
offline=()
[ "${SHOT_NET:-1}" = 0 ] && offline=(--host-resolver-rules="MAP * ~NOTFOUND$except")
shoot() {
  env -u DISPLAY timeout 40 google-chrome --headless=new --disable-gpu --no-sandbox \
    --hide-scrollbars --force-device-scale-factor=1 "${offline[@]}" "$@" \
    --screenshot="$dir/chrome.png" --window-size="$width,$height" \
    "$url" >/dev/null 2>&1 || true
}
rm -f "$dir/chrome.png"
shoot --virtual-time-budget=4000
# Pages with endless timers never finish under virtual time.
[ -f "$dir/chrome.png" ] || shoot --timeout=4000
stop_server
server=""
cd "$here"
SHOT_HTML="$page" SHOT_OUT="$dir/fluffy.png" SHOT_W="$width" SHOT_H="$height" \
  SHOT_FULL="$([ "$full" = full ] && echo 1 || echo 0)" \
  flutter test tool/shot_test.dart 2>&1 | grep -E "^(Shell: )?(SHOT|BOX|CONSOLE|REPORT)|Error|Exception" || true
python3 "$here/tool/side_by_side.py" "$dir"
