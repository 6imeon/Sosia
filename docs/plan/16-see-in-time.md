# Plan 16: see the screen in time, and play turn-based games

**Date:** 2026-12-19
**Status:** planned.
**Based on:** `docs/research/see-in-time-and-games.md`; the owner's report of 19 December 2026.

## Goal

After every key press or click, the model sees the screen **as it is after the step**, once it has settled. Never
a frame from before the step. It can send several moves in one step. Turn-based games, such as a 2048 that Claude
made, are playable.

**Done means:**

- a frame sent after a step arrived after that step, and after the screen stopped changing (or the cap);
- a step made with synthetic events (`key`, `click` at a point, `scroll`, a drag) always returns a frame;
- `key` takes a `sequence` of moves, pressed in order with a gap, ended at once by Stop or the user's input;
- the prompt tells the model how to play: look, send a batch of moves, look again; and to say plainly when a game
  needs reflexes it hasn't got;
- a 2048 page made by Claude can be played by voice ("play the game") to a score well above random, checked by
  hand.

## Left out

- **A local policy run in `JSContext`** (research §5). It is a new kind of power and needs its own safety design.
- **JavaScript through AppleScript** (research §3.3). The browser-wide risk is not worth it.
- **Pace** ("go faster"): plan 18. This plan sets the Steady values.

## Dependencies

None added.

## Steps

1. **`FrameSink`:** keep each complete frame's arrival time. `ScreenFrame.takenAt` becomes the frame's arrival
   time, not its encoding time.
2. **`ScreenCapture.settled(of:after:)`:** the settle rule.
   - Wait at least 60 ms after `after`.
   - Wait up to 250 ms for a complete frame newer than `after`. If none comes, the step changed nothing visible:
     the newest frame (or a fresh capture) is the answer.
   - Then wait until no complete frame has arrived for 150 ms, capped at 1,500 ms from `after`.
   - Return the newest frame, marked `stillChanging` if the cap was hit.
   - The pure rule (`SettleRule`) is separate from the clock and the stream, so it can be tested with fake frame
     times.
3. **Stream rate:** 15 fps while awake (`minimumFrameInterval` 1/15). The one-off capture path is unchanged.
4. **`SosiaToolHost.perform`:**
   - After a step made with synthetic events, use `settled(after: stepEnd)` in place of the fixed 150 ms sleep,
     and always attach the frame.
   - After an accessibility step, keep the thin rule, but the frame must also be newer than the step.
   - After `open`, keep 400 ms, then the same settle.
5. **`key` with `sequence`:**
   - The schema gets `sequence`: up to 20 key strings, used instead of `keys`.
   - Every key is checked by `RiskRules` as a single key would be. A sequence with any key that would ask first is
     refused as a whole, and the model sends that key on its own.
   - Keys are pressed with a 120 ms gap. The stop ticket is checked before each one, and the user's input ends the
     sequence.
   - The result says how many keys were pressed.
6. **The caption** of a frame says when it was taken relative to the step: "after the step, settled" or "after the
   step, still changing".
7. **The prompt:**
   - Games: look, then send several moves in one `key` sequence (for 2048, four to eight), look at the frame, plan
     again.
   - Turn-based games only. For games that need reflexes, say so plainly.
   - If the user wants Claude to make a game for Sosia to play, suggest a game that waits for each move.
8. **Tests:**
   - `SettleRule`: no change; one change then quiet; a steady stream of changes (cap); a change after the 250 ms
     window; frames before the step ignored.
   - `key` sequence: risk check per key, a sequence with a risky key refused, Stop between keys, the count in the
     result.
   - Event steps always carry a frame (with a fake capture).
9. **By hand:** have Claude make a 2048 page, open it in Safari, say "play the game", and watch. Note the score and
   the time per batch.

## Checklist

- [ ] `FrameSink` keeps arrival times; `ScreenFrame.takenAt` is the arrival time
- [ ] `SettleRule` (pure) with its tests: no change, change then quiet, cap, late change, older frames ignored
- [ ] `ScreenCapture.settled(of:after:)` uses the stream, falls back to a one-off capture, marks `stillChanging`
- [ ] Stream at 15 fps while awake
- [ ] Event steps: settle in place of the fixed sleep, and always a frame; accessibility steps: only newer frames
- [ ] `key` `sequence`: schema, per-key risk check, whole sequence refused if any key asks, 120 ms gap, Stop and
      takeover between keys, count in the result
- [ ] Frame caption says settled or still changing
- [ ] Prompt: playing games in batches; turn-based only; advice when asked to make a game
- [ ] Tests for all of the above pass
- [ ] By hand: a Claude-made 2048 in Safari, played by voice; score and time per batch noted here
- [ ] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [ ] Code review (`sosia-code-review`), fixes, commit, push, roadmap row
