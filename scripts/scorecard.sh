#!/bin/bash
# Scores whether jobs really get done, with the real tools and the real model (docs/plan/66-scorecard.md).
#   scripts/scorecard.sh --dry                              open and close each task's window: no model
#   scripts/scorecard.sh --use-my-plan                      30 tasks, three times each
#   scripts/scorecard.sh --use-my-plan --runs 1 --tasks rename,form
#   scripts/scorecard.sh --use-my-plan --seldom             the requests of plan 123, for what the short prompt has a line on
#   ... --long-prompt                                       either set with the long prompt, to compare
# It uses the pointer and the screen: leave the Mac alone until it is done. Esc twice stops it.
# It runs a debug build of its own, signed like Sosia, so it has Sosia's permissions. Quit Sosia first.
set -euo pipefail
cd "$(dirname "$0")/.."

if pgrep -xq Sosia; then
  echo "Sosia is running. Quit it first (its menu bar orb, then Quit), so two don't act at once." >&2
  exit 1
fi
SOSIA_CONFIG=debug SOSIA_APP_FOLDER=scorecard scripts/build-app.sh | tail -1

out="$(mktemp -t sosia-scorecard)"
trap 'kill "${tail_pid:-}" 2>/dev/null || true; rm -f "$out"' EXIT
tail -f "$out" &
tail_pid=$!
# Through `open`, so macOS sees Sosia itself and not the Terminal.
open -n -W --stdout "$out" --stderr "$out" build/scorecard/Sosia.app --args --scorecard "$@"
sleep 1
