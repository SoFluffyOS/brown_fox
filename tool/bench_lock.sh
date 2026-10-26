# Machine-wide bench lock. Source it from bash.
#
# Anything that times work (the screenshot comparison tool/compare.sh) holds the lock exclusively; every test suite
# holds it shared, so a suite waits while a bench runs and a bench waits for
# the suites already running. A bench first takes the gate, which each suite
# passes through before it starts, so suites that keep overlapping cannot
# hold a bench off for good.
#
# Children of the holder do not inherit the lock: a browser or test process
# left behind cannot keep it. BROWNFOX_BENCH_LOCK_HELD marks a process tree
# that already holds it, so nested tools run without taking it again.

bench_lock_dir="${XDG_RUNTIME_DIR:-/tmp}"
bench_lock_file="$bench_lock_dir/brownfox-bench.lock"
bench_lock_gate="$bench_lock_dir/brownfox-bench.gate"

# Runs the command (the calling script and its arguments) again under the
# exclusive lock, unless this process tree holds it already; returns only then.
#   bench_lock_exclusive_exec "$BASH" "$0" "$@"
bench_lock_exclusive_exec() {
  [ -z "${BROWNFOX_BENCH_LOCK_HELD:-}" ] || return 0
  if ! flock -n -x "$bench_lock_file" true; then
    echo "== waiting for the bench lock ($bench_lock_file)" >&2
  fi
  BROWNFOX_BENCH_LOCK_HELD=exclusive exec flock -o -x "$bench_lock_gate" \
    flock -o -x "$bench_lock_file" "$@"
}

# Runs the command holding the lock shared: after any bench that holds or
# waits for it, alongside other suites.
#   bench_lock_shared_run some_function args
bench_lock_shared_run() {
  if [ -n "${BROWNFOX_BENCH_LOCK_HELD:-}" ]; then
    "$@"
    return
  fi
  local gate_fd lock_fd status
  exec {gate_fd}>>"$bench_lock_gate"
  if ! flock -n -x "$gate_fd"; then
    echo "== waiting for a bench to finish ($bench_lock_file)" >&2
    flock -x "$gate_fd"
  fi
  exec {lock_fd}>>"$bench_lock_file"
  flock -s "$lock_fd"
  exec {gate_fd}>&-
  BROWNFOX_BENCH_LOCK_HELD=shared "$@" {lock_fd}>&-
  status=$?
  exec {lock_fd}>&-
  return $status
}
