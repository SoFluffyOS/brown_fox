#!/usr/bin/env bash
# Runs the DOM conformance sweep (tool/dom_sweep.dart) in a memory-capped
# scope: the sweep runs page script on a fresh fixture, and a runaway one is
# killed at the cap (BENCH_MEMORY_MAX, default 6G) instead of taking the
# machine down. Takes the sweep's own flags.
#   tool/dom_sweep.sh [--failures] [--update]
set -euo pipefail
cd "$(dirname "$0")/.."
exec ../../tool/mem_cap.sh dart run tool/dom_sweep.dart "$@"
