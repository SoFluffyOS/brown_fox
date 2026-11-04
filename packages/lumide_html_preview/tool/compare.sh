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
# Chrome's side (tool/chrome_capture.py) runs the page frame by frame for
# 4000 ms of virtual time, so its animations reach where the engine's
# settled clock takes them.
capture=("$dir" "$width" "$height" --png "$dir/chrome.png"
  --font-delay "${SHOT_FONT_DELAY_MS:-300}")
[ "${SHOT_HTTP:-0}" != 1 ] || capture+=(--http)
[ "${SHOT_NET:-1}" != 0 ] || capture+=(--offline)
rm -f "$dir/chrome.png"
timeout 120 python3 -I "$here/tool/chrome_capture.py" "${CHROME:-google-chrome}" \
  "${capture[@]}" >/dev/null || true
cd "$here"
# The engine reads the page from disk, so the delay the server puts on font
# files for Chrome is put on them here too, as the font-display periods of a
# page depend on when its fonts arrive.
font_delay=0
[ "${SHOT_HTTP:-0}" != 1 ] || font_delay=${SHOT_FONT_DELAY_MS:-300}
log=$(mktemp "${TMPDIR:-/tmp}/compare.XXXXXX")
trap 'rm -f "$log"' EXIT
shot_status=0
SHOT_HTML="$page" SHOT_OUT="$dir/fluffy.png" SHOT_W="$width" SHOT_H="$height" \
  SHOT_FONT_DELAY_MS="$font_delay" \
  SHOT_FULL="$([ "$full" = full ] && echo 1 || echo 0)" \
  "$mem_cap" flutter test tool/shot_test.dart >"$log" 2>&1 || shot_status=$?
grep -E "^(Shell: )?(SHOT|BOX|CONSOLE|REPORT)|^!! killed|Error|Exception" "$log" || true
[ "$shot_status" -ne 137 ] || exit 137
python3 "$here/tool/side_by_side.py" "$dir"
