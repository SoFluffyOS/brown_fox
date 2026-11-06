#!/usr/bin/env bash
# Times loading saved pages and measures their memory in the engine, each
# page in its own memory-capped flutter_tester (tool/mem_cap.sh,
# BENCH_MEMORY_MAX, default 6G) under the machine-wide bench lock, held
# exclusively as compare.sh holds it. One PERF line per page
# (tool/perf_sites_test.dart says what each value is); a page killed at the
# cap exits 137.
#   tool/perf_sites.sh SITE_DIR... [-- WIDTH HEIGHT]
# PERF_RUNS sets the warm runs (default 5). tool/perf_sites_table.py turns
# the output into a table, or two outputs into a before and after.
set -euo pipefail
source "$(cd "$(dirname "$0")/../../.." && pwd)/tool/bench_lock.sh"
mem_cap="$(cd "$(dirname "$0")/../../.." && pwd)/tool/mem_cap.sh"
bench_lock_exclusive_exec "$BASH" "$0" "$@"
here=$(cd "$(dirname "$0")/.." && pwd)
sites=()
width=1280
height=800
while [ $# -gt 0 ]; do
  case "$1" in
    --) width=${2:-1280}; height=${3:-800}; break ;;
    *) sites+=("$(realpath "$1")") ;;
  esac
  shift
done
log=$(mktemp "${TMPDIR:-/tmp}/perf_sites.XXXXXX")
trap 'rm -f "$log"' EXIT
cd "$here"
for dir in "${sites[@]}"; do
  status=0
  PERF_HTML="$dir/index.html" PERF_W="$width" PERF_H="$height" \
    timeout 600 "$mem_cap" flutter test --enable-vmservice tool/perf_sites_test.dart >"$log" 2>&1 || status=$?
  grep -E "^!! killed" "$log" || true
  [ "$status" -ne 137 ] || exit 137
  line=$(grep -E "^(Shell: )?PERF " "$log" | sed 's/^Shell: //' || true)
  if [ -z "$line" ]; then
    echo "PERF $(basename "$dir") failed status=$status"
    tail -5 "$log" | sed 's/^/  /'
    continue
  fi
  echo "$line"
done
