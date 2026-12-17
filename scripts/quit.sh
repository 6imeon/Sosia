#!/bin/bash
# Quits the running Sosia.app, by pid. Only Sosia processes started from this repo's build are touched.
set -uo pipefail
source "$(dirname "$0")/lib.sh"
pids="$(sosia_pids)"
[ -z "$pids" ] && exit 0
for pid in $pids; do
  kill -TERM "$pid" 2>/dev/null || true
done
for _ in $(seq 1 30); do
  [ -z "$(sosia_pids)" ] && exit 0
  sleep 0.1
done
for pid in $(sosia_pids); do kill -KILL "$pid" 2>/dev/null || true; done
