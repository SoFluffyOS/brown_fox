#!/usr/bin/env bash
# Times loading with the default and the turbo loader (tool/load_timing_test.dart)
# under the machine-wide bench lock, after taking a test slot, memory-capped.
set -uo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
if [ -z "${BROWNFOX_BENCH_LOCK_HELD:-}" ]; then
  slot_dir="${XDG_RUNTIME_DIR:-/tmp}/brownfox-test-slots"
  mkdir -p "$slot_dir"
  deadline=$((SECONDS + 3600))
  while true; do
    for i in $(seq 1 "${TEST_SLOTS:-2}"); do
      exec {slot_fd}>"$slot_dir/$i.lock"
      if flock -n "$slot_fd"; then break 2; fi
      exec {slot_fd}>&-
    done
    [ "$SECONDS" -lt "$deadline" ] || { echo "no test slot within an hour" >&2; exit 1; }
    sleep 2
  done
fi
source "$root/tool/bench_lock.sh"
bench_lock_exclusive_exec "$BASH" "$0" "$@"
cd "$root/packages/lumide_html_preview_turbo"
"$root/tool/mem_cap.sh" timeout 900 flutter test tool/load_timing_test.dart -r expanded
