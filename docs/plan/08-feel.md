# Plan 08: feel — make it quick

**Date:** 2026-12-17, detailed 2026-12-18
**Status:** done: reviewed and committed; owner checks pending. SPEC §13 Phase 4 is still open: its exit
condition is "the targets met on at least one path", and the speaking and action targets can only be measured
with real turns (owner checks), while the interrupt target is not met. Comparing with `ClaudeAPIBrain` is plan
09, which waits for an API key.
**Based on:** `docs/research/feel.md`; SPEC §9 (targets and the eight tactics) and §13 Phase 4;
`docs/research/claude-code-measurements.md`; `docs/research/claude-code-brain.md` (early start, open questions 6
and 7).

## Goal

Meet SPEC §9's targets on Path A, and be able to show it:

| Target | Median |
|---|---|
| You stop talking → it starts speaking | ≤ 0.8 s with early start |
| You stop talking → first visible action | ≤ 1.5 s |
| You interrupt → it goes quiet | ≤ 0.4 s |
| One accessibility action | ≤ 150 ms |
| One see-then-act step | 1–2 s |

**Done means:**

- every turn records its stage times, numbers only;
- a script prints medians and p90s from them;
- an early turn can only look until it is confirmed;
- tool calls run one at a time, in order, and a failed step ends its batch.

## Design (summary — details in the research)

- **Timing:** `TurnTiming` (SosiaApp) marks speech end, turn sent, first word, first audio, first action and
  done. It emits `OSSignposter` intervals and appends one JSON line per turn to
  `~/Library/Logs/Sosia/timings.jsonl`: stage durations in ms, the turn-end reason, tool count, whether the
  turn was superseded. Never words. `scripts/timings.py` prints medians and p90s.
- **Provisional turns:** `TurnGate` (SosiaApp, Sendable). Conversation tells it when a turn starts, when the user
  speaks again, and when that speech ends in a turn or in nothing. Acting tools and `ask_confirm` await
  `gate.confirmed()`. It returns at once if the turn ended 500 ms ago and the user isn't talking; it returns
  false if a newer turn superseded it. Look and overlay tools don't wait.
- **One tool at a time:** `ClaudeCodeBrain` chains each tool task behind the previous one. `ToolResult` gains
  `endsBatch` (true for errors, declines, blocks and halts). The other calls of the same model response are
  answered with `skipped: …` without reaching the host. `toolStarted` is emitted when a call starts running.
- **Batching:** the system prompt asks for whole sequences, up to the next irreversible step.
- **Prepare while you talk:** `AppWarmer` spots a running app's name in the user's words and switches on its
  tree (`Snapshotter.warm`), once per app per session. It reads nothing, but it does set the tree switch (see
  "Different from the design").
- **Benchmarks:** `scripts/measure/brain/bench.py`, ready to run with the owner's OK.

## As built

| Part | Where | Notes |
|---|---|---|
| Stage times | `Talk/TurnTiming.swift`, `Conversation` | Speech end is dated from the listener's own times. One line per reply, written when it is heard or cut. Signposts: a `turn` interval and events for first word, audio and action (category `turn`) |
| Timing file | `TimingLog`, `~/Library/Logs/Sosia/timings.jsonl` | Numbers, a fixed end word, `wasted` and `session` (when Sosia woke). File mode 0600. Moved aside to `timings.old.jsonl` past 4 MB |
| Report | `scripts/timings.py` | Median and p90 per stage, against the targets; ends, wasted starts (in all and per session), tools per turn |
| Turn gate | `Talk/TurnGate.swift` | Settle 500 ms; looks again every 25 ms, so a new turn is noticed at once. Speech that comes to nothing lets the turn stand, but the settle still applies. If the audio stops mid-speech, the speech no longer holds the turn |
| Gate in the host | `SosiaToolHost.call` | Every tool but the looks (`ui_snapshot`, `screenshot`) and the overlay marks (`point`, `highlight`, `clear_marks`) waits. Superseded steps are logged (`superseded`) and say so to the model. A step past the gate is the turn's first visible action |
| One at a time | `ClaudeCodeBrain` lane | Each call waits for the one before. `toolStarted` comes when a call starts. After a result with `endsBatch` (errors, declines, blocks, halts, superseded), every later call is skipped until the model starts a new response (`message_start`), so it works whether the CLI sends a batch at once or one call at a time |
| Prompt | `Resources/system.md` | Batches, how skipping works, and `superseded` |
| Warming | `Tools/AppWarmer.swift`, `Snapshotter.warm` | Names of running Dock apps, matched as whole words; a vendor's app also by its own name ("Chrome") |
| Benchmark | `scripts/measure/brain/bench.py`, `bench_mcp.py` | Refuses to run without `--use-my-plan`. Each turn has a canned screenshot and snapshot attached. Every model at effort low |

**Different from the design, and why:**

- **The settle counts from when the turn is sent,** not from when the listener ended it. The two are within a
  few milliseconds unless an earlier reply is still being stopped, and then the later time is the safer one.
- **"First action" is when a step gets past the gate** (or a mark goes up), not `willAct`. The host notes it on
  the `TurnGate`, which knows the turn; the pointer starts moving then, which is the first thing the user sees.
  `clear_marks` doesn't count.
- **The skip is per model response,** not per queued call. Whether the CLI sends a batch's calls at once or
  each after the one before is answered isn't documented, so the brain uses `message_start` as the batch's edge.
- **Warming only switches the tree on.** The research suggested a snapshot thrown away too. A snapshot keeps its
  ids in `AXService`, so a thrown-away one would push out the snapshot the model is acting on. Instead
  `Snapshotter.take` waits only for what is left of the 300 ms after a warm.
- **Warming is once per app per session,** not per turn: the tree switch is once per process anyway.
- **Warming is not read-only.** It sets the same tree switch `ui_snapshot` sets (`AXEnhancedUserInterface` or
  `AXManualAccessibility`), in an app the user named, before the turn is confirmed. Merely naming Chrome
  switches its tree on until Sosia sleeps. It never launches, activates or reads an app. Owner check below.
- **A snapshot after the tree has settled walks once.** `Snapshotter.take` used to walk twice whenever it switched
  a tree on; now it waits only for what is left of the 300 ms, and walks once if the switch is older than that.
- **Tokens per step are not counted** (the earlier outline said to measure them). Path A's stream gives usage per
  turn, not per step; plan 09's API brain will have per-request usage.

## Targets: what can be said now

| Target | Median | Now | How measured |
|---|---|---|---|
| Stop talking → it starts speaking | ≤ 0.8 s | Not yet known with Claude, and **unlikely to be met** while Claude's first word alone is often over 0.8 s. Sosia's own part is 202 ms (p90 521 ms); Claude's first word was 0.4–2.7 s in the earlier sample | `tools/sim/run.sh` on 2026-12-18 (v2v p50 1393 ms with the scripted brain's fixed delay; "excl. LLM" 202 ms); `claude-code-measurements.md` |
| Stop talking → first visible action | ≤ 1.5 s | Owner check: needs Accessibility and real turns | `scripts/timings.py` after use |
| Interrupt → quiet | ≤ 0.4 s | **Not met:** p50 1180 ms in the sim | Spark's barge-in rule (0.4 s and two words) is ported exactly, as SPEC §6 asks; see plan 05's results. Changing it is the owner's decision |
| One accessibility action | ≤ 150 ms | Owner check (fixture test needs Accessibility) | `SOSIA_UI_TESTS=1 swift test --filter FixtureTests`; the action log's `ms` |
| One see-then-act step | 1–2 s | Owner check | `bench.py` (`act` task) and `timings.py` |

The sim's score is the same as plan 05's (33/47); nothing in this plan touches the listener or the speaker.

## Owner checks

- Use Sosia for a day, then run `scripts/timings.py`. Is 500 ms the right settle (research §7 question 1)?
- Run `python3 -I scripts/measure/brain/bench.py --use-my-plan` (about 90 turns of plan usage) and pick the
  model and effort.
- With Accessibility granted: a form-filling task, to see the batches the model sends and that a failed step
  skips the rest.
- Say "open Slack and …" with Slack running but its tree off: the first snapshot should be full at once.
- The interrupt target: keep Spark's rule, or try a faster one.
- Warming: is switching on a named app's tree before the turn is confirmed acceptable? It can change Chromium's
  window animations until Sosia sleeps. The alternative is to warm only after the turn is confirmed, which
  gives up most of the gain.
- Is the 0.8 s target realistic on Path A, given Claude's first-word time? Path B (plan 09) may do better.

## Checklist

- [x] `TurnTiming`: stage marks, signposts, the JSON line per turn; tests for the arithmetic (speech end from
      listener times) and that no words are written
- [x] `scripts/timings.py`: medians and p90s per stage from `timings.jsonl`
- [x] `TurnGate` with tests: confirmed after 500 ms; waits while the user talks; false when superseded; true
      when their speech comes to nothing
- [x] Conversation drives the gate; acting tools and `ask_confirm` wait on it; superseded tools say so; wasted
      starts counted in the timing line
- [x] One tool at a time in `ClaudeCodeBrain`; `ToolResult.endsBatch`; queued calls skipped after a failed step;
      tests with a fake host
- [x] System prompt: batching guidance
- [x] `AppWarmer` and `Snapshotter.warm`; matching tested
- [x] `sosia-sim` run for voice-to-voice and interrupt figures (speechy's scorer prints them)
- [x] Benchmark script ready; run with the owner's OK (owner check)
- [ ] Run the benchmark (owner check)
- [x] Targets table filled in with what can be measured here; the rest are owner checks
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [x] Commit and push

## Code review — 2026-12-18, against 1cc9dad

Three axes in parallel. Standards: no hard violations, 9 smells, 2 untested-logic near-misses. Spec: 4 partial,
2 soft, 5 "looks wrong". Correctness: 9 findings; the worst was a failing step not ending its batch. The owner
was away, so the choices below are mine; each "not fixing" is open to change.

### Fixes

- [x] [Correctness] A step that throws while running didn't end its batch: `withSnapshotAfterError` set
      `isError` after `init`, so `endsBatch` stayed false, and a queued Send could run after the typing failed.
      `endsBatch` is now computed (`isError || notDone`). Tests: `aStepThatFailsWhileRunningEndsItsBatch`,
      `anErrorEndsTheBatchHoweverItWasMade`
- [x] [Correctness] The skip relied on calls already being queued; if the CLI sends a batch's calls one at a
      time, nothing was ever skipped. Now every call is skipped until the next `message_start`. Test:
      `aBatchSentOneCallAtATimeIsSkippedToo`
- [x] [Correctness] "First action" was marked at `toolStarted`, before the gate's wait, the pointer and any
      confirm, so a superseded click counted. Now the host notes it on the gate when a step gets past it
- [x] [Correctness] The gate waited without end if speech started and the listener never ended it. Audio
      stopping now lets the turn stand
- [x] [Correctness] The gate confirmed lazily: a turn past its settle with only looks so far was held by later
      speech. `speechStarted` now confirms a settled turn first, and `isConfirmed` works without a waiter
- [x] [Correctness] `confirmed()` didn't check cancellation before its first answer. It does now
- [x] [Correctness] `lane` wasn't reset in `stopTools`, so a slow cancelled call could hold up the next turn's
      first tool. It is reset now
- [x] [Correctness] `speechStoppedMs` survived `speechIgnored` and sleep, so a stale value could backdate a turn.
      Cleared on both, and on wake
- [x] [Spec] Speech that came to nothing confirmed the turn at once, inside the settle. Now it only stops holding
      it; the settle still applies. Test: `speechThatComesToNothingInsideTheSettleStillWaitsForIt`
- [x] [Spec] `clear_marks` counted as the first visible action. Not any more
- [x] [Spec] Wasted starts couldn't be counted per session. Lines carry `session`; `timings.py` prints them per
      session
- [x] [Spec] The benchmark attached no screenshot or snapshot. Each turn now has the canned ones; Sonnet runs at
      effort low like the others; the header says the tool descriptions are shorter than Sosia's
- [x] [Spec] Phase 4's exit condition, the deferral of `ClaudeAPIBrain`, the dropped token count, warming not
      being read-only and the snapshot walking once are now recorded above
- [x] [Spec] The 0.8 s target: the table now says it's unlikely on Path A while Claude's first word is slow
- [x] [Spec] Nothing checked the 500 ms default. Test: `theSettleIsHalfASecond`
- [x] [Standards] Tool names were listed twice. `SosiaToolHost.looks` and `.marks` are the one list;
      `readOnly` and `TurnTiming.isSeen` read them
- [x] [Standards] Mysterious names: `timings` is `timingLog`, `stages` is `turnTiming`, `still` is `isAwake`
- [x] [Standards] `Conversation.mark` repeated `TurnTiming.mark`'s check: `mark` returns whether it marked
- [x] [Standards] The stage-to-signpost switch is `Stage.signpostName`
- [x] [Standards] Hand-written Duration conversion: AXKit has `Duration.seconds`
- [x] [Standards] `TurnTimingTests` has its own file
- [x] [Standards] Untested logic: `TreeEnabler.stillFilling` has tests through a `switchedOn(pid:at:)` seam;
      `eachReplyWritesItsTimingLine` checks Conversation writes a full line
- [x] [Standards] The research's skip message now matches the code's

### Not fixing

- [Standards] One outcome enum in place of `isError` and `endsBatch`: with `endsBatch` computed, an error
  that doesn't end its batch can't happen any more. `isError` maps straight onto MCP's field, so it stays.
- [Standards] A `ToolLane` type: the lane is now one task and one flag, cleared in one place.
- [Standards] A helper for the halted result: each site logs differently, and the words already come from
  `halt.words`.
- [Correctness] The warmer uses the shared accessibility queue, so naming a hung app could delay the first
  snapshot by the AX timeout. It is one set call per app per session; left as is, and noted for the owner check
  on warming.
- [Correctness] `heard` lists running apps on each partial: a cheap call, a few times a second at most while
  the user talks.
- [Spec] The bench's tools have shorter descriptions than `ToolSchemas`. Matching them exactly would mean
  generating the list from Swift; the bench compares models, and its header now says so.
- [Spec] The idle-test fix in `TalkTests` and the moved prompt sentence are outside the plan but small and
  needed (a flaky test; clearer wording).
