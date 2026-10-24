#!/usr/bin/env bash
# Runs package test suites one at a time, each in a memory-capped scope, so a
# runaway test is killed instead of taking the machine down.
# Usage: tool/test.sh [package ...]   (default: every package)
set -uo pipefail
cd "$(dirname "$0")/.."
cap="${TEST_MEMORY_MAX:-6G}"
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
    timeout 1800 $runner --concurrency=2 -r failures-only) || { echo "!! $name failed"; status=1; }
done
exit $status
