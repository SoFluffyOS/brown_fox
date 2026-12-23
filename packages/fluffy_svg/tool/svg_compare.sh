#!/bin/bash
# Scores fluffy_svg, flutter_svg and jovial_svg against headless Chrome over
# the SVG corpus: the badges, Lumide icons, illustrations, exports and embedded pictures (made by
# tool/make_image_cases.py) in tool/corpus and, when it is
# there, the resvg test suite (RESVG_TESTS, a checkout of
# https://github.com/linebender/resvg's crates/resvg/tests/tests, kept
# outside the repository). Each case is drawn at the same size by all of
# them and the share of pixels that differ from Chrome's is reported, per
# case, per feature area and overall.
#
#   tool/svg_compare.sh [--update] [FILTER]
#
# Chrome's pictures are recorded once into OUT (SVG_COMPARE_OUT, default
# ~/.cache/brownfox_svg_compare) and kept; --update records them again.
# FILTER keeps the cases whose group/name contains it. The report is
# OUT/report.json and OUT/report.txt.
# Icons are drawn on mid-grey, where white and dark ones both show.
# It runs under the machine-wide bench lock (tool/bench_lock.sh), and Chrome
# and the Dart side in memory-capped scopes (tool/mem_cap.sh).
set -euo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
source "$root/tool/bench_lock.sh"
bench_lock_exclusive_exec "$BASH" "$0" "$@"
here="$(cd "$(dirname "$0")/.." && pwd)"
out="${SVG_COMPARE_OUT:-$HOME/.cache/brownfox_svg_compare}"
update=""
filter=""
for arg in "$@"; do
  case "$arg" in
    --update) update=--update ;;
    *) filter="$arg" ;;
  esac
done
groups=("badges=$here/tool/corpus/badges@2" "icons=$here/tool/corpus/lumide_icons@4@808080"
  "illustrations=$here/tool/corpus/illustrations@1" "exports=$here/tool/corpus/exports@2"
  "images=$here/tool/corpus/images@2" "images-document=$here/tool/corpus/images_document@1@document")
resvg="${RESVG_TESTS:-$HOME/.cache/brownfox_sp/svg/resvg/crates/resvg/tests/tests}"
[ -d "$resvg" ] && groups+=("resvg=$resvg@1")
"$root/tool/mem_cap.sh" timeout 3600 node "$here/tool/svg_chrome.mjs" "$out" $update "${groups[@]}"
cd "$here"
status=0
SVG_COMPARE_OUT="$out" SVG_COMPARE_FILTER="$filter" \
  "$root/tool/mem_cap.sh" timeout 3600 flutter test tool/svg_compare_test.dart -r expanded \
  >"$out/run.log" 2>&1 || status=$?
grep -E "^(SVG|AREA|TOTAL)|^!! killed|Error|Exception" "$out/run.log" | grep -v "^SVG case" || true
[ "$status" -ne 137 ] || exit 137
cat "$out/report.txt" 2>/dev/null || true
exit $status
