#!/bin/sh
# Runs speechy's scenario suite through sosia-sim and scores it with speechy's scorer (plan 05).
#   scripts/sim/run.sh [--id ID] [sosia-sim options]
# SCENARIOS (default ~/Downloads/speechy/scenarios), SUITE (core-v1) and PROFILE (speechy's fast.yaml, for its
# vocabulary) can be set in the environment. Runs go to scripts/sim/runs/<time>/, which git ignores. The scorer writes
# score.json into each run folder, so it never scores inside speechy.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
scenarios=${SCENARIOS:-$HOME/Downloads/speechy/scenarios}
suite=${SUITE:-core-v1}
profile=${PROFILE:-$scenarios/../config/profiles/fast.yaml}
out="$here/runs/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"

cd "$here"
uv run --frozen python prepare.py --root "$scenarios" --suite "$suite" --profile "$profile" --out "$out/plan.json"

cd "$repo"
swift build -c release --product sosia-sim
"$repo/.build/release/sosia-sim" --plan "$out/plan.json" --out "$out" "$@"

cd "$here"
set --
for run in "$out"/*/; do set -- "$@" "$run"; done
uv run --frozen python -m speechy_sim.score --suite "$suite" --root "$scenarios" --out "$out/all.json" "$@" \
  | tee "$out/score.txt"
echo "Runs and scores: $out"
