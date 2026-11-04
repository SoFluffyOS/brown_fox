#!/bin/bash
# Times frames of a list of 200 file icons drawn with flutter_svg, as
# IconData glyphs, with fluffy_svg vectors and with fluffy_svg's raster
# cache (tool/icon_bench_test.dart), under the machine-wide bench lock and
# in a memory-capped scope.
set -euo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
source "$root/tool/bench_lock.sh"
bench_lock_exclusive_exec "$BASH" "$0" "$@"
cd "$(dirname "$0")/.."
"$root/tool/mem_cap.sh" timeout 900 flutter test tool/icon_bench_test.dart -r expanded 2>&1 |
  grep -E "^(Shell: )?BENCH|Error|!! killed" || true
