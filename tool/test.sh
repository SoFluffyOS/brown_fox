#!/usr/bin/env bash
# Runs package test suites one at a time, each in a memory-capped scope, so a
# runaway test is killed instead of taking the machine down.
# Usage: tool/test.sh [package ...]   (default: every package)
# TEST_ARGS passes paths or flags to the runner (one package then, such as
# TEST_ARGS=test/plain_lines_test.dart tool/test.sh fluffy_render) and
# TEST_REPORTER picks its reporter (default failures-only).
set -uo pipefail
cd "$(dirname "$0")/.."
cap="${TEST_MEMORY_MAX:-6G}"
# Machine-wide test slots: runs started side by side queue here so
# at most TEST_SLOTS suites (default 2) hold memory at once.
slots="${TEST_SLOTS:-2}"
slot_dir="${XDG_RUNTIME_DIR:-/tmp}/brownfox-test-slots"
mkdir -p "$slot_dir"
acquire_slot() {
  while true; do
    for i in $(seq 1 "$slots"); do
      exec {slot_fd}>"$slot_dir/$i.lock"
      if flock -n "$slot_fd"; then return; fi
      exec {slot_fd}>&-
    done
    sleep 2
  done
}
acquire_slot
packages=("$@")
if [ ${#packages[@]} -eq 0 ]; then
  packages=(fluffy_core fluffy_html fluffy_css fluffy_js fluffy_render lumide_html_preview)
fi
status=0
for name in "${packages[@]}"; do
  dir="packages/$name"
  runner="dart test"
  if grep -q 'sdk: flutter' "$dir/pubspec.yaml"; then runner="flutter test"; fi
  echo "== $name ($runner, cap $cap)"
  (cd "$dir" && systemd-run --user --scope -q -p MemoryMax="$cap" -p MemorySwapMax=0 \
    timeout 1800 $runner --concurrency=2 -r "${TEST_REPORTER:-failures-only}" ${TEST_ARGS:-}) || { echo "!! $name failed"; status=1; }
done
exit $status
