#!/usr/bin/env bash
# Compares line and box geometry between Chrome and the engine on the probe
# pages in tool/line_probe/pages (font sizes, line heights, mixed inline
# sizes, vertical-align, placeholders, block flow).
#   tool/line_probe.sh [--chrome] [--scale=2] [page ...]
# --scale=2 lays the pages out at device scale 2, where Chrome lays out in
# device pixels, and compares with Chrome's answers at that scale
# (chrome/<page>@2x.json).
# --chrome records Chrome's answers into tool/line_probe/chrome/<page>.json
# first (headless, holding the machine-wide bench lock shared as a test suite
# does). The engine side runs tool/line_probe_test.dart and prints, per page
# and in all, how many values lie within half a pixel and within one pixel of
# Chrome's. PROBE_SHOW=1 lists every vertical value further off than half a
# pixel, PROBE_SHOW=all the horizontal ones too, PROBE_OUT=DIR writes the
# engine's answers there. The engine side runs in a memory-capped scope
# (tool/mem_cap.sh, BENCH_MEMORY_MAX, default 6G) and exits 137 when killed.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
probe="$here/tool/line_probe"
record=0
scale=1
pages=()
for arg in "$@"; do
  case "$arg" in
    --chrome) record=1 ;;
    --scale=*) scale=${arg#--scale=} ;;
    *) pages+=("$arg") ;;
  esac
done
if [ ${#pages[@]} -eq 0 ]; then
  for file in "$probe"/pages/*.html; do pages+=("$(basename "$file" .html)"); done
fi
suffix=""
[ "$scale" = 1 ] || suffix="@${scale}x"
if [ "$record" = 1 ]; then
  source "$here/../../tool/bench_lock.sh"
  work=$(mktemp -d "${TMPDIR:-/tmp}/line_probe.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  cp "$probe/probe.js" "$work/probe.js"
  run_chrome() {
    env -u DISPLAY timeout 60 google-chrome --headless=new --no-sandbox --disable-gpu \
      --hide-scrollbars --force-device-scale-factor="$scale" --window-size=800,600 \
      --user-data-dir="$work/profile" --virtual-time-budget=5000 \
      --dump-dom "file://$work/$1.html" 2>/dev/null > "$work/$1.dump" || true
  }
  for page in "${pages[@]}"; do
    python3 -I - "$probe/pages/$page.html" "$work/$page.html" <<'PY'
import sys
source, target = sys.argv[1], sys.argv[2]
text = open(source, encoding='utf-8').read()
reader = ('<script src="probe.js"></script><script>window.addEventListener('
          '"load", function () { var out = document.createElement("pre"); '
          'out.id = "__out"; out.textContent = window.__lineProbe(); '
          'document.documentElement.appendChild(out); });</script>')
open(target, 'w', encoding='utf-8').write(text.replace('</body>', reader + '</body>'))
PY
    bench_lock_shared_run run_chrome "$page"
    python3 -I - "$work/$page.dump" "$probe/chrome/$page$suffix.json" <<'PY'
import html, json, os, re, sys
dump, out = sys.argv[1], sys.argv[2]
match = re.search(r'<pre id="__out">(.*?)</pre>', open(dump, encoding='utf-8').read(), re.S)
if not match:
    sys.exit('Chrome gave no answers for ' + dump)
answers = json.loads(html.unescape(match.group(1)))
os.makedirs(os.path.dirname(out), exist_ok=True)
with open(out, 'w', encoding='utf-8') as f:
    f.write('{\n' + ',\n'.join(json.dumps(k) + ': ' + json.dumps(v) for k, v in answers.items()) + '\n}\n')
print(f'{len(answers)} answers from Chrome in {out}')
PY
  done
  for pid in $(pgrep -f "[u]ser-data-dir=$work/profile" || true); do kill "$pid" 2>/dev/null || true; done
fi
cd "$here"
log=$(mktemp "${TMPDIR:-/tmp}/line_probe.XXXXXX")
trap 'rm -f "$log"' EXIT
probe_status=0
PROBE_DIR="$probe" PROBE_SCALE="$scale" PROBE_PAGES="$(IFS=,; echo "${pages[*]}")" \
  "$here/../../tool/mem_cap.sh" flutter test tool/line_probe_test.dart >"$log" 2>&1 || probe_status=$?
grep -E "^(Shell: )?(PROBE|OFF)|^!! killed|Error|Exception" "$log" | sed 's/^Shell: //' || true
[ "$probe_status" -ne 137 ] || exit 137
