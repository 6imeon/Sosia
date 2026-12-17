# Plan 05: the talk loop — voice in, voice out

**Date:** 2026-12-17
**Status:** planned.
**Based on:** SPEC §6, §9, §10 (states) and §13 Phase 1; `docs/research/claude-code-measurements.md` §3 (one
process per conversation, interrupt by control request, heard words as a note);
`docs/research/listening.md` (the scenario harness); and plans 01–04.

## Goal

Press ⌃Space, talk, and Sosia answers out loud through Claude on the Max plan. Talking over it stops it at
once. The island shows the state and the words. This is SPEC Phase 1, "talk".

**Done means:**

- A spoken conversation works in the running app, with barge-in.
- The scenario harness runs speechy's `core-v1` suite through `FileAudioIO`, the Listener and a scripted brain,
  and `score.py` scores it.
- The scores are recorded against Spark's.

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

## Checklist

- [ ] `Conversation` actor wiring AudioIO → Listener → Brain → Speaker → AudioIO
- [ ] State mapping to `Overlay.setPhase`, and captions (yours, then Sosia's) on the island
- [ ] Barge-in: listener interrupt → fade, brain interrupt, state change; the unheard words go in a note on the next frame
- [ ] Voice note on each user frame; the system prompt left unchanged
- [ ] Warm at launch (brain process, models); wake arms the mic only
- [ ] Mic permission on first wake, with a reason line
- [ ] Sleep paths: Esc-Esc, Stop, ⌃Space while awake, 30 s idle
- [ ] Progress line after 12 s of silence while working
- [ ] Brain error words (signed out, limit reached, CLI missing) spoken and shown
- [ ] `sosia-sim` harness: scenario WAV → events in speechy's format; scored by `score.py`
- [ ] Run `core-v1`, and record the scores against Spark's in this plan
- [ ] Manual check in the running app: a short chat, an interruption, Esc-Esc; times noted
- [ ] From plan 02's review: `.done(.refused)` spoken plainly; `system/api_retry` gives "slow to answer" words; the
  usage warning shown once per window, not spoken; after a killed process, the fresh one gets a
  `shouldQuery: false` summary of the conversation; consider flushing the Speaker at `content_block_start`
  (tool use) if the gap before `toolStarted` is heard
- [ ] From plan 04's review: `SpeakQueue` reports where each chunk's audio ends (a mark per chunk), so the
  barge-in note can name the words actually played; read the voice from `SosiaSettings.voice` (`VoiceChoice`)
  and `prepare()` it at launch; watch `AudioEngine.running` and say so when audio stops
- [ ] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push (no recordings, secrets or personal data staged)
