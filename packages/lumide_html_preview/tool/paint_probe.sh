#!/usr/bin/env bash
# Compares painting between Chrome and the engine, pixel by pixel, on the
# probe pages in the folders of tool/paint_probe (shadows, decorations,
# borders, radii, ...), at device scale 1 and 2.
#   tool/paint_probe.sh [--chrome] [folder | folder/case ...]
# With no argument every page of every folder is drawn.
# --chrome records Chrome's screenshots into tool/paint_probe/chrome (kept
# out of git: they follow this machine's fonts), headless, holding the
# machine-wide bench lock shared as a test suite does; cases without one are
# recorded too. The engine side runs tool/paint_probe_test.dart in a
# memory-capped scope (tool/mem_cap.sh, BENCH_MEMORY_MAX, default 6G) and
# exits 137 when killed. Per case and scale it prints how many pixels differ
# by more than 32 and more than 96 in a channel, and the mean difference.
# PROBE_OUT=DIR keeps the engine's pictures and a side-by-side sheet per
# case (Chrome, engine, differences) there.
# A page with <meta name="probe-pointer" content="hover X Y"> (or "press X Y")
# is shot with the mouse over that point of it (or its button held down
# there), in Chrome through tool/paint_probe_pointer.py and in the engine
# through the view's pointer events.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
probe="$here/tool/paint_probe"
width=400
height=300
record=0
cases=()
for arg in "$@"; do
  case "$arg" in
    --chrome) record=1 ;;
    *) cases+=("$arg") ;;
  esac
done
if [ ${#cases[@]} -eq 0 ]; then
  for folder in "$probe"/*/; do
    folder=$(basename "$folder")
    [ "$folder" = chrome ] || cases+=("$folder")
  done
fi
expanded=()
for name in "${cases[@]}"; do
  if [ -d "$probe/$name" ]; then
    for file in "$probe/$name"/*.html; do expanded+=("$name/$(basename "$file" .html)"); done
  else
    expanded+=("$name")
  fi
done
cases=("${expanded[@]}")
for name in "${cases[@]}"; do mkdir -p "$probe/chrome/$(dirname "$name")"; done
missing=()
for name in "${cases[@]}"; do
  if [ "$record" = 1 ] || [ ! -f "$probe/chrome/$name@2x.png" ]; then missing+=("$name"); fi
done
if [ ${#missing[@]} -gt 0 ]; then
  source "$here/../../tool/bench_lock.sh"
  profile=$(mktemp -d "${TMPDIR:-/tmp}/paint_probe.XXXXXX")
  shoot() {
    local pointer
    pointer=$(grep -o '<meta name="probe-pointer" content="[^"]*"' "$probe/$1.html" | sed 's/.*content="//; s/"$//' || true)
    if [ -n "$pointer" ]; then
      # shellcheck disable=SC2086
      timeout 60 python3 -I "$here/tool/paint_probe_pointer.py" google-chrome \
        "$probe/$1.html" "$width" "$height" "$2" $pointer \
        "$probe/chrome/$1@$2x.png" || true
      return
    fi
    env -u DISPLAY timeout 40 google-chrome --headless=new --no-sandbox --disable-gpu \
      --hide-scrollbars --force-device-scale-factor="$2" \
      --run-all-compositor-stages-before-draw --virtual-time-budget=2000 \
      --user-data-dir="$profile" --window-size="$width,$height" \
      --screenshot="$probe/chrome/$1@$2x.png" \
      "file://$probe/$1.html" >/dev/null 2>&1 || true
  }
  for name in "${missing[@]}"; do
    bench_lock_shared_run shoot "$name" 1
    bench_lock_shared_run shoot "$name" 2
  done
  for pid in $(pgrep -f "[u]ser-data-dir=$profile" || true); do kill "$pid" 2>/dev/null || true; done
  rm -rf "$profile"
fi
out=${PROBE_OUT:-}
keep=1
if [ -z "$out" ]; then
  out=$(mktemp -d "${TMPDIR:-/tmp}/paint_probe.XXXXXX")
  keep=0
fi
log=$(mktemp "${TMPDIR:-/tmp}/paint_probe.XXXXXX")
trap '[ "$keep" = 1 ] || rm -rf "$out"; rm -f "$log"' EXIT
cd "$here"
probe_status=0
PROBE_DIR="$probe" PROBE_OUT="$out" PROBE_W="$width" PROBE_H="$height" \
  PROBE_CASES="$(IFS=,; echo "${cases[*]}")" \
  "$here/../../tool/mem_cap.sh" flutter test tool/paint_probe_test.dart >"$log" 2>&1 || probe_status=$?
grep -E "^!! killed|Error|Exception" "$log" || true
[ "$probe_status" -ne 137 ] || exit 137
python3 -I - "$probe/chrome" "$out" "$keep" "${cases[@]}" <<'PY'
import sys
from PIL import Image, ImageChops

chrome_dir, out, keep, cases = sys.argv[1], sys.argv[2], sys.argv[3] == '1', sys.argv[4:]
totals = {1: [0, 0, 0], 2: [0, 0, 0]}
for name in cases:
    row = []
    for scale in (1, 2):
        try:
            a = Image.open(f'{chrome_dir}/{name}@{scale}x.png').convert('RGB')
            b = Image.open(f'{out}/{name.replace("/", "__")}@{scale}x.png').convert('RGB')
        except OSError as error:
            row.append(f'{scale}x missing ({error.strerror or error})')
            continue
        size = (min(a.width, b.width), min(a.height, b.height))
        a, b = a.crop((0, 0) + size), b.crop((0, 0) + size)
        r, g, bl = ImageChops.difference(a, b).split()
        worst = ImageChops.lighter(ImageChops.lighter(r, g), bl)
        histogram = worst.histogram()
        off = sum(histogram[33:])
        far = sum(histogram[97:])
        mean = sum(v * n for v, n in enumerate(histogram)) / (size[0] * size[1])
        totals[scale][0] += off
        totals[scale][1] += far
        totals[scale][2] += size[0] * size[1]
        row.append(f'{scale}x off {off:6d} far {far:6d} mean {mean:5.2f}')
        if keep:
            heat = worst.point(lambda v: min(255, v * 4))
            sheet = Image.new('RGB', (size[0] * 3 + 20, size[1]), (128, 128, 128))
            sheet.paste(a, (0, 0))
            sheet.paste(b, (size[0] + 10, 0))
            sheet.paste(Image.merge('RGB', (heat, heat.point(lambda v: 0), heat.point(lambda v: 0))), (size[0] * 2 + 20, 0))
            sheet.save(f'{out}/{name.replace("/", "__")}@{scale}x.side.png')
    print(f'PAINT {name:28s} ' + ' | '.join(row))
for scale, (off, far, total) in totals.items():
    if total:
        print(f'PAINT total {scale}x: {off} pixels off by more than 32, {far} by more than 96, of {total}')
PY
