#!/bin/bash
# Runs the benchmark app (built by setup.sh) under a headless sway (wlroots headless
# backend, no display touched), every renderer alternately, REPS rounds.
#
#   run.sh [-r REPS] [-b gpu|sw] [-g x11|wayland] [-m profile|release] [-s SCALE] [-o OUTDIR] [-q] [renderers...]
#
# gpu: Mesa's radeonsi on the render node; sw: llvmpipe and sway's pixman.
# Takes the machine-wide bench lock exclusively and a memory cap per run.
# BENCH_ONLY=costs, frames or crossover (fluffy_svg parsed in place and on
# its parse isolate, file by file) runs one part of the app. BENCH_CPUS (a
# taskset list, such as 0-7,16-23 for one CCD of a Ryzen) pins the app to
# those CPUs: a thread placed on the other die makes its runs bimodal.
# BENCH_WARMUP=1 calls FluffySvg.warmUp() at startup before fluffy_svg's
# costs are timed.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../../../.." && pwd)"
app="${AOT_BENCH_APP:-$HOME/.cache/brownfox_svg_aot}"
reps=5 backend=gpu gdk=wayland mode=profile scale=2 out="" quick=0
while getopts "r:b:g:m:s:o:q" opt; do
  case $opt in
    r) reps=$OPTARG ;; b) backend=$OPTARG ;; g) gdk=$OPTARG ;;
    m) mode=$OPTARG ;; s) scale=$OPTARG ;; o) out=$OPTARG ;; q) quick=1 ;;
    *) exit 2 ;;
  esac
done
shift $((OPTIND - 1))
renderers=("$@")
[ ${#renderers[@]} -gt 0 ] || renderers=(fluffy flutter_svg jovial)
out=${out:-$app/results/${backend}_${gdk}_${mode}_$(date +%H%M%S)}
mkdir -p "$out"
source "$repo/tool/bench_lock.sh"
bench_lock_exclusive_exec "$BASH" "$0" -r "$reps" -b "$backend" -g "$gdk" -m "$mode" -s "$scale" -o "$out" $([ $quick = 1 ] && echo -q) "${renderers[@]}"

bin="$app/build/linux/x64/$mode/bundle/aotbench"
real_runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
runtime="$(mktemp -d /tmp/aotXXXXXX)"
chmod 700 "$runtime"
cleanup() { rm -rf "$runtime"; }
trap cleanup EXIT

pin=""
[ -n "${BENCH_CPUS:-}" ] && pin="taskset -c $BENCH_CPUS"
driver="$runtime/driver.sh"
{
  echo '#!/bin/bash'
  echo "export WAYLAND_DISPLAY=$runtime/\$WAYLAND_DISPLAY XDG_RUNTIME_DIR=$real_runtime"
  echo "export GDK_BACKEND=$gdk BENCH_BACKEND=$backend BENCH_OUT=$out BENCH_QUICK=$quick BENCH_ONLY=${BENCH_ONLY:-} BENCH_WARMUP=${BENCH_WARMUP:-}"
  [ $gdk = x11 ] && echo "export GDK_SCALE=$scale"
  [ $backend = sw ] && echo 'export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe'
  echo "echo \"== session \$(date) backend=$backend gdk=$gdk mode=$mode scale=$scale\" > $out/session.log"
  echo "(eglinfo -B 2>&1 | grep -E 'platform|renderer' | head -12) >> $out/session.log"
  echo "(while sleep 0.25; do cat /sys/class/drm/card1/device/gpu_busy_percent; done > $out/gpu_busy.txt 2>/dev/null) &"
  echo "sampler=\$!"
  echo "for rep in \$(seq 1 $reps); do"
  echo "  for r in $(printf '%s ' "${renderers[@]}"); do"
  echo "    echo \"-- run \$r rep \$rep \$(date +%T)\" >> $out/session.log"
  echo "    BENCH_RENDERER=\$r BENCH_REP=\$rep timeout 600 $repo/tool/mem_cap.sh --cap 6G $pin $bin > $out/\${r}_\${rep}.log 2>&1"
  echo "    echo \"   exit \$?\" >> $out/session.log"
  echo "  done"
  echo "done"
  echo 'kill $sampler'
  echo 'swaymsg exit'
} > "$driver"
chmod +x "$driver"
outscale=1; [ $gdk = wayland ] && outscale=$scale
cat > "$runtime/sway.conf" <<CONF
output HEADLESS-1 resolution $((1280 * outscale))x$((720 * outscale)) scale $outscale
default_border none
for_window [title=".*"] floating enable
exec $driver
CONF

renderer_env=()
[ $backend = sw ] && renderer_env=(WLR_RENDERER=pixman)
env -u DISPLAY -u WAYLAND_DISPLAY WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 \
  XDG_RUNTIME_DIR="$runtime" "${renderer_env[@]}" \
  timeout $((reps * 1500 + 120)) sway -d -c "$runtime/sway.conf" > "$out/sway.log" 2>&1 &
sway_pid=$!
wait $sway_pid
echo "sway exit $?" >> "$out/session.log"
kill -0 $sway_pid 2>/dev/null && kill $sway_pid
echo "results in $out"
