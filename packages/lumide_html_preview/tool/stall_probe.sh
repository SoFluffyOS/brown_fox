#!/usr/bin/env bash
# The longest stretch loading each saved page holds the main isolate with the
# default loader, and the stage it fell in (tool/stall_probe_test.dart says
# how), each page in its own memory-capped flutter_tester (tool/mem_cap.sh,
# BENCH_MEMORY_MAX, default 6G) under the machine-wide bench lock, held
# exclusively as compare.sh holds it. One STALL line per page; a page killed
# at the cap exits 137.
#   tool/stall_probe.sh SITE_DIR...
# STALL_RUNS and STALL_WARMUP set the measured and warm-up loads (default 3
# and 2); STALL_DETAIL=1 lists what the longest block ran (STALL_FOCUS: of a stage);
# STALL_BLOCKS=MS lists every block of MS or more.
# An http(s) address in place of a folder loads that live page over the
# network, every block of 16 ms or more listed, only with STALL_LIVE=1:
#   STALL_LIVE=1 STALL_WARMUP=0 tool/stall_probe.sh https://github.com/
set -euo pipefail
source "$(cd "$(dirname "$0")/../../.." && pwd)/tool/bench_lock.sh"
mem_cap="$(cd "$(dirname "$0")/../../.." && pwd)/tool/mem_cap.sh"
bench_lock_exclusive_exec "$BASH" "$0" "$@"
here=$(cd "$(dirname "$0")/.." && pwd)
sites=()
for dir in "$@"; do
  case $dir in
    http://* | https://*) sites+=("$dir") ;;
    *) sites+=("$(realpath "$dir")") ;;
  esac
done
log=$(mktemp "${TMPDIR:-/tmp}/stall_probe.XXXXXX")
trap 'rm -f "$log"' EXIT
cd "$here"
for dir in "${sites[@]}"; do
  status=0
  case $dir in
    http://* | https://*)
      if [ "${STALL_LIVE:-}" != 1 ]; then
        echo "STALL $dir skipped: set STALL_LIVE=1 to load a live page"
        continue
      fi
      STALL_URL="$dir" \
        timeout 900 "$mem_cap" flutter test --enable-vmservice tool/stall_probe_test.dart >"$log" 2>&1 || status=$?
      ;;
    *)
      STALL_SITE="$dir" \
        timeout 900 "$mem_cap" flutter test --enable-vmservice tool/stall_probe_test.dart >"$log" 2>&1 || status=$?
      ;;
  esac
  grep -E "^!! killed" "$log" || true
  [ "$status" -ne 137 ] || exit 137
  line=$(grep -E "^(Shell: )?(STALL |  [0-9]+  |  block |  load |    at )" "$log" | sed "s/^Shell: //" || true)
  if [ -z "$line" ]; then
    echo "STALL $(basename "$dir") failed status=$status"
    tail -5 "$log" | sed 's/^/  /'
    continue
  fi
  echo "$line"
done
