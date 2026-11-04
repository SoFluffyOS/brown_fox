#!/bin/bash
# Times SVG drawing with fluffy_svg (vectors and its raster cache),
# flutter_svg and jovial_svg on the same files (tool/svg_bench_test.dart):
# per-file parse and draw costs, frames of a scrolled icon grid and of a
# scrolled page of mixed pictures, and the CPU time, peak memory and Dart
# heap of a fixed scrolled run. It runs under the machine-wide bench lock,
# alone, in a memory-capped scope.
#
#   tool/svg_bench.sh [costs|frames|cpu|all]
#
# Results: BENCH_OUT (default ~/.cache/brownfox_svg_bench)/bench.json, the
# BENCH lines of bench.log, and machine.txt (machine, OS, Flutter, Chrome).
set -euo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
source "$root/tool/bench_lock.sh"
bench_lock_exclusive_exec "$BASH" "$0" "$@"
here="$(cd "$(dirname "$0")/.." && pwd)"
out="${BENCH_OUT:-$HOME/.cache/brownfox_svg_bench}"
part="${1:-all}"
mkdir -p "$out"
{
  echo "date: $(date -u +%Y-%m-%dT%H:%MZ)"
  echo "commit: $(git -C "$root" rev-parse --short HEAD)"
  echo "cpu: $(lscpu | sed -n 's/^Model name: *//p'), $(nproc) threads"
  echo "memory: $(free -g | awk '/^Mem:/ {print $2}') GB"
  echo "os: $(. /etc/os-release && echo "$PRETTY_NAME"), kernel $(uname -r)"
  echo "flutter: $(flutter --version 2>/dev/null | head -1)"
  echo "dart: $(dart --version 2>&1)"
  echo "chrome: $(google-chrome --version 2>/dev/null)"
  for package in flutter_svg jovial_svg; do
    echo "$package: $(awk -v p="  $package:" '$0 == p {f=1} f && /version:/ {gsub(/"/, "", $2); print $2; exit}' "$root/pubspec.lock")"
  done
} >"$out/machine.txt"
cd "$here"
status=0
BENCH_OUT="$out" BENCH_PART="$part" \
  "$root/tool/mem_cap.sh" timeout 7200 flutter test --enable-vmservice \
  tool/svg_bench_test.dart -r expanded >"$out/bench.log" 2>&1 || status=$?
grep -E "BENCH|!! killed|Error|Exception" "$out/bench.log" || true
exit $status
