#!/bin/bash
# Draws COUNT random mutations of the SVG corpus (the files in tool/corpus
# and, when it is there, the resvg test suite, RESVG_TESTS) one after
# another in one process, as an app drawing thousands of pictures does, and
# reports the documents that throw or take over two seconds. Not part of the
# test suite.
#
#   tool/svg_fuzz.sh [SEED] [COUNT]
#
# Each document is written to OUT/current.svg before it is drawn
# (SVG_FUZZ_OUT, default ~/.cache/brownfox_svg_fuzz), so a run that never
# ends leaves the one it stopped in; the ones that threw or were slow are
# kept beside it. The run is memory-capped (tool/mem_cap.sh) and stopped
# after SVG_FUZZ_TIMEOUT seconds (default 1800).
set -euo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
here="$(cd "$(dirname "$0")/.." && pwd)"
out="${SVG_FUZZ_OUT:-$HOME/.cache/brownfox_svg_fuzz}"
mkdir -p "$out"
cd "$here"
status=0
SVG_FUZZ_OUT="$out" SVG_FUZZ_SEED="${1:-1}" SVG_FUZZ_COUNT="${2:-3000}" \
  RESVG_TESTS="${RESVG_TESTS:-$HOME/.cache/brownfox_sp/svg/resvg/crates/resvg/tests/tests}" \
  "$root/tool/mem_cap.sh" timeout "${SVG_FUZZ_TIMEOUT:-1800}" \
  flutter test tool/svg_fuzz_test.dart -r expanded >"$out/run.log" 2>&1 || status=$?
grep -E "^(Shell: )?(FUZZ|THREW|SLOW)|^!! killed" "$out/run.log" | sed "s/^Shell: //" || true
[ "$status" -ne 124 ] || echo "!! stopped after ${SVG_FUZZ_TIMEOUT:-1800} s in $(cat "$out/current.txt")"
exit $status
