#!/usr/bin/env python3
"""Prints where Sosia's turns spend their time, from ~/Library/Logs/Sosia/timings.jsonl (docs/plan/08-feel.md).

Each line of the file is one turn: milliseconds from the moment the user stopped speaking to each stage, the
number of tools, and how the turn ended. Numbers only: the file never holds words.

    scripts/timings.py                 # every turn in the file
    scripts/timings.py --last 20       # the last 20 turns
    scripts/timings.py --file path     # another file
"""

import argparse
import json
import math
import os
import sys
from collections import Counter

STAGES = [
    ("turnEndMs", "turn ended", None),
    ("sentMs", "sent to Claude", None),
    ("firstWordMs", "first word", None),
    ("firstAudioMs", "starts speaking", 800),
    ("firstToolMs", "first tool", None),
    ("firstActionMs", "first visible action", 1500),
    ("doneMs", "Claude done", None),
]


def percentile(values, fraction):
    """The nearest-rank percentile of a sorted list."""
    if not values:
        return None
    rank = max(1, math.ceil(fraction * len(values)))
    return values[rank - 1]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--file", default=os.path.expanduser("~/Library/Logs/Sosia/timings.jsonl"))
    parser.add_argument("--last", type=int, default=0, help="only the last N turns")
    args = parser.parse_args()

    try:
        with open(args.file, encoding="utf-8") as handle:
            turns = [json.loads(line) for line in handle if line.strip()]
    except FileNotFoundError:
        sys.exit(f"No timings yet: {args.file} doesn't exist. Talk to Sosia first.")
    if args.last > 0:
        turns = turns[-args.last :]
    if not turns:
        sys.exit("No turns in the file.")

    print(f"{len(turns)} turns, from the user's last word (ms)\n")
    print(f"{'stage':<22}{'turns':>7}{'median':>9}{'p90':>8}{'target':>9}")
    for key, name, target in STAGES:
        values = sorted(turn[key] for turn in turns if isinstance(turn.get(key), (int, float)))
        if not values:
            print(f"{name:<22}{0:>7}{'-':>9}{'-':>8}{target or '':>9}")
            continue
        median = percentile(values, 0.5)
        p90 = percentile(values, 0.9)
        flag = " over" if target and median > target else ""
        print(f"{name:<22}{len(values):>7}{median:>9}{p90:>8}{target or '':>9}{flag}")

    ends = Counter(turn.get("end", "?") for turn in turns)
    wasted = sum(1 for turn in turns if turn.get("wasted"))
    sessions = Counter(turn.get("session", 0) for turn in turns)
    wasted_by_session = Counter(turn.get("session", 0) for turn in turns if turn.get("wasted"))
    tools = sorted(turn.get("tools", 0) for turn in turns)
    print()
    print("ended: " + ", ".join(f"{end} {count}" for end, count in ends.most_common()))
    print(f"wasted starts (superseded before any audio): {wasted} in {len(sessions)} sessions")
    if wasted:
        per = sorted(wasted_by_session.get(session, 0) for session in sessions)
        print(f"wasted starts per session: median {percentile(per, 0.5)}, most {per[-1]}")
    print(f"tools per turn: median {percentile(tools, 0.5)}, p90 {percentile(tools, 0.9)}")


if __name__ == "__main__":
    main()
