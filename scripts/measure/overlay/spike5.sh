#!/bin/bash
# Phase 0 spike 5: runs the capture check with the overlay hidden from capture (the default) and, as a positive
# control, with SOSIA_OVERLAY_CAPTURABLE=1. Needs a debug build (for --wake and the capturable switch) and
# Screen Recording for the shell that runs it.
set -euo pipefail
source "$(dirname "$0")/../../lib.sh"
out="${MEASURE_OUT:-/tmp/sosia-measure}/overlay"
mkdir -p "$out"
helper="$out/capture-check"
swiftc -parse-as-library -O "$sosia_root/scripts/measure/overlay/capture-check.swift" -o "$helper"

SOSIA_CONFIG=debug "$sosia_root/scripts/build-app.sh" >/dev/null

run_case() {
  local name="$1"
  shift
  "$sosia_root/scripts/quit.sh"
  sleep 0.5
  "$helper" 0 "$out/$name" >/dev/null
  open -n "$sosia_app" "$@" --args --wake
  local pid=""
  for _ in $(seq 1 50); do
    pid="$(sosia_pids | head -1)"
    [ -n "$pid" ] && break
    sleep 0.1
  done
  if [ -z "$pid" ]; then
    echo "spike5: Sosia did not start for case $name" >&2
    exit 1
  fi
  sleep 1  # Let the wake fade finish.
  echo "== $name"
  "$helper" "$pid" "$out/$name"
}

run_case hidden
run_case capturable --env SOSIA_OVERLAY_CAPTURABLE=1
"$sosia_root/scripts/quit.sh"
