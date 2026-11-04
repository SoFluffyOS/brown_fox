#!/usr/bin/env bash
# Compares the layout of saved pages with Chrome's element by element, apart
# from how either rasterizes text: the border box of every rendered element
# (tool/geometry/collect.js) in headless Chrome and in the engine, at the
# same viewport and the same moment of the page as tool/compare.sh's
# screenshots with SHOT_NET=0 SHOT_HTTP=1 (served from loopback, fonts held
# SHOT_FONT_DELAY_MS, 4000 ms of virtual time run frame by frame,
# tool/chrome_capture.py).
#   tool/geometry.sh [--chrome] SITE_DIR... [-- WIDTH HEIGHT]
# Each SITE_DIR holds an index.html. Chrome's answer is kept in
# SITE_DIR/geometry_chrome.json and recorded when missing or with --chrome;
# the engine's goes to SITE_DIR/geometry_engine.json. Per page it prints a
# GEOMETRY line: how many of Chrome's elements have a box more than a pixel
# off (off), a width or height more than a pixel off (sized), or no element
# of their key (missing), over the page and over the first view, then the
# first GEOMETRY_SHOW (default 8) elements sized off and only moved.
# It runs under the machine-wide bench lock, alone, as compare.sh does, and
# the engine side in a memory-capped scope (tool/mem_cap.sh,
# BENCH_MEMORY_MAX, default 6G): a page killed at the cap exits 137.
set -euo pipefail
source "$(cd "$(dirname "$0")/../../.." && pwd)/tool/bench_lock.sh"
mem_cap="$(cd "$(dirname "$0")/../../.." && pwd)/tool/mem_cap.sh"
bench_lock_exclusive_exec "$BASH" "$0" "$@"
here=$(cd "$(dirname "$0")/.." && pwd)
record=0
sites=()
width=1280
height=800
while [ $# -gt 0 ]; do
  case "$1" in
    --chrome) record=1 ;;
    --) width=${2:-1280}; height=${3:-800}; break ;;
    *) sites+=("$(realpath "$1")") ;;
  esac
  shift
done
font_delay=${SHOT_FONT_DELAY_MS:-300}
log=$(mktemp "${TMPDIR:-/tmp}/geometry.XXXXXX")
trap 'rm -f "$log"' EXIT
cd "$here"
for dir in "${sites[@]}"; do
  name=$(basename "$dir")
  chrome_json="$dir/geometry_chrome.json"
  engine_json="$dir/geometry_engine.json"
  if [ "$record" = 1 ] || [ ! -f "$chrome_json" ]; then
    timeout 120 python3 -I tool/chrome_capture.py "${CHROME:-google-chrome}" "$dir" \
      "$width" "$height" --http --offline --font-delay "$font_delay" \
      --collect tool/geometry/collect.js --json "$chrome_json" || true
  fi
  rm -f "$engine_json"
  status=0
  GEO_HTML="$dir/index.html" GEO_OUT="$engine_json" GEO_W="$width" GEO_H="$height" \
    GEO_FONT_DELAY_MS="$font_delay" \
    "$mem_cap" flutter test tool/geometry_test.dart >"$log" 2>&1 || status=$?
  grep -E "^!! killed|^(Shell: )?GEO no answer" "$log" | sed 's/^Shell: //' || true
  [ "$status" -ne 137 ] || exit 137
  if [ ! -f "$chrome_json" ] || [ ! -f "$engine_json" ]; then
    echo "GEOMETRY $name no answer"
    continue
  fi
  python3 -I tool/geometry_compare.py "$name" "$chrome_json" "$engine_json" \
    "$height" "${GEOMETRY_SHOW:-8}"
done
