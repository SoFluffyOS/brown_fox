#!/bin/bash
# Renders SITE_DIR/index.html with Chrome and with the fluffy engine at the
# same viewport and writes chrome.png, fluffy.png and side.png beside it.
#   tool/compare.sh SITE_DIR [WIDTH] [HEIGHT] [full]
# SHOT_NET=0 keeps both browsers offline, so a saved page renders the same
# from one run to the next. SHOT_HTTP=1 serves the folder to Chrome from a
# server on loopback instead of file://, where Chrome refuses module scripts
# and fetches the engine runs; it holds font files back (SHOT_FONT_DELAY_MS)
# so they arrive after the page's scripts have run.
# It runs under the machine-wide bench lock (tool/bench_lock.sh), alone, and
# the engine side in a memory-capped scope (tool/mem_cap.sh, BENCH_MEMORY_MAX,
# default 6G): a page that runs away is killed at the cap and the run exits 137.
set -euo pipefail
source "$(cd "$(dirname "$0")/../../.." && pwd)/tool/bench_lock.sh"
mem_cap="$(cd "$(dirname "$0")/../../.." && pwd)/tool/mem_cap.sh"
bench_lock_exclusive_exec "$BASH" "$0" "$@"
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
  # Pages are served as UTF-8, which Chrome assumes for a file:// page
  # without a charset and the engine reads them as. Font files are held
  # SHOT_FONT_DELAY_MS (default 300) before they are sent: on loopback a
  # page's web fonts raced its scripts, so a script that measured text, as
  # a Chart.js chart measures its labels, measured it in the page's font in
  # some runs and in the fallback in others (bsadmin 0.30% or 0.68%). Held,
  # they arrive after the scripts have run, as on a first visit over a real
  # network and as in the engine; Chrome's virtual time stands still while
  # they are fetched, so the page's clock does not move meanwhile.
  python3 -I -c '
import functools, http.server, sys, time
fonts = (".woff2", ".woff", ".ttf", ".otf", ".eot")
font_delay = int(sys.argv[3]) / 1000
class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map, ".html": "text/html; charset=utf-8", ".htm": "text/html; charset=utf-8"}
    def do_GET(self):
        if self.path.split("?")[0].lower().endswith(fonts):
            time.sleep(font_delay)
        return super().do_GET()
server = http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), functools.partial(Handler, directory=sys.argv[2]))
server.serve_forever()
' "$port" "$dir" "${SHOT_FONT_DELAY_MS:-300}" >/dev/null 2>&1 &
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
# Every compositor stage runs before a frame is drawn, so CSS animations
# follow the virtual clock to where the engine's settled clock takes them,
# not wherever real time left them when the page loaded fast.
shoot() {
  env -u DISPLAY timeout 40 google-chrome --headless=new --disable-gpu --no-sandbox \
    --hide-scrollbars --force-device-scale-factor=1 --run-all-compositor-stages-before-draw "${offline[@]}" "$@" \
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
# The engine reads the page from disk, so the delay the server puts on font
# files for Chrome is put on them here too, as the font-display periods of a
# page depend on when its fonts arrive.
font_delay=0
[ "${SHOT_HTTP:-0}" != 1 ] || font_delay=${SHOT_FONT_DELAY_MS:-300}
log=$(mktemp "${TMPDIR:-/tmp}/compare.XXXXXX")
trap 'stop_server; rm -f "$log"' EXIT
shot_status=0
SHOT_HTML="$page" SHOT_OUT="$dir/fluffy.png" SHOT_W="$width" SHOT_H="$height" \
  SHOT_FONT_DELAY_MS="$font_delay" \
  SHOT_FULL="$([ "$full" = full ] && echo 1 || echo 0)" \
  "$mem_cap" flutter test tool/shot_test.dart >"$log" 2>&1 || shot_status=$?
grep -E "^(Shell: )?(SHOT|BOX|CONSOLE|REPORT)|^!! killed|Error|Exception" "$log" || true
[ "$shot_status" -ne 137 ] || exit 137
python3 "$here/tool/side_by_side.py" "$dir"
