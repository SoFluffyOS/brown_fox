#!/usr/bin/env bash
# Records what headless Chrome draws while a web font is held back, for every
# font-display value, into test/fixtures/font_display_chrome.json, which
# test/font_display_test.dart holds the engine to. Runs alone under the
# machine-wide bench lock, its timing being what it measures, and in a
# memory-capped scope.
#   tool/font_display/record.sh
set -euo pipefail
here=$(cd "$(dirname "$0")/../.." && pwd)
source "$here/../../tool/bench_lock.sh"
bench_lock_exclusive_exec "$BASH" "$0" "$@"
font=${FONT_DISPLAY_FONT:-/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf}
"$here/../../tool/mem_cap.sh" --cap "${BENCH_CHROME_MEMORY_MAX:-10G}" \
  timeout 600 node "$here/tool/font_display/record_chrome.mjs" "$font" "$here/test/fixtures/font_display_chrome.json"
