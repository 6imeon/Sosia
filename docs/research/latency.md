# Research: speech to action — where the time goes, and what cuts it

**Date:** 2026-12-20
**Status:** researched and measured on Path A (the owner's Max plan, with the owner's approval). Path B not measured.
**Asked for:** "figure out how to decrease latency and the time from speech to action … do some testing on the
suggestions to see if any decrease latency and time to action but never degrade quality".

## Summary

- **Listening is not the problem.** In 334 of the owner's turns, the turn ended and went to Claude 200 ms after
  the last word, every time.
- **The wait is model rounds, not Sosia's tools.** A click takes 69 ms (median), a key 96 ms. Each model round
  costs about 0.9 s before its first token, plus thinking in about a third of rounds (0.2–0.8 s), plus writing the
  call (about 0.5 s).
- **Most of the long pause is extra rounds.** A look before acting adds a whole round (1.1–1.4 s). The CLI also
  adds a round when Sosia ends a turn silently (1.1 s, in about one acting turn in five).
- **The screen in the turn note is the big win.** With the front window's snapshot in the first message, the first
  real step came **1.1 s sooner at the median and 1.5 s sooner at p90**, and the graded pass rate went **from
  39/42 to 42/42**. The model never looked again, and stopped using `open` to look. On a fresh wake the first step
  came **1.4 s sooner** (3.0 s to 1.6 s; p90 4.1 s to 2.1 s), with the same pass rate.
- **One CLI switch removes the extra round after a silent finish.** With `CLAUDE_CODE_TERMINAL_MCP_TOOLS` naming
  every Sosia tool but the two looks and `wait_for_user`, the CLI's "no visible output" prompt went from 5 in 25 turns to none, and the model still
  spoke every time it had something to say. On a fresh wake that prompt fired in 24 of 32 turns, at about 0.9 s
  each.
- **Some things did nothing:** a smaller prompt or fewer tools (first-token time is the same), the CLI's
  "non-essential traffic" switches, a batching rule in the prompt.
- **Sosia adds 0.3–1.2 s after each acting step**: the settle wait, then a window snapshot, then a frame, one
  after another. Not measured in the app yet.
- **Fast mode** would speed each round's output by up to 2.5 times, but on the Max plan it is paid from usage
  credits, outside the plan. Not tested.

## 1. What the owner's logs say

From `~/Library/Logs/Sosia/timings.jsonl` (numbers only) and the action logs, 18–20 December 2026.

| Stage, from the last word | Turns | Median | p90 |
|---|---|---|---|
| Turn ended | 334 | 200 ms | 200 ms |
| Sent to Claude | 334 | 200 ms | 205 ms |
| First tool | 255 | 2,074 ms | 4,751 ms |
| First visible action | 222 | 2,417 ms | 5,427 ms |
| Starts speaking | 289 | 4,115 ms | 13,242 ms |
| Claude done | 290 | 4,658 ms | 19,647 ms |

| Tool | Steps | Median | p90 |
|---|---|---|---|
| click | 241 | 69 ms | 251 ms |
| key | 121 | 96 ms | 604 ms |
| ui_act | 93 | 53 ms | 207 ms |
| scroll | 89 | 246 ms | 467 ms |
| open | 49 | 47 ms | 1,230 ms |

- In about 80% of turns the first tool is the first action. In the rest, a look or a checklist came first, and
  the first action came 0.6–5.4 s later.
- 49 turns were superseded; 43 of those were started for nothing.
- "Starts speaking" is late partly by design: words after a tool are held until they pass 160 characters or the
  turn ends (`Narration.swift`), and the mark is set when words are said, not when they arrive.
- The action log's `ms` covers only the step itself, not the settle wait or the look after it.

## 2. Where a round's time goes (measured)

`scripts/measure/brain/bench2.py`: one `claude -p` with Sosia's exact flags, the real `system.md` and the real 26
tool schemas (`tools.json`, from `ToolSchemas.swift`), served in process as Sosia does. Canned Mail and Finder
screens, seven graded tasks, Opus 5.5 at effort low. Tool times simulated: a look 120 ms, a step 300 ms.

| Part of a round (baseline medians) | ms |
|---|---|
| Wait for the first event from the server | 937 |
| Thinking, in about a third of rounds | 434 |
| Writing the tool call | about 500 |
| The tool (simulated) | 310 |

| Prompt (5 turns each, small sample) | First token, median |
|---|---|
| Sosia's full prompt and tools, about 17k cached tokens | 862 ms |
| Nine core tools, about 8.5k tokens | 856 ms |
| One line, no tools | 946 ms |

The prompt is read from cache (21–23k tokens a round, 2–4 uncached), so its size doesn't change the wait.

**How the CLI sends tool calls.** Each `tools/call` reaches Sosia 0 ms after its `tool_use` block ends (281 of
281), before the message ends. In a batch, the first step runs while the model writes the next.

**Running calls at once.** The CLI sends the next call only after the last is answered, unless the tool is marked
`readOnlyHint`. Sosia's own lane runs calls one at a time anyway, and two looks in one response were rare (4 of
about 490 rounds).

**Interrupt and cold start.** An interrupt was answered in 3–9 ms (10 of 10 under 1 s), and the process carried
on. A cold start: 214 ms to `initialize`, 842 ms to the first token of the first turn.

## 3. The variants tested

Six runs of each task per variant, interleaved; 23–24 acting turns and 42 turns per variant.

| ms, median / p90 | Baseline | Screen in the note | Env switches | Read-only hint | Screen + batch rule |
|---|---|---|---|---|---|
| First real step, from the last word | 2,779 / 3,559 | **1,648 / 2,031** | 2,091 / 3,454 | 2,651 / 3,783 | **1,587 / 1,832** |
| Rounds before the first real step | 1 | 0 | 0–1 | 1 | 0 |
| First token, round 1 | 922 / 1,091 | 930 / 1,115 | 898 / 1,219 | 912 / 1,011 | 909 / 1,065 |
| Thinking, rounds that had it | 434 / 771 | 279 / 475 | 293 / 542 | 340 / 827 | 220 / 449 |
| Acting turn done | 5,965 / 9,591 | 4,897 / 7,294 | 5,564 / 9,353 | 6,836 / 10,524 | 4,488 / 7,695 |
| Pass rate | 39/42 | **42/42** | 38/42 | 41/42 | **42/42** |
| `open` used to look | 8 | 0 | 5 | 6 | 0 |

- **Screen in the note** (the front window's `ui_snapshot`, taken at the end of speech and marked as data): the
  only change that cut latency, and it raised quality. Without it, the model refused a Finder task three times,
  believing Mail was in front, and opened Finder twice when it didn't need to.
- **Env switches** (`CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`, `DISABLE_TELEMETRY`,
  `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS`, `CLAUDE_CODE_DISABLE_AUTO_MEMORY`): first-token time the same within
  noise. Its better first-step median came from the model remembering earlier screens.
- **Read-only hint**: nothing, for the reason in §2.
- **Batch rule** on top of the screen: rounds unchanged. After Reply, the model still waits for the new snapshot to
  find the message field, which is right.
- **Caveat:** each process ran seven tasks as one conversation, so the baseline could act from memory of earlier
  screens. That flatters the baseline.

### Fresh wake

Each task in its own warmed process, so the model can't act from memory of earlier screens. Four runs per task.

| ms, median / p90 | Baseline | Screen in the note |
|---|---|---|
| First real step | 3,001 / 4,082 | **1,593 / 2,052** |
| Turn done | 6,653 / 12,231 | **6,212 / 8,168** |
| "No visible output" prompt added | 9/16 | 15/16 |
| Pass rate | 16/16 | 16/16 |

On a fresh wake the model usually obeys "say nothing", so the CLI's extra round (§4) eats part of the gain.

## 4. The CLI's extra round after a silent finish

`system.md` asks Sosia to say nothing after a step that speaks for itself. When the model does that, CLI 2.1.286
adds a user message, "[Your previous response had no visible output. Please continue and produce a user-visible
response.]". That costs another round (1,062 / 1,457 ms) and makes Sosia say a confirmation the spec wants
silent. It happened in 23 of 210 turns, all acting turns (about one in five).

## 4b. The switch that stops it

CLI 2.1.286 reads `CLAUDE_CODE_TERMINAL_MCP_TOOLS`, a comma-separated list of full tool names. It sits in the
CLI's ordinary table of environment variables, not among the test ones, with no flag around it. When the model's
last response is empty and ends the turn, and an earlier reply in the same turn called a listed tool that
succeeded, the CLI doesn't add its prompt. An error result doesn't count, and a turn with no tool still gets the
prompt. Two minor uses: resuming saved sessions (Sosia saves none), and a status summary inside the CLI that reads
the text of listed tools (`type`, `write`, `note`). It is not in Claude Code's published docs, so it may change
with the CLI.

Screen in the note, with and without it, five tasks as one conversation, 25 turns each:

| | Without | With |
|---|---|---|
| "No visible output" prompt added | 5/25 | **0/25** |
| Turns that ended without words | 0/25 | 11/25, all after a plain step (open, reply, delete) |
| Last step to turn end, median / p90 | 1,151 / 2,339 ms | **1,010 / 1,760 ms** |
| Spoke when it should (an answer, or a question for the owner) | 10/10 | 10/10 |
| Pass rate | 25/25 | 25/25 |

No turn ended before its steps were done: the switch only lets a turn end without words.

## 5. Sosia's own time after each step (from the code, not measured)

| What | Where | Cost |
|---|---|---|
| Settle wait after click, key and scroll | `SosiaToolHost.swift` (after `log`), `SettleRule`, `Pace.settleCap` | at least about 210–250 ms; up to 700 ms at Fastest, 1.5 s at Steady; video always hits the cap |
| Fixed wait after `open` | same place | 400 ms, then the settle wait |
| Window snapshot after every step | `report`, `look` | up to 400 ms; a thin Chromium tree adds 300 ms and a second walk |
| Frame after event steps | `withFrame` | about 20–60 ms to encode (estimate), after the snapshot, not beside it |
| AX action waiting for a change | `Hands.swift` | up to 300 ms when nothing changes |

These feed correctness: the model needs to see what a step did. Measure each part in the app before shortening
any of them.

## 6. From the research (not measured here)

| Idea | Saving | Quality risk | Path |
|---|---|---|---|
| Fast mode on Opus 5.5 | output up to 2.5 times faster, not first token | none stated | A: `--settings '{"fastMode":true}'`, paid from usage credits only; B: `speed: "fast"`, twice the price |
| Path B: start each tool at its block's end, not after the whole message | 0.2–1 s on batches (estimate) | low, if calls stay in order | B |
| Path B: message threads beta | lower, steadier first token (no figure published) | thread limits; see the doc | B |
| Path B: warm the connection and the cache when speech starts | 0.1–0.3 s on the first request after idle (estimate) | none | B |
| Simple commands handled locally ("pause the music") | about 1.8 s to 0.1 s for those | a misheard command; keep it narrow and never irreversible | local |
| A short spoken "On it" at the end of speech | how long the wait feels, not the action | talking too much | local |
| Replaying known routines | large, for repeated tasks only | stale UI; every step still checked and gated | local |
| Sonnet 5.5 with thinking between tools only, or Haiku 5.5 | fewer thinking pauses | high; needs an eval | both |
| Semantic end of turn | small; already at 200 ms | — | local |

Sources: Anthropic's fast mode, prompt caching, message threads, effort and computer use pages, and Claude Code's
fast mode, model configuration, environment variables and prompt caching pages, read 20 December 2026;
OSWorld-Human (arXiv 2506.16042); UFO2 documentation; PreAct (arXiv 2606.17929); LiveKit's turn detector docs.

## 7. What to build (plan 33)

| Change | Measured effect | Quality |
|---|---|---|
| The front window's snapshot in the turn note, taken as speech ends, refreshed if focus moved, fenced and limited like any look | first step 1.1–1.4 s sooner, p90 1.5–2 s | better: 39/42 to 42/42 |
| `CLAUDE_CODE_TERMINAL_MCP_TOOLS` with every Sosia tool but the looks and `wait_for_user`, in Path A's environment | about 0.9 s off most silent acting turns | same; silent finish as the spec asks |
| Time each round and each step in the app: model first token, thinking, Sosia's settle, snapshot and frame | needed before touching the settle wait | — |
| Path B: run each tool when its block ends | estimate only | low |

Not worth building: a smaller prompt, fewer tools, the CLI's traffic switches, a batching rule, the read-only
hint.

Needs the owner: fast mode, because on the Max plan it is paid from usage credits.

## 8. Not checked yet

- Sosia's own per-step time in the app (settle, snapshot, frame), and model time per round on real turns. The
  timing file can't split them today.
- Fast mode, on either path.
- Path B, all of it: there is no API key in use for testing.
- The tool times in the benchmark were simulated, and the screens were canned. The samples are small (16–42 turns
  per arm): the first-step gain and the prompt counts are clear; turn-done differences are within noise.

The benchmark is `scripts/measure/brain/bench2.py` (with `bench2_world.py`, `bench2_screen.swift`, `tools.json`
and `extract_tools.py`, since replaced by the ToolListExport test). It used 410 turns of the owner's plan.
