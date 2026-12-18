# Plan 15: do it quietly, and find what spoils the music

**Date:** 2026-12-18
**Status:** done. The music is left as it is for now (research §3.5).
**Based on:** `docs/research/quiet-replies.md`; the owner's report of 18 December 2026.

## Goal

"Open Notes", "pause the music" or "draw a clock" are done with no words, and a soft, low knock says they are
done. Questions are still answered, and problems still said. Find why Spotify sounds worse while Sosia is awake.

**Done means:**

- a turn that finished, whose last step was done, and in which the model said nothing ends with the knock;
- a declined, blocked or halted step is not a step done: no knock;
- a spoken answer gets no knock on top;
- the knock plays in order on the reply's queue and is cut by Stop, by the user's voice and by a new turn;
- the prompt tells the model to write nothing when a command is done;
- the cause of the poorer music is found, with evidence, and the options are put to the owner.

## Left out

- **The music fix itself.** It trades hearing the user well against music quality (research §3.4). The owner
  chose to leave it for now and look again later; the notes for that are in research §3.5.
- **Other sounds** (a sound for "listening", a sound for "failed"). Not asked for.

## Dependencies

None added. The knock is made in code.

## Steps

1. `Speaker.Cue`: the knock, made once at `Playback`'s rate (research §2).
2. `SpeakQueue.cue(_:reply:)`: a chunk that carries samples instead of text. It flushes the half sentence before
   it, plays in order, is not the reply's first audio, and stops with the reply.
3. `BrainEvent.toolFinished(ok:)` means "the step was done": false for errors and for declined, blocked or
   halted steps (`ToolResult.endsBatch`), in both brains.
4. `Conversation` notes whether the last step was done and whether the brain itself said a word (Sosia's
   progress lines don't count). At the end of a completed turn, `knocks` decides; the knock goes before the end
   of the reply. (Changed in review: it first counted any step done, so a look before a declined Send knocked.)
5. The prompt: write nothing when done; after a mark, write nothing.
6. SPEC §10: the Done rule.
7. Diagnose the music: what voice processing does to other audio; check the microphone with Sosia awake and
   asleep; write up the options.

## Checklist

- [x] `Cue.done`: 180 ms, 150→75 Hz glide with its octave, 4 ms rise, 45 ms decay, 10 ms tail, peak 0.25
- [x] `SpeakQueue.cue`: in order, not announced as first audio, no voice call, cut like speech
- [x] `toolFinished(ok:)` is false for declined, blocked and halted steps (API brain and MCP server)
- [x] `Conversation`: `lastStepDone`, `brainSpoke`, `knocks(_:brainSpoke:lastStepDone:)`, the knock before end of
      reply
- [x] Prompt: write nothing when done; nothing after a mark
- [x] SPEC §10 Done rule
- [x] Tests: the knock's shape; the queue plays it without the voice and cuts it like speech; a look then a step
      done knocks, a look then a declined step does not; a spoken answer gets no knock; the rule itself; a
      declined step reports not ok from the API brain and the MCP server
- [x] Music diagnosis written up with evidence and options A, B and C (research §3)
- [x] The owner decided: leave the music for now; later steps noted in research §3.5
- [x] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [x] Code review and fixes (below)
- [x] Commit and push

## Code review — 2026-12-18, against db51a5c

### Fixes

- [x] [Correctness] A look before a declined or halted step counted as a step done, so a cancelled Send knocked
      (`Conversation.swift`, `toolFinished`) — knock only when the turn's last step was done (`lastStepDone`);
      tested with a look then a declined step
- [x] [Correctness] Cutting in while the knock played told the model it was cut off before its reply was heard
      (`cutReply`) — when only the knock is left to play, the reply counts as heard
- [x] [Correctness] No reply check after awaiting the knock (`.done` branch) — guard `reply == self.reply,
      replyActive` after it
- [x] [Spec] Peak said 0.32 but the knock peaked at about 0.245 — scaled to exactly `Cue.peak`, now 0.25; the test
      checks it
- [x] [Spec] Option A was described as "one setting", but `idleAfter` also runs from waking — research §3.4 and
      §3.5 now say it needs its own "after a reply" time
- [x] [Spec] No test that a cue is cut like speech — `aCueIsCutLikeSpeech`
- [x] [Spec] No test of the MCP server's `ok` for a declined step — `aDeclinedStepIsAnsweredButNotOk`
- [x] [Spec] The knock makes a quick one-word follow-up face the interrupt rule — written into research §1.3
- [x] [Standards] `Chunk` encoded words, sound and end with two optionals and a stale comment — `Chunk.Part` enum
- [x] [Standards] The ported `SpeakQueue` header didn't say the cue is Sosia's own — noted in the header
- [x] [Standards] `Cue.length` as a `Duration` needed a hand-made seconds conversion — a plain seconds value; the
      test reads it instead of repeating 180 ms
- [x] [Standards] The test repeated `ToneVoice`'s sample formula — `ToneVoice.samples(for:)`
- [x] [Standards] `knocks(said:)` against `brainSpoke` — one name, `brainSpoke:`
- [x] [Standards] Unused `CaseIterable` on `Cue` — removed

### Not fixing

- [Spec] A turn that only looks and stays silent still knocks — the model answers a look-only question in words,
  so this needs a silent look-only turn; rare, and the knock then still means "finished".
- [Correctness] A turn cut during the knock is logged as wasted in the timing file — log only; the turn's work was
  done, and the window is 180 ms.
- [Correctness] A one-word follow-up started during the knock can be held to the interrupt rule — the same as
  speaking over Sosia's voice; noted in research §1.3.
- [Standards] `Conversation.Voiced` mirrors `SpeakQueue` one case per method (Shotgun Surgery) — older than this
  plan; not worth reshaping for one case.
