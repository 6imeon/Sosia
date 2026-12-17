# Copied from speechy (the owner's own project): sim/src/speechy_sim/score.py, for plan 05. Unchanged apart
# from the examples in `normalize`'s docstring.
"""Scoring (spec §11): a scenario run against its `expect`, its §10 metrics and WER, and
per-profile aggregates over many runs.

A run is what `mixer.run_mix` saves: `result.json` (the clips as played, `turns`,
`played`, `bot_spans`, `complete`) and `events.jsonl` (every RTVI message with its
arrival time). All times are the sim's call clock, so the caller's audio and the
bot's events compare directly. What counts:

- **Replies** (`turns`): the bot's `turn_metrics` records, one per reply to the caller,
  sent as it starts speaking (metrics.py; the greeting has none, an unanswered turn
  has no `v2v_ms`). A call without them falls back to RTVI `bot-started-speaking`
  after the first clip started. Each reply carries its §10 metrics, `interrupted`
  and `interrupt_offset_ms` from the bot's `interruption` event for that turn, and
  `client_v2v_ms` from the sim (3.1).
- **Interruptions**: the bot's `interruption` events: caller speech cut the bot's audio
  while it played (a cut in a pause between sentences isn't one).
- **Overlaps**: each segment played after a `wait_for`, over the bot (a barge-in, or a
  backchannel that shouldn't interrupt). `latency_ms` is its speech start (by level)
  to the first `interruption` event after it, None if none came before the next
  segment: in a `barge_in` scenario, a missed barge-in. That includes the mic path to
  the bot (about 100 ms, 3.1) and the event's way back. `bot_quiet_ms` is the speech
  start to the end of the bot audio it talked over: when the caller hears the bot stop.
- **False cut-off**: a reply that started inside a clip's speech (first to last speech
  frame), so the bot answered half a sentence.
- **Transcript**: every final user transcription in the call, in order. WER compares it
  with the scenario's reference (`Scenario.reference`, its speech files' `.txt`) after
  `normalize` on both.

Per profile (`aggregate`): false cut-off rate (pause, filler), false barge-in rate
(backchannel, echo: any interruption), missed barge-in rate (barge_in), p50/p90 of the
bot's `v2v_ms` and the sim's `client_v2v_ms` over every reply, interrupt latency, mean
WER, and passes per kind. Record-only scenarios are scored but left out of all of it.

    python -m speechy_sim.score --suite core-v1 /data/sim/core-barge-in-wales ...
"""

import argparse
import json
import math
import re
import sys
from collections.abc import Callable, Iterable
from pathlib import Path

import jiwer
import numpy as np

from speechy_sim.suite import Scenario, Suite, SuiteError, load_suite

# §10 per reply, from the bot's `turn_metrics` record.
TURN_FIELDS = (
    "turn",
    "v2v_ms",
    "v2v_excl_llm_ms",
    "eot_delay_ms",
    "eot_by",
    "stt_final_ms",
    "llm_ttft_ms",
    "llm_ms",
    "tts_ttfb_ms",
    "user_turn_ms",
    "stt_ms",
    "turn_verdicts",
    "user_text",
)
MATCH_SECS = 0.05  # a reply's turn_metrics and RTVI bot-started-speaking arrive together
FALSE_CUTOFF_KINDS = ("pause", "filler")
FALSE_BARGE_IN_KINDS = ("backchannel", "echo")
BARGE_IN_KINDS = ("barge_in",)


# -- normalisation -----------------------------------------------------------------

_ONES = [
    "zero",
    "one",
    "two",
    "three",
    "four",
    "five",
    "six",
    "seven",
    "eight",
    "nine",
    "ten",
    "eleven",
    "twelve",
    "thirteen",
    "fourteen",
    "fifteen",
    "sixteen",
    "seventeen",
    "eighteen",
    "nineteen",
]
_TENS = ["_", "_", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
_SCALES = ((10**9, "billion"), (10**6, "million"), (1000, "thousand"), (100, "hundred"))
_ORDINALS = {
    "one": "first",
    "two": "second",
    "three": "third",
    "five": "fifth",
    "eight": "eighth",
    "nine": "ninth",
    "twelve": "twelfth",
}
_NUMBER = re.compile(r"(?<![\w.])(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d+))?(st|nd|rd|th)?\b")
_CONTRACTIONS = (
    (r"\bwon't\b", "will not"),
    (r"\bcan't\b", "can not"),
    (r"\bcannot\b", "can not"),
    (r"\bshan't\b", "shall not"),
    (r"\blet's\b", "let us"),
    (r"n't\b", " not"),
    (r"'re\b", " are"),
    (r"'ve\b", " have"),
    (r"'ll\b", " will"),
    (r"'d\b", " would"),
    (r"'m\b", " am"),
    (r"\b(it|that|what|there|here|who|where|how|he|she)'s\b", r"\1 is"),
)
# Hesitations the STT may or may not write. Not "mm" or "hmm": those are backchannels.
FILLERS = {"um", "umm", "uh", "uhm", "er", "erm"}


def number_words(n: int) -> str:
    if n < 20:
        return _ONES[n]
    if n < 100:
        return _TENS[n // 10] + ("" if n % 10 == 0 else f" {_ONES[n % 10]}")
    if n >= 10**12:
        return " ".join(_ONES[int(d)] for d in str(n))
    for size, name in _SCALES:
        if n >= size:
            head, rest = divmod(n, size)
            return f"{number_words(head)} {name}" + ("" if rest == 0 else f" {number_words(rest)}")
    raise AssertionError(n)


def ordinal_words(n: int) -> str:
    *head, last = number_words(n).split()
    last = _ORDINALS.get(last) or (last[:-1] + "ieth" if last.endswith("y") else last + "th")
    return " ".join([*head, last])


def _number(m: re.Match) -> str:
    n = int(m.group(1).replace(",", ""))
    if m.group(3):
        return f" {ordinal_words(n)} "
    words = number_words(n)
    if m.group(2):
        words += " point " + " ".join(_ONES[int(d)] for d in m.group(2))
    return f" {words} "


def normalize(text: str) -> str:
    """Lower case, contractions expanded, numbers as words, no punctuation or fillers.

    Hyphens split words ("well-known" is "well known"), and dots go ("U.K." is
    "uk"), so the STT's spelling choices don't count as errors.
    """
    t = text.lower().replace("’", "'").replace("‘", "'")
    t = t.replace("&", " and ").replace("%", " percent ")
    for pattern, repl in _CONTRACTIONS:
        t = re.sub(pattern, repl, t)
    t = _NUMBER.sub(_number, t)
    t = re.sub(r"[^a-z0-9'\-\s]", "", t)
    words = [w for w in t.split() if w.strip("-'") not in FILLERS]
    return " ".join(" ".join(words).replace("-", " ").replace("'", "").split())


def contains(transcript: str, phrase: str) -> bool:
    """`phrase` as whole words in `transcript`, both normalised."""
    return f" {normalize(phrase)} " in f" {normalize(transcript)} "


def word_errors(reference: str, hypothesis: str) -> dict | None:
    ref, hyp = normalize(reference), normalize(hypothesis)
    if not ref:
        return None
    out = jiwer.process_words(ref, hyp)
    return {
        "wer": round(out.wer, 4),
        "hits": out.hits,
        "substitutions": out.substitutions,
        "deletions": out.deletions,
        "insertions": out.insertions,
    }


# -- one run -------------------------------------------------------------------------


def server_events(events: Iterable[dict], name: str) -> list[dict]:
    return [
        {"t": m["t"], **m["data"]}
        for m in events
        if m.get("type") == "server-message"
        and isinstance(m.get("data"), dict)
        and m["data"].get("event") == name
    ]


def _clips(result: dict) -> list[dict]:
    """The clips the call played, with the `wait_for` each segment had."""
    played = [p for p in result.get("played") or [] if p.get("start") is not None]
    out = []
    for i, turn in enumerate(result.get("turns") or []):
        p = played[i] if i < len(played) else {}
        start = turn.get("speech_start")
        out.append(
            {
                "label": turn.get("clip"),
                "wait_for": p.get("wait_for"),
                "start": turn.get("start"),
                "speech_start": turn.get("start") if start is None else start,
                "speech_end": turn.get("speech_end"),
                "client_v2v_ms": turn.get("client_v2v_ms"),
                "bot_started_event": turn.get("bot_started_event"),
                "user_text": turn.get("user_text", ""),
                "bot_text": turn.get("bot_text", ""),
            }
        )
    return out


def _replies(events: list[dict], clips: list[dict]) -> list[dict]:
    records = [m for m in server_events(events, "turn_metrics") if m.get("v2v_ms") is not None]
    if not records:
        first = clips[0]["start"] if clips else None
        records = [
            {"t": m["t"], "turn": i + 1}
            for i, m in enumerate(
                m
                for m in events
                if m.get("type") == "bot-started-speaking" and first is not None and m["t"] > first
            )
        ]
    cuts = {x.get("turn"): x for x in server_events(events, "interruption")}
    replies = []
    for r in records:
        cut = cuts.get(r.get("turn"))
        client = next(
            (
                c["client_v2v_ms"]
                for c in clips
                if c["bot_started_event"] is not None
                and abs(c["bot_started_event"] - r["t"]) <= MATCH_SECS
            ),
            None,
        )
        replies.append(
            {
                "t": r["t"],
                **{k: r.get(k) for k in TURN_FIELDS},
                "client_v2v_ms": client,
                "interrupted": cut is not None,
                "interrupt_offset_ms": None if cut is None else cut.get("offset_ms"),
            }
        )
    return replies


def _overlaps(
    clips: list[dict], interruptions: list[dict], bot_spans: list[list[float]]
) -> list[dict]:
    out = []
    for i, c in enumerate(clips):
        if not c["wait_for"] or c["speech_start"] is None:
            continue
        s = c["speech_start"]
        until = clips[i + 1]["start"] if i + 1 < len(clips) else math.inf
        hit = next((x for x in interruptions if s <= x["t"] < until), None)
        over = next((b for a, b in bot_spans if a <= s < b), None)
        out.append(
            {
                "clip": c["label"],
                "speech_start": s,
                "interrupted_at": None if hit is None else hit["t"],
                "latency_ms": None if hit is None else round((hit["t"] - s) * 1000),
                "bot_quiet_ms": None if over is None else round((over - s) * 1000),
            }
        )
    return out


def _check(key: str, expected, actual, passed: bool) -> dict:
    return {"key": key, "expected": expected, "actual": actual, "passed": passed}


def score_run(
    scenario: Scenario, result: dict, events: list[dict], reference: str | None = None
) -> dict:
    """One run of `scenario`: its checks, §10 metrics per reply, barge-ins and WER."""
    clips = _clips(result)
    replies = _replies(events, clips)
    interruptions = server_events(events, "interruption")
    overlaps = _overlaps(clips, interruptions, result.get("bot_spans") or [])
    transcript = " ".join(
        m["data"].get("text", "").strip()
        for m in events
        if m.get("type") == "user-transcription"
        and isinstance(m.get("data"), dict)
        and m["data"].get("final")
    ).strip()
    cutoffs = [
        r["t"]
        for r in replies
        if any(
            c["speech_start"] is not None
            and c["speech_end"] is not None
            and c["speech_start"] < r["t"] < c["speech_end"]
            for c in clips
        )
    ]
    complete = result.get("complete", True) is not False
    errors = None if reference is None else word_errors(reference, transcript)

    checks: list[dict] = []
    e = scenario.expect
    if not scenario.record_only:
        if not complete:
            checks.append(_check("complete", True, False, False))
        if e.turns is not None:
            checks.append(_check("turns", e.turns, len(replies), len(replies) == e.turns))
        if e.interruptions is not None:
            n = len(interruptions)
            checks.append(_check("interruptions", e.interruptions, n, n == e.interruptions))
        if e.max_interrupt_latency_ms is not None:
            lat = [b["latency_ms"] for b in overlaps]
            worst = None if not lat or None in lat else max(lat)
            ok = worst is not None and worst <= e.max_interrupt_latency_ms
            checks.append(_check("max_interrupt_latency_ms", e.max_interrupt_latency_ms, worst, ok))
        if e.transcript_contains:
            found = [p for p in e.transcript_contains if contains(transcript, p)]
            ok = len(found) == len(e.transcript_contains)
            checks.append(_check("transcript_contains", e.transcript_contains, found, ok))

    return {
        "id": scenario.id,
        "kind": scenario.kind,
        "record_only": scenario.record_only,
        "complete": complete,
        "passed": None if scenario.record_only else all(c["passed"] for c in checks),
        "checks": checks,
        "turns": len(replies),
        "interruptions": len(interruptions),
        "false_cutoff": bool(cutoffs),
        "false_cutoff_at": cutoffs,
        "overlaps": overlaps,
        "transcript": transcript,
        "reference": reference,
        "wer": None if errors is None else errors["wer"],
        "word_errors": errors,
        "replies": replies,
        "clips": clips,
    }


def failed_run(scenario: Scenario, error: str) -> dict:
    """A run that produced nothing to score (the sim failed): it fails, rates skip it."""
    return {
        "id": scenario.id,
        "kind": scenario.kind,
        "record_only": scenario.record_only,
        "complete": False,
        "passed": None if scenario.record_only else False,
        "error": error,
    }


# -- many runs -----------------------------------------------------------------------


def percentiles(values: list[float]) -> dict:
    if not values:
        return {"p50": None, "p90": None, "n": 0}
    a = np.asarray(values, dtype=np.float64)
    return {
        "p50": round(float(np.percentile(a, 50))),
        "p90": round(float(np.percentile(a, 90))),
        "n": len(values),
    }


def _rate(runs: list[dict], kinds: tuple[str, ...], flag: Callable[[dict], bool]) -> dict:
    of = [s for s in runs if s["kind"] in kinds]
    n = sum(1 for s in of if flag(s))
    return {"rate": round(n / len(of), 4) if of else None, "count": n, "runs": len(of)}


def _missed(s: dict) -> bool:
    return not s["overlaps"] or any(b["latency_ms"] is None for b in s["overlaps"])


def aggregate(scores: list[dict]) -> dict:
    """Per-profile numbers over its runs (repeats included). Record-only runs are left out;
    runs with an `error` count as failed but have no measurements for the rates."""
    scored = [s for s in scores if not s.get("record_only")]
    ok = [s for s in scored if not s.get("error")]
    by_kind: dict[str, dict] = {}
    for s in scored:
        k = by_kind.setdefault(s["kind"], {"runs": 0, "passed": 0})
        k["runs"] += 1
        k["passed"] += s.get("passed") is True
    passed = sum(1 for s in scored if s.get("passed") is True)
    wers = [s["wer"] for s in ok if s.get("wer") is not None]
    return {
        "runs": len(scores),
        "scored": len(scored),
        "record_only": len(scores) - len(scored),
        "errors": len(scored) - len(ok),
        "passed": passed,
        "pass_rate": round(passed / len(scored), 4) if scored else None,
        "by_kind": by_kind,
        "false_cutoff": _rate(ok, FALSE_CUTOFF_KINDS, lambda s: s["false_cutoff"]),
        "false_barge_in": _rate(ok, FALSE_BARGE_IN_KINDS, lambda s: s["interruptions"] > 0),
        "missed_barge_in": _rate(ok, BARGE_IN_KINDS, _missed),
        "v2v_ms": percentiles([r["v2v_ms"] for s in ok for r in s["replies"] if r["v2v_ms"]]),
        # The pipeline's own share: v2v less the LLM's (6.1).
        "v2v_excl_llm_ms": percentiles(
            [r["v2v_excl_llm_ms"] for s in ok for r in s["replies"] if r.get("v2v_excl_llm_ms")]
        ),
        "client_v2v_ms": percentiles(
            [r["client_v2v_ms"] for s in ok for r in s["replies"] if r["client_v2v_ms"]]
        ),
        "interrupt_latency_ms": percentiles(
            [
                b["latency_ms"]
                for s in ok
                if s["kind"] in BARGE_IN_KINDS
                for b in s["overlaps"]
                if b["latency_ms"] is not None
            ]
        ),
        "wer": {"mean": round(sum(wers) / len(wers), 4) if wers else None, "n": len(wers)},
    }


# -- files and CLI -------------------------------------------------------------------


def load_run(run_dir: str | Path) -> tuple[dict, list[dict]]:
    """A run's `result.json` and `events.jsonl`."""
    d = Path(run_dir)
    result = json.loads((d / "result.json").read_text())
    events = [json.loads(line) for line in (d / "events.jsonl").read_text().splitlines() if line]
    return result, events


def score_dir(
    root: str | Path, suite: Suite, run_dir: str | Path, scenario_id: str | None = None
) -> dict:
    """Score a saved run. The scenario is `scenario_id`, else the run's `scenario.id`."""
    result, events = load_run(run_dir)
    sid = scenario_id or (result.get("scenario") or {}).get("id")
    if not sid:
        raise ValueError(f"{run_dir}: the run doesn't say its scenario; pass --id")
    scenario = suite.scenario(sid)
    return score_run(scenario, result, events, scenario.reference(root))


def describe(s: dict) -> str:
    """One line: verdict, id, failed checks, first reply's v2v, WER."""
    if s.get("error"):
        return f"ERROR {s['id']}: {s['error']}"
    verdict = "RECORD" if s["record_only"] else "PASS" if s["passed"] else "FAIL"
    bits = [
        f"{c['key']} {c['actual']} (want {c['expected']})" for c in s["checks"] if not c["passed"]
    ]
    v2v = next((r["v2v_ms"] for r in s["replies"] if r["v2v_ms"]), None)
    bits.append(f"replies {s['turns']}, interruptions {s['interruptions']}, v2v {v2v} ms")
    for b in s["overlaps"]:
        cut = (
            "not interrupted" if b["latency_ms"] is None else f"interrupted in {b['latency_ms']} ms"
        )
        bits.append(f"{b['clip']} over the bot: {cut}, bot quiet after {b['bot_quiet_ms']} ms")
    if s["wer"] is not None:
        bits.append(f"WER {s['wer']:.2f}")
    return f"{verdict} {s['id']}: " + "; ".join(bits)


def describe_aggregate(a: dict) -> str:
    def rate(r: dict) -> str:
        return "n/a" if r["rate"] is None else f"{r['count']}/{r['runs']}"

    wer = a["wer"]["mean"]
    excl = a.get("v2v_excl_llm_ms") or {"p50": None, "p90": None}
    return (
        f"passed {a['passed']}/{a['scored']} (record only {a['record_only']}, errors "
        f"{a['errors']}); false cut-off {rate(a['false_cutoff'])}, false barge-in "
        f"{rate(a['false_barge_in'])}, missed barge-in {rate(a['missed_barge_in'])}; "
        f"v2v p50 {a['v2v_ms']['p50']} / p90 {a['v2v_ms']['p90']} ms "
        f"(client {a['client_v2v_ms']['p50']} / {a['client_v2v_ms']['p90']}; "
        f"excl. LLM {excl['p50']} / {excl['p90']}); "
        f"interrupt latency p50 {a['interrupt_latency_ms']['p50']} ms; "
        f"mean WER {'n/a' if wer is None else f'{wer:.3f}'}"
    )


def main() -> int:
    ap = argparse.ArgumentParser(description="Score saved scenario runs against their suite.")
    ap.add_argument("runs", nargs="+", help="run folders (result.json, events.jsonl)")
    ap.add_argument("--suite", required=True, help="suite name under <root>/suites/")
    ap.add_argument("--root", default="/scenarios", help="has suites/, speech/ and noise/")
    ap.add_argument("--id", help="scenario id, for one run saved without it")
    ap.add_argument("--out", help="also write every score and the aggregate to this JSON file")
    args = ap.parse_args()
    if args.id and len(args.runs) > 1:
        ap.error("--id takes one run")
    try:
        suite = load_suite(args.root, args.suite)
    except SuiteError as e:
        print(f"suite: {e}", file=sys.stderr)
        return 2
    scores = []
    for run in args.runs:
        try:
            s = score_dir(args.root, suite, run, args.id)
        except (OSError, ValueError, KeyError) as e:
            print(f"{run}: {type(e).__name__}: {e}", file=sys.stderr)
            return 2
        (Path(run) / "score.json").write_text(json.dumps(s, indent=2) + "\n")
        print(describe(s))
        scores.append(s)
    agg = aggregate(scores)
    print(describe_aggregate(agg))
    if args.out:
        Path(args.out).write_text(json.dumps({"runs": scores, "aggregate": agg}, indent=2) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
