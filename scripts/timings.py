#!/usr/bin/env python3
"""Prints where Sosia's turns spend their time, from ~/Library/Logs/Sosia/timings.jsonl (docs/plan/08-feel.md).

Each line of the file is one turn: milliseconds from the moment the user stopped speaking to each stage, the
number of tools, how long they ran, and how the turn ended. Numbers only: the file never holds words. The
action logs' "after" lines (plan 33) say what each done step's result waited for: the screen settling, the fresh
look and the frame.

    scripts/timings.py                 # every turn in the file
    scripts/timings.py --last 20       # the last 20 turns, and the steps since the first of them
    scripts/timings.py --file path     # another file
"""

import argparse
import glob
import json
import math
import os
import sys
from collections import Counter
from datetime import datetime, timezone

STAGES = [
    ("turnEndMs", "turn ended", None),
    ("sentMs", "sent to Claude", None),
    ("firstTextMs", "first text", None),
    ("firstWordMs", "first word", None),
    ("firstAudioMs", "starts speaking", 800),
    ("firstToolMs", "first tool", None),
    ("firstActionMs", "first visible action", 1500),
    ("firstWidgetMs", "first widget", None),
    ("doneMs", "Claude done", None),
]


def percentile(values, fraction):
    """The nearest-rank percentile of a sorted list."""
    if not values:
        return None
    rank = max(1, math.ceil(fraction * len(values)))
    return values[rank - 1]


def row(name, values, target=None):
    """One line of the table: how many, the median and the p90, against the target if there is one."""
    values = sorted(values)
    if not values:
        print(f"{name:<22}{0:>7}{'-':>9}{'-':>8}{target or '':>9}")
        return
    median = percentile(values, 0.5)
    p90 = percentile(values, 0.9)
    flag = " over" if target and median > target else ""
    print(f"{name:<22}{len(values):>7}{median:>9}{p90:>8}{target or '':>9}{flag}")


def number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def after_steps(folder, since):
    """The "after" lines of the action logs, from `since` (an ISO time) on, or all of them."""
    steps = []
    for path in sorted(glob.glob(os.path.join(folder, "actions-*.jsonl"))):
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                try:
                    entry = json.loads(line)
                except ValueError:
                    continue
                if entry.get("kind") == "after" and (since is None or entry.get("ts", "") >= since):
                    steps.append(entry.get("after") or {})
    return steps


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--file", default=os.path.expanduser("~/Library/Logs/Sosia/timings.jsonl"))
    parser.add_argument("--last", type=int, default=0, help="only the last N turns")
    parser.add_argument("--actions", default=os.path.expanduser("~/Library/Logs/Sosia"), help="the action logs' folder")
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
        row(name, [turn[key] for turn in turns if number(turn.get(key))], target)

    # Where a turn's time went once it was sent: Sosia's tools, and the rest, which is the model and the waiting for
    # it (plan 33). Only turns that finished, with the tool time written.
    timed = [t for t in turns if all(number(t.get(k)) for k in ("sentMs", "doneMs", "toolMs"))]
    print()
    print(f"{'after sending':<22}{'turns':>7}{'median':>9}{'p90':>8}")
    row("tools running", [t["toolMs"] for t in timed])
    row("model and waiting", [t["doneMs"] - t["sentMs"] - t["toolMs"] for t in timed])

    # Each reply from the model inside a turn (plan 65).
    rounds = [r for t in turns for r in t.get("rounds") or []]
    if rounds:
        def gap(start, end):
            return [r[end] - r[start] for r in rounds if number(r.get(start)) and number(r.get(end))]

        print()
        print(f"{'each model round':<22}{'rounds':>7}{'median':>9}{'p90':>8}")
        row("asked to begins", gap("askedMs", "beganMs"))
        row("thinking", gap("beganMs", "actedMs"))
        row("writing", gap("actedMs", "endedMs"))
        row("asked to ended", gap("askedMs", "endedMs"))
        for key, name in (("inputTokens", "tokens read"), ("outputTokens", "tokens written"), ("calls", "tool calls")):
            row(name, [r[key] for r in rounds if number(r.get(key))])
        fresh = [r["inputTokens"] - r["cachedTokens"] for r in rounds
                 if number(r.get("inputTokens")) and number(r.get("cachedTokens"))]
        row("read, not cached", fresh)
        row("rounds in a turn", [len(t["rounds"]) for t in turns if t.get("rounds")])

    since = None
    if args.last > 0 and number(turns[0].get("at")):
        # A line is written as its turn ends: the turn began its doneMs before that, and the speech before it.
        took = turns[0]["doneMs"] / 1000 if number(turns[0].get("doneMs")) else 60
        start = datetime.fromtimestamp(turns[0]["at"] - took - 5, tz=timezone.utc)
        since = start.strftime("%Y-%m-%dT%H:%M:%S")
    steps = after_steps(args.actions, since)
    if steps:
        print()
        print(f"{'after each step':<22}{'steps':>7}{'median':>9}{'p90':>8}")
        row("screen settling", [s["settleMs"] for s in steps if number(s.get("settleMs"))])
        hows = Counter(s["settle"] for s in steps if s.get("settle"))
        if hows:
            print("  the wait ended: " + ", ".join(f"{how} {count}" for how, count in hows.most_common()))
        row("fresh look", [s["lookMs"] for s in steps if number(s.get("lookMs"))])
        row("frame", [s["frameMs"] for s in steps if number(s.get("frameMs"))])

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
