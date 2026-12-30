#!/bin/bash
# Goes through a presentation's script the way Sosia does, with every step and every light, and says what would go wrong
# (plan 112). Chrome runs with an empty profile of its own, behind your windows, and is closed after.
# Its products must be running. Usage: scripts/measure/script.sh <show.json>
set -euo pipefail
cd "$(dirname "$0")/../.."
show="$1"
pages="$(python3 -c 'import json,sys
for p in json.load(open(sys.argv[1]))["stage"]["places"]:
  if p.get("sites"): print(p.get("home") or p["sites"][0])' "$show")"
work="$(mktemp -d)"
[ -n "${NO_BUILD:-}" ] || SOSIA_CONFIG=quick SOSIA_APP_FOLDER=probe scripts/build-app.sh >"$work/build.log" 2>&1 || { tail -20 "$work/build.log"; exit 1; }
open -g -n -a "Google Chrome" --args --user-data-dir="$work/profile" --no-first-run --no-default-browser-check --disable-sync \
  --window-size=2294,1400 $pages
sleep 4
pid="$(pgrep -f "Google Chrome --user-data-dir=$work/profile" | head -1)"
trap 'kill "$pid" 2>/dev/null || true; pkill -f "$work/out.txt" 2>/dev/null || true; sleep 1; rm -rf "$work"' EXIT
open -g -n build/probe/Sosia.app --args --debug-tabs "$pid" --script "$show" --out "$work/out.txt"
for _ in $(seq 1 100); do grep -qx end "$work/out.txt" 2>/dev/null && break; sleep 0.5; done
cat "$work/out.txt" 2>/dev/null || { echo "no answer"; exit 1; }
echo
! grep -q WRONG "$work/out.txt" && grep -qx end "$work/out.txt"
