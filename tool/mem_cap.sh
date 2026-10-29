#!/usr/bin/env bash
# Runs a command in a memory-capped systemd scope, so a runaway page or
# script is killed at the cap instead of taking the machine down. Every tool
# that runs page content (a Dart VM or flutter_tester over a page) goes
# through it: the bench and comparison scripts, the sweep and the ad-hoc
# tool tests.
#
#   tool/mem_cap.sh [--cap SIZE] command [args ...]
#
# The cap is --cap, else $BENCH_MEMORY_MAX, else 6G; the swap limit is 0.
# Every process the command starts counts against it. When the cap kills
# something the run prints "!! killed by the memory cap at SIZE" and exits
# 137, which callers must not retry: raise the cap only if the work needs it.
# When no scope can be started (no user systemd) it falls back to
# `ulimit -v`, with a warning, and never runs uncapped; the address-space
# limit is coarse and a Dart VM may refuse to start under a small one.
#
# A command already running inside a cap is not capped again
# (BROWNFOX_MEM_CAP_ACTIVE names the cap it runs under). Source this file to
# get the function `mem_capped command [args ...]` with the same behaviour.
set -uo pipefail

mem_cap_script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

# Kilobytes of 6G, 300M, 512K, 1T or a plain byte count.
mem_cap_kb() {
  local text=${1%[bB]} number unit
  number=${text%[kKmMgGtT]}
  unit=${text:${#number}}
  case "${unit^^}" in
    K) echo $((number)) ;;
    M) echo $((number * 1024)) ;;
    G) echo $((number * 1024 * 1024)) ;;
    T) echo $((number * 1024 * 1024 * 1024)) ;;
    *) echo $((number / 1024)) ;;
  esac
}

# Runs inside the scope (or the ulimit subshell): runs the command, then says
# so if the cap killed anything in the scope.
mem_cap_inner() {
  local cap=$1 pid status cgroup events killed=0
  shift
  export BROWNFOX_MEM_CAP_ACTIVE=$cap
  # A background job would lose stdin; forward it and the signals.
  "$@" <&0 &
  pid=$!
  trap 'kill -TERM "$pid" 2>/dev/null' TERM INT HUP
  wait "$pid"
  status=$?
  while kill -0 "$pid" 2>/dev/null; do
    wait "$pid"
    status=$?
  done
  trap - TERM INT HUP
  if read -r _ cgroup < /proc/self/cgroup 2>/dev/null; then
    events="/sys/fs/cgroup${cgroup#0::}/memory.events"
    if [ -r "$events" ]; then
      killed=$(awk '$1 == "oom_kill" { print $2 }' "$events")
    fi
  fi
  if [ "${killed:-0}" -gt 0 ] || [ "$status" -eq 137 ]; then
    echo "!! killed by the memory cap at $cap; not retrying, raise the cap (BENCH_MEMORY_MAX, TEST_MEMORY_MAX for suites) only if the work needs it" >&2
    return 137
  fi
  return "$status"
}

mem_capped() {
  local cap=${BENCH_MEMORY_MAX:-6G}
  if [ "${1:-}" = --cap ]; then
    cap=$2
    shift 2
  fi
  if [ $# -eq 0 ]; then
    echo "usage: mem_cap.sh [--cap SIZE] command [args ...]" >&2
    return 2
  fi
  if [ -n "${BROWNFOX_MEM_CAP_ACTIVE:-}" ]; then
    "$@"
    return
  fi
  if systemd-run --user --scope -q -p MemoryMax="$cap" -p MemorySwapMax=0 true 2>/dev/null; then
    systemd-run --user --scope -q -p MemoryMax="$cap" -p MemorySwapMax=0 \
      "$BASH" "$mem_cap_script" --inner "$cap" "$@"
    return
  fi
  echo "!! no memory-capped scope available (systemd-run --user --scope failed); falling back to ulimit -v $cap, a Dart VM may not start under it" >&2
  (
    ulimit -v "$(mem_cap_kb "$cap")" || {
      echo "!! ulimit -v failed; refusing to run uncapped" >&2
      exit 125
    }
    mem_cap_inner "$cap" "$@"
  )
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  if [ "${1:-}" = --inner ]; then
    shift
    mem_cap_inner "$@"
    exit
  fi
  mem_capped "$@"
  exit
fi
