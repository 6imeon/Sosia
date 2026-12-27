#!/bin/bash
# Builds, signs and launches Sosia.app through `open`, so macOS treats it as its own app for permissions.
#   scripts/run.sh [--no-build] [-- extra app arguments]
#   SOSIA_CONFIG=release scripts/run.sh    as it is given out
set -euo pipefail
source "$(dirname "$0")/lib.sh"
build=1
if [ "${1:-}" = "--no-build" ]; then build=0; shift; fi
if [ "${1:-}" = "--" ]; then shift; fi

[ "$build" = 1 ] && SOSIA_CONFIG="${SOSIA_CONFIG:-quick}" "$sosia_root/scripts/build-app.sh"
"$sosia_root/scripts/quit.sh"

# -n: always this build, never a running copy of the same bundle id from somewhere else.
if [ "$#" -gt 0 ]; then open -n "$sosia_app" --args "$@"; else open -n "$sosia_app"; fi
for _ in $(seq 1 50); do
  pid="$(sosia_pids | head -1)"
  [ -n "$pid" ] && { echo "Sosia running, pid $pid"; exit 0; }
  sleep 0.1
done
echo "Sosia did not start" >&2
exit 1
