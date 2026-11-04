#!/usr/bin/env bash
# Records headless Chrome's answers for the DOM conformance sweep into
# conformance/dom_sweep/chrome.json. Run it after changing battery.txt or
# runner.js, then `tool/dom_sweep.sh --update`.
#
# `--dump-dom` draws no frames, so the checks named `layout.frames.*` and
# `frames.*`, which wait for frames (scroll and view timelines, resize and
# intersection observers, view transitions) and time out or answer either
# way there, are answered by a second headless Chrome driven over the
# DevTools protocol (tool/dom_sweep_frames.py), which draws them.
#
# Chrome runs headless (never on the user's display), holding the
# machine-wide bench lock shared as a test suite does (tool/bench_lock.sh) and
# also the lock BENCH_LOCK names, if any; only the processes it started are
# stopped afterwards. The engine side (dart run) is memory-capped through
# tool/mem_cap.sh (BENCH_MEMORY_MAX, default 6G).
set -euo pipefail
cd "$(dirname "$0")/.."
source ../../tool/bench_lock.sh
dir=conformance/dom_sweep
chrome="${CHROME:-google-chrome}"
work=$(mktemp -d "${TMPDIR:-/tmp}/dom_sweep.XXXXXX")
trap 'rm -rf "$work"' EXIT

tool/dom_sweep.sh --chrome-tests "$work/tests.js"
cp "$dir/runner.js" "$work/runner.js"
cat > "$work/page.html" <<'EOF'
<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>battery</title></head>
<body><div id="sandbox"></div><pre id="__out"></pre>
<script src="tests.js"></script>
<script src="runner.js"></script>
<script>window.addEventListener('load', function () { window.__runAll(window.__tests); });</script>
</body></html>
EOF

run_chrome() {
  env -u DISPLAY timeout 90 "$chrome" --headless=new --no-sandbox --disable-gpu \
    --user-data-dir="$work/profile" --virtual-time-budget=60000 \
    --dump-dom "file://$work/page.html" 2>/dev/null > "$work/dump.html" || true
  timeout 300 python3 -I tool/dom_sweep_frames.py "$chrome" "$work" layout.frames.,frames. \
    "$work/frames.json" || true
}
if [ -n "${BENCH_LOCK:-}" ]; then
  exec {lock_fd}>"$BENCH_LOCK"
  timeout "${BENCH_LOCK_WAIT:-7200}" flock "$lock_fd"
  bench_lock_shared_run run_chrome {lock_fd}>&-
  exec {lock_fd}>&-
else
  bench_lock_shared_run run_chrome
fi
# The profile directory is unique to this run, so these are our processes.
for pid in $(pgrep -f "[u]ser-data-dir=$work/profile" || true); do kill "$pid" 2>/dev/null || true; done

version=$("$chrome" --version 2>/dev/null | tr -d "\n" | sed "s/ *$//")
python3 -I - "$work/dump.html" "$dir/chrome.json" "$version" "$work/frames.json" <<'PY'
import datetime, html, json, os, re, sys
dump, out, version, frames = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
text = open(dump, encoding='utf-8').read()
match = re.search(r'<pre id="__out">(.*?)</pre>', text, re.S)
if not match or not match.group(1).strip():
    sys.exit('Chrome produced no results; see ' + dump)
results = json.loads(html.unescape(match.group(1)))
if os.path.exists(frames):
    results.update(json.load(open(frames, encoding='utf-8')))
data = {
    'chrome': version,
    'captured': datetime.date.today().isoformat(),
    'results': results,
}
with open(out, 'w', encoding='utf-8') as f:
    json.dump(data, f, indent=1, ensure_ascii=False)
    f.write('\n')
print(f'{len(results)} answers from {version} written to {out}')
PY
