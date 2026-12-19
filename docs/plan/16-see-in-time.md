# Plan 16: see the screen in time, and play turn-based games

**Date:** 2026-12-19
**Status:** built; the by-hand game check waits for the owner.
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
2. **`ScreenCapture.settle(after:)` and `frame(of:newerThan:)`:** the settle rule. (Changed while building: one
   call waits for the screen to settle before the snapshot is read, so the snapshot is fresh too; a second call
   gets a frame from after the step.)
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
   - Event steps always carry a frame. (Changed while building: the host's real capture can't be faked without
     Screen Recording, so the rule that decides, `wantsFrame`, is tested on its own.)
9. **By hand:** have Claude make a 2048 page, open it in Safari, say "play the game", and watch. Note the score and
   the time per batch.

## Checklist

- [x] `FrameSink` keeps arrival times; `ScreenFrame.takenAt` is the arrival time
- [x] `SettleRule` (pure) with its tests: no change, change then quiet, cap, late change, older frames ignored
- [x] `ScreenCapture.settle(after:)` uses the stream (waits a fixed 250 ms without one); `frame(of:newerThan:)`
      falls back to a one-off capture; the outcome goes in the caption
- [x] Stream at 15 fps while awake (SPEC §8.1 updated)
- [x] Event steps: settle in place of the fixed sleep, and always a frame; accessibility steps: only newer frames
- [x] `key` `sequence`: schema, per-key risk check (`ActionKind.keys`), whole sequence refused if any key asks,
      120 ms gap, Stop and takeover checked before each key, count in the result
- [x] Frame caption says settled or still changing
- [x] Prompt: playing games in batches; turn-based only; advice when asked to make a game
- [x] Tests: `SettleRuleTests`, the strictest-key rule, the `key` schema and chords, when a look carries a
      frame. Pressing keys with Stop between them needs real events, so it is checked by hand, not in a test
- [ ] By hand (owner): a Claude-made 2048 in Safari, played by voice; score and time per batch noted here. Also
      check in Console (subsystem `app.sosia`, category `tools`, "settled …") that steps settle well under the
      1.5 s cap while Sosia's own overlay is animating (review: Correctness 4)
- [x] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit, push, roadmap row

## Code review — 19 December 2026, against 97cf686

Three reviewers: Standards, Spec and Correctness. Standards found no breach of a documented rule. Spec and
Correctness both found the same safety hole.

### Fixes

- [x] [Correctness 1, Spec d1] A sequence was judged once, against the field in focus before it. So
      `tab` then letters could type into a password field. `cmd+tab` could switch to an excluded app. `return`
      after `tab` was judged against the wrong field. Fix: `RiskRules.notAMove`. A sequence holds only moves:
      arrows, page keys, and single characters or space (shift at most) outside a text field. Anything else is
      refused and goes on its own, where each key is judged where it lands. Tests:
      `aSequenceHoldsOnlyMovesSoFocusCantMoveUnderIt`.
- [x] [Correctness 2, Spec d2] Settling ignored the display. A step on a second display was captioned
      "didn't change" after 250 ms. Fix: `settle(after:on:)` takes the step's display (the pointer's aim, else the
      display last looked at). It says `unwatched` when the stream isn't watching that display.
- [x] [Correctness 3] A frame just after the step, such as a caret blink, could start the quiet on its own, so a
      slow app's real change was missed. Fix: quiet counts from the later of the last frame and the 60 ms minimum.
      Test: `anEarlyFrameDoesntSettleItOnItsOwn`.
- [x] [Correctness 5] A stream restarted during a wait read as "unchanged". Fix: the sink counts resets, and a
      reset during the wait gives `unwatched`. A cancelled wait ends at once.
- [x] [Spec a1] When the snapshot failed, a step made of events returned no frame. Fix: `withFrameOnly` attaches
      the frame without a snapshot.
- [x] [Spec a3] SPEC §8.1.3 now says a frame follows key, click-at-a-point, scroll and drag steps.
- [x] [Spec c1] `type` steps had started to carry a frame each. Fix: they still settle, but the frame follows the
      thin rule as before; the tree shows what was typed.
- [x] [Spec d3] A sequence refused because its reason came from the screen was told "a key in it asks". Fix: the
      refusal names both reasons.
- [x] [Standards 1] `Hands.key` with `times` copied `keys`. It is now a sequence of the same key, 30 ms apart.
      `EventSynth.key` is gone.
- [x] [Standards 2] `now` held the time since the step. Renamed `sinceStep`.
- [x] [Standards 6] The status label tested `sequence` differently from the tool. Now both treat `null` as
      absent.
- [x] Added a debug log line for each settle (outcome and milliseconds only), for the by-hand check.

### Not fixing

- [Spec a2] On a halt, the result doesn't count the keys already pressed. After Stop or the user's input the model
  must stop anyway, and it looks again before going on.
- [Spec b1] There is no test for the `one_at_a_time` refusal in the host or the count in its result. They need
  Hands, which needs real events. The refusal rule itself is tested in `RiskRules`.
- [Spec b2] "FrameSink keeps arrival times" was already true. What changed is that the frame carries that time.
  The item stands.
- [Spec b3] Accessibility steps don't settle, so a thin snapshot's frame may come before the app draws. They
  were not settled before either. Settling every accessibility step would add about 200 ms to each. Left for
  pace (plan 18) to revisit.
- [Spec c2] Two outcomes more than the plan named (`unchanged`, `unwatched`). They tell the model the truth.
- [Spec c3] `.keys` cases in the confirm row's words can't be reached. The switches must be exhaustive.
- [Standards 3] `SettleRule`'s settings are never changed yet. Plan 18 changes the cap with the pace.
- [Standards 4] The sequence's verdict is worked out in the host as well as at the gate. The host must refuse
  rather than ask, because the confirm row could name only one key. The comment says so.
- [Standards 5] The early `.keys` branch in `RiskRules.evaluate` is a second way of handling one case. It is the
  simplest way to judge key by key.
- [Correctness 4] Whether Sosia's own overlay animating stops the screen from settling. It is excluded from
  capture, but ScreenCaptureKit may still send frames. Checked by hand (checklist).
