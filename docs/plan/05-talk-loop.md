# Plan 05: the talk loop — voice in, voice out

**Date:** 2026-12-17
**Status:** done. Built, reviewed and checked by hand in the running app.
**Based on:** SPEC §6, §9, §10 (states) and §13 Phase 1; `docs/research/claude-code-measurements.md` §3 (one
process per conversation, interrupt by control request, heard words as a note);
`docs/research/listening.md` and `docs/research/talk-loop-harness.md` (the scenario harness); and plans 01–04.

## Goal

Press ⌃Space, talk, and Sosia answers out loud through Claude on the Max plan. Talking over it stops it at
once. The island shows the state and the words. This is SPEC Phase 1, "talk".

**Done means:**

- A spoken conversation works in the running app, with barge-in.
- The scenario harness runs speechy's `core-v1` suite through the Listener, a scripted brain and the Speaker's
  output path, and speechy's `score.py` scores it.
- The scores are recorded against Spark's.

SPEC §13 sets a higher bar for Phase 1: "speechy's suite scores at least as well as Spark does". This plan
records the scores; it does not meet that bar yet (33/47 against 37/47, see Results). The gap is echo, which
the Mac's echo canceller should close, and that needs the manual check to confirm.

## Design

- **`Conversation` (in `SosiaApp`):** an actor that owns one wake-to-sleep session. It wires AudioIO frames →
  `ListeningLoop` → turn text → `Brain.send` → words → `ReplyChunker` → `SpeakQueue` → AudioIO.
- **States** (SPEC §10), driven from the events:

  | State | Shown when |
  |---|---|
  | idle | nothing visible |
  | listening | awake, nothing heard yet |
  | hearing you | speech has started |
  | working | the turn ended and Sosia is waiting for the brain |
  | speaking | the first audio is playing |
  | waiting for you | a question or confirm is up |

- **Interrupt:** a listener interrupt event (0.4 s of speech and 2 words) does three things at once:
  - `SpeakQueue.interrupt()`, so the audio fades within 150 ms;
  - `Brain.interrupt()`;
  - the overlay goes to hearing you.

  Words that hadn't been played become a note on the next user frame: "You were cut off after: …" (SPEC §6.3).
- **Voice note** on each user frame (SPEC §6.4): a short "voice conversation; keep it brief and speakable"
  marker. The system prompt stays stable.
- **Warm at wake:** `Brain.prepare()` and the model warm-up run at app launch. Wake only arms the microphone.
- **Mic permission** is asked on the first wake, with a one-line reason.
- **Sleep:** an Esc-Esc, Stop or ⌃Space press while awake stops all audio, interrupts the brain and closes the
  session. Idle for 30 s after the last reply also ends the session.
- **Progress line:** after 12 s with no speech while working, say a short progress line (SPEC §6.3).
- **Harness:** `sosia-sim` is an executable. It runs speechy scenario WAVs through `FileAudioIO`, the
  Listener, a scripted brain (fixed replies with a set delay) and the Speaker in virtual time. It writes
  `result.json` and `events.jsonl` in speechy's shape, and `tools/sim/score.py` scores them.

## As built

Where the build differs from the design above, and why.

| Design said | Built | Why |
|---|---|---|
| `Conversation` owns one wake-to-sleep session | `Conversation` (actor) holds the turn logic; `Talk` (main actor) owns the microphone, voice, brain and listener and lives as long as the app. After a session that had turns, sleep shuts Claude down and starts a new one in the background (`LaunchingBrain.startOver`) | Each wake is a new conversation (SPEC §7.2), and the next wake still finds Claude warm (SPEC §9 point 7) |
| The harness runs WAVs through `FileAudioIO` | `sosia-sim` drives `Listener` directly, frame by frame, and renders `Playback` itself on the same virtual clock | Echo needs the Speaker's real output on the caller's clock; `FileAudioIO` runs on its own clock |
| `tools/sim/score.py` | speechy's `score.py` and `suite.py`, copied into `tools/sim/speechy_sim/` with a source line, run with `uv` | Same scoring as Spark's run. `prepare.py` turns the YAML suite into JSON for Swift |
| The note says "You were cut off after: …" | "The user cut in. They heard your last reply up to: "…". They didn't hear the rest." (`TalkWords.cutOff`) | Names the words actually played, from a mark per chunk |
| Voice note: "keep it brief and speakable" | Spark's voice note, without its "put tables on screen" part (`TalkWords.voiceNote`) | Spark's wording was tested; Sosia has no screen panel yet |
| A killed process gets a `shouldQuery: false` summary | The first turn of a fresh process carries a recap of the conversation in its note | One frame instead of two; the recap only goes after a lost process, never on the first start |
| Progress line after 12 s | Every 12 s of quiet work, from the step's summary ("Still opening Mail."), at most 3 a turn | One line could be followed by minutes of silence |
| — | Speech starting before any of the reply is heard, and before any tool ran, holds the reply: the brain goes on, but its words wait. If the speech makes a turn, the turn supersedes the reply; if it comes to nothing (a cough), the reply goes on | The first scenario run showed replies to half a question played over its second half (6 of 11 false cut-offs). Cutting at once fixed that but lost the answer on a cough (review, below). Words already given to the speaker still play |
| Listener ported exactly | The Listener also emits `speechIgnored` when a turn ends with no words | Spark said nothing there, so Sosia waited for a turn that never came: the island stuck on "hearing you" and idle never fired. No setting changed |

Flushing the Speaker at `content_block_start` was considered and not done: `toolStarted` already ends the
message, and no gap was heard in tests. Plan 06 looks again with real tools.

## Results: `core-v1` against Spark

Run with `tools/sim/run.sh` on 2026-12-17: Phonon's voice (Maeve), the scripted brain's default 1191 ms think
time, 180 ms echo path. Spark's figures are from speechy's run of 2026-10-21 (`docs/research/talk-loop-harness.md`
§4.1).

| Measure | Sosia | Spark |
|---|---|---|
| Passed | 33/47 | 37/47 |
| clean | 7/7 | 7/7 |
| pause | 8/9 | 9/9 |
| filler | 2/2 | 2/2 |
| backchannel | 5/6 | 5/6 |
| barge-in | 0/3 | 0/3 |
| echo | 0/9 | 3/9 |
| noise | 9/9 | 9/9 |
| jargon | 2/2 | 2/2 |
| False cut-off | 1/11 | 0/11 |
| False barge-in | 10/15 | 7/15 |
| Missed barge-in | 0/3 | 0/3 |
| Interrupt latency p50 | 1180 ms | 1383 ms |
| v2v p50 / p90 | 1393 / 1712 ms | 2023 / 3456 ms |
| v2v without the LLM, p50 | 202 ms | 778 ms |
| Mean WER, without echo | 0.037 | 0.041 |

How to read it:

- **Time is virtual.** Model compute takes no time on the clock, so v2v is the Listener's end-of-turn delay
  plus the think time. The real figure needs the manual check. Each turn's `stt_ms` and `smart_turn_ms` record
  the compute the clock left out (tens of milliseconds).
- **Echo:** the sim has no echo canceller. The echo of Sosia's own reply lasts 0.4 s and has two words, so it
  interrupts by the rule (SPEC §6.1), and the bot then answers itself. Spark passed the three −30 dB scenarios
  and Sosia doesn't; why is not known. Telling the Listener that Sosia is still speaking for 0.35 s after the
  audio ends, as Pipecat did, changed nothing (tried with a sim flag, since removed). On the Mac, voice
  processing removes the echo before the Listener hears it; the manual check covers that.
- **Run to run**, one borderline scenario can flip: `pause-2.0-garden` passed in two full runs out of three.
  Parakeet's encoder runs on several threads, which isn't bit-exact.
- **Jargon 2/2 uses speechy's vocabulary list** (`fast.yaml`), as Spark's run did. The app's Listener has no
  vocabulary yet, so in the app those names may come out wrong.
- **Latency against the later subset:** speechy's later runs reached about 530 ms without the LLM (research
  §4.2). Sosia's 202 ms is virtual time and isn't comparable until the manual check.
- **`pause-2.0-edinburgh`:** the turn ends 0.3 s after a finished sentence, and the virtual clock answers before
  the 2 s pause is over. Spark's real pipeline answered about 600 ms later and missed it. With the think time
  raised by that 600 ms (`--think-ms 1791`) it still fails by 90 ms, and the pass count stays 33.
- **Barge-in:** all three interrupt (none missed) but take 1.0–2.3 s against a 0.4 s target, as Spark's did.
  The 0.4 s-and-two-words rule needs Parakeet's words at a pause, so a barge-in that runs on without a pause
  waits. A faster rule is a change to Spark's settings, so it waits for the owner (SPEC §6).
- **`backchannel-i-see`:** "I see" is two words and lasts 0.4 s, so it interrupts by the rule.
- **What the sim runs:** the Listener, `Playback` and the Speaker's text and trim steps are Sosia's own code.
  The turn rules (a new turn cuts, an interrupt cuts, early speech holds) are copied from `Conversation` into
  the sim, not run from it, so a change to one must be made in both.

### `tools/sim` dependencies

Python 3.12, managed by `uv` with `exclude-newer = 2026-12-10`, locked in `tools/sim/uv.lock`. Development
only, never bundled.

| Package | Version | Released |
|---|---|---|
| jiwer | 4.0.0 | 2025-06-19 |
| numpy | 2.5.4 | 2026-10-10 |
| pydantic | 2.14.1 | 2026-10-11 |
| pyyaml | 6.0.3 | 2025-09-25 |
| pydantic-core (via pydantic) | 2.50.1 | 2026-10-11 |
| annotated-types (via pydantic) | 0.8.0 | 2026-07-23 |
| typing-extensions (via pydantic) | 4.16.0 | 2026-07-02 |
| typing-inspection (via pydantic) | 0.4.5 | 2026-11-04 |
| rapidfuzz (via jiwer) | 3.14.7 | 2026-12-01 |
| click (via jiwer) | 8.5.1 | 2026-11-06 |

speechy pins older patch releases of the indirect packages; these are newer and still past the 7-day rule.

### Manual check, 2026-12-17

The owner ran eight checks in the running app. All passed; no times were noted.

| Check | Result |
|---|---|
| Short question, headphones | Pass |
| Follow-up uses the earlier answer | Pass |
| Interrupt mid-answer, new question | Pass |
| Pause mid-question is not cut off | Pass |
| Cough while working; the answer still comes | Pass |
| Esc twice stops at once | Pass |
| Speakers; no reply to its own voice | Pass |
| 30 s idle sends it to sleep | Pass |

## Checklist

- [x] `Conversation` actor wiring AudioIO → Listener → Brain → Speaker → AudioIO
- [x] State mapping to `Overlay.setPhase`, and captions (yours, then Sosia's) on the island
- [x] Barge-in: listener interrupt → fade, brain interrupt, state change; the unheard words go in a note on the next frame
- [x] Voice note on each user frame; the system prompt left unchanged
- [x] Warm at launch (brain process, models); wake arms the mic only
- [x] Mic permission on first wake, with a reason line
- [x] Sleep paths: Esc-Esc, Stop, ⌃Space while awake, 30 s idle
- [x] Progress line after 12 s of silence while working
- [x] Brain error words (signed out, limit reached, CLI missing) spoken and shown
- [x] `sosia-sim` harness: scenario WAV → events in speechy's format; scored by `score.py`
- [x] Run `core-v1`, and record the scores against Spark's in this plan
- [x] Manual check in the running app: a short chat, an interruption, Esc-Esc (see "Manual check" below)
- [x] From plan 02's review: `.done(.refused)` spoken plainly; `system/api_retry` gives "slow to answer" words; the
  usage warning shown once per window, not spoken; after a killed process, the fresh one gets a
  `shouldQuery: false` summary of the conversation; consider flushing the Speaker at `content_block_start`
  (tool use) if the gap before `toolStarted` is heard
- [x] From plan 04's review: `SpeakQueue` reports where each chunk's audio ends (a mark per chunk), so the
  barge-in note can name the words actually played; read the voice from `SosiaSettings.voice` (`VoiceChoice`)
  and `prepare()` it at launch; watch `AudioEngine.running` and say so when audio stops
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [x] Commit and push (no recordings, secrets or personal data staged)

## Code review — 2026-12-17, against 6772a11

Three reviewers (Standards, Spec, Correctness) read the uncommitted plan 05 work.

### Fixes

- [x] [Correctness, Spec] Speech with no words left the session stuck on "hearing you", idle never fired, and
  with the cut-on-speech rule a cough lost the answer (`Conversation.swift`, `Listener.swift` `endTurn`) — the
  Listener emits `speechIgnored` for a turn with no words; early speech now holds the reply instead of cutting
  it. Tests: `speakingAgainBeforeHearingAnythingHoldsTheReplyAndATurnDropsIt`,
  `aSoundWithNoWordsLetsAHeldReplyGoOn`
- [x] [Correctness] Stop didn't reach a turn whose brain was still being made (`LaunchingBrain.send`) — a stop
  count, checked under the lock as the turn is sent; `endReply` cancels the turn's task. Test:
  `stopReachesATurnWhoseBrainIsStillBeingMade`
- [x] [Correctness] A turn waiting for the brain to stop could survive a sleep and a quick wake
  (`Conversation.sleep`) — sleep bumps the turn count
- [x] [Correctness] A progress line could split a sentence the brain was still streaming
  (`Conversation.progressTick`) — the brain's words now reset the quiet timer
- [x] [Correctness] The microphone ran with nothing listening when the speech models failed (`Talk.wake`) — it
  stays off and the island says why
- [x] [Correctness, Standards] Errors logged as public could hold a home-folder path (`Talk.swift`) — logged as
  private, as elsewhere
- [x] [Spec] Stop waited behind a wake still asking for the microphone (`Talk.sleep`) — the conversation sleeps
  at once; only the microphone stop is queued, and a queued wake checks it's still wanted
- [x] [Spec] One Claude conversation ran across every wake, against SPEC §7.2 — a session that had turns gets
  a fresh Claude at sleep (`LaunchingBrain.startOver`); the transcript and cut-off note are cleared. Test:
  `startingOverShutsTheOldBrainAndReadiesANewOne`
- [x] [Spec] The plan lowered SPEC §13's Phase 1 bar without saying so — "Done means" now says the bar isn't met
- [x] [Spec] The echo explanation didn't cover −30 dB — the Pipecat tail idea was tried and recorded; the cause
  stays open
- [x] [Spec] Jargon used a vocabulary the app lacks; the sim copies rather than runs the turn rules; run-to-run
  variation — all noted under Results
- [x] [Spec] `result.json` had no `mix` field — added, as speechy's `Mix.describe`, with the noise seed passed
  through from `prepare.py`
- [x] [Standards] `sosia-sim/main.swift` didn't name what it ports — names speechy's `run_scenario.py` and
  `mixer.py`
- [x] [Standards] `recapNote` sat between `dropProcess` and its doc comment (`ClaudeCodeBrain.swift`) — moved
- [x] [Standards] `LaunchingBrain` had no tests — three added (`LaunchingBrainTests`)
- [x] [Standards] `try? listener.hear` hid failures in the sim — it now throws
- [x] [Standards] `Microphone.isOn` unused — removed; `NoTools` moved from `LaunchingBrain.swift` to
  `Talk.swift`

### Not fixing

- [Standards] `sosia-sim`'s `Mix` helpers have no tests — an executable target can't be imported by tests; the
  scorer reading all 47 runs without errors, and the spans matching speechy's figures, is the check for now
- [Spec] Comparing the output shape with speechy's `barge-in-wales` fixture first (research, harness step 11) —
  not done as a test; the scorer reads every run without errors
- [Spec] Real-time mode (research, step 12) — the manual check measures real latency instead
- [Spec] `bot-output` per sentence heard, rather than per whole reply — the scorer doesn't use it
- [Spec] "waiting for you" is never shown — it belongs to questions and confirms, which come with plan 06
- [Spec] Items handed on from earlier plans — provisional turns and early start (plan 02), an overall turn
  timeout (plan 02), the model list in settings (plan 02), plan-usage figures on the overlay (plan 02) and the
  Core ML benchmark (plan 03) — move to plan 07 (the Edge look: overlay and settings) and plan 08 (feel: latency)
- [Standards] Smells: the per-reply fields reset together (Data Clumps), the repeated `reply == self.reply`
  guard, the 400-line `run` in `sosia-sim`, `turns` as a generation counter, `notice` and `caption` shown the
  same way — judgement calls; the Conversation fields are worth a `Reply` struct when plan 06 adds tool state
- [Correctness, note for plan 06] The recap and cut-off notes carry the user's and Sosia's words inside the
  harness note. Once Sosia reads screen text aloud, that text could come back with harness authority (SPEC §11:
  text on screen is data) — plan 06 must mark quoted words as data
