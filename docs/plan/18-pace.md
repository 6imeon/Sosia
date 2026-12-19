# Plan 18: "go faster": three paces

**Date:** 2026-12-19
**Status:** done: reviewed and committed; the by-hand check waits for the owner.
**Based on:** `docs/research/steering-checklist-pace.md` §3.3–§3.4.

## Goal

While Sosia draws, plays or fills a form, the user can say "go faster" or "slow down", and it changes speed **at
once, without stopping**. Three paces, like Skydive's action speed: Steady, Quick, Fastest.

**Done means:**

- a `Pace` with the values in the research table: pointer travel, gap between keys, settle cap;
- spoken pace phrases are recognised by Sosia, change the pace at once, and are steered to the model as a short
  note; nothing is cut;
- a `pace` tool lets the model set it when the user asks in other words;
- the pace returns to the setting on sleep; Settings has a Pace choice;
- the island shows "Quick" or "Fastest" when not Steady;
- pace never changes the confirm gate, input priority, Stop, the risk rules or the settle minimum.

## Left out

- **Model speed.** That is the existing model, effort and fast-mode settings.

## Dependencies

Plan 16 (settle values, key sequences) and plan 17 (steering, `SteerWords`).

## Steps

1. **`Pace`** (pure):
   - cases `steady`, `quick`, `fastest`;
   - `pointerScale` (1, 0.5, 0 for a jump), `keyGap` (120, 60, 30 ms) and `settleCap` (1,500, 1,000, 700 ms);
   - `note` for the model;
   - `up` and `down`.
2. **`SteerWords.pace`:**
   - "faster", "go faster", "speed up", "quicker", "hurry up" → up;
   - "fastest", "full speed", "as fast as you can" → fastest;
   - "slow down", "slower" → down;
   - "normal speed" → steady;
   - exact match on the whole utterance after normalising.
3. **Where pace applies:**
   - `Tokens.Pointer.duration` × scale; at 0, the pointer jumps and shows the ripple;
   - the `key` sequence gap;
   - `SettleRule` cap;
   - the 400 ms after `open` stays.
4. **`Conversation`:**
   - a pace phrase mid-task changes the pace and steers the note;
   - when idle, it only changes the pace, then knocks;
   - the timing line notes the pace.
5. **The `pace` tool:** set steady, quick or fastest. Only when the user asks.
6. **Settings:** "Pace" with Steady, Quick, Fastest. Default Steady.
7. **Overlay:** a small pace tag on the island.
8. **The prompt:** when the pace is Quick or Fastest, send longer batches and look less, but never skip a look
   before acting on something new.
9. **Tests:**
   - `Pace` values, up and down at the ends;
   - pace phrases and look-alikes that are not pace phrases;
   - the pointer duration at each pace;
   - the key gap and settle cap follow the pace;
   - a pace phrase mid-task doesn't cut the brain;
   - pace resets on sleep;
   - the confirm gate still asks at Fastest.
10. **By hand:** 2048 at Steady, then "go faster", then "fastest". Compare moves per minute.

## What changed from the plan, and why

| Plan | Built | Why |
|---|---|---|
| A pace phrase mid-task steers the note to the model | The note rides on the next acting step's result (`PaceSetting` owes it once) | A steer would make the model read and answer a message; the note reaches it at the same tool boundary with no turn of its own, and also when no turn was running (research §3.4). If the model only looks or ends the turn, it hears at the next acting step; the pace itself changes at once |
| A small pace tag on the island | The state line reads "Quick · Typing", or "Quick · Listening" | The line's width is already measured from its text, so the tag can't overflow the island |
| Steady has no note | Steady has one: "Back to the normal pace" | Stepping down to Steady must tell the model to look as usual again |
| The `pace` tool | It runs before the turn is confirmed, like `plan` | It changes nothing in any app, so it needs no confirmation; a superseded turn can leave its pace behind until sleep |
| At Fastest the pointer jumps and shows the ripple | The ripple shows only for a step that presses | The ripple means a press; a jump for typing or scrolling shows the pointer at its new place |
| Pace returns to the setting on sleep | On sleep and on wake | A setting changed while asleep takes effect at the next wake |
| Phrases as listed | Also "go quicker", "hurry", "go as fast as you can", "go slower", "normal pace" | Common ways of saying the same; still whole-utterance matches |

## Checklist

- [x] `Pace` values, `faster`, `slower`, `note`, with tests
- [x] `SteerWords.pace` phrases and look-alikes, with tests
- [x] Pointer travel follows the pace (test); the key gap and settle cap are read from the pace at each step (the
      values are tested; the wiring needs real events, so it is checked by hand)
- [x] Conversation: pace phrase changes pace at once and the model hears of it at its next step; idle pace change
      knocks; reset on sleep
- [x] `pace` tool
- [x] Settings: Pace choice, saved, default Steady
- [x] Island pace tag
- [x] Prompt: batching at higher pace, never skip the look before something new
- [x] Confirm gate unchanged at Fastest (test); input priority and Stop never read the pace (checked by reading)
- [ ] By hand: 2048 moves per minute at each pace, noted here
- [x] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit, push, roadmap row

## Code review — 19 December 2026, against 477e2f7

### Fixes

- [x] [Correctness] A pace chosen in Settings was never told to the model (`PaceSetting.reset`). The model's heard
      pace now starts from Steady, so a chosen Quick or Fastest is owed from the first step. Test.
- [x] [Correctness] An owed note could be used up by a result the model never read, when the turn was cut.
      `PaceSetting` remembers what the model had heard before the turn's note; `turnCut()` owes it again. Test.
- [x] [Correctness] The idle knock could play after Stop or sleep. `changePace` checks `awake` and that no turn
      started after `beginReply`.
- [x] [Correctness] Overlay updates could land out of order. The `shown` callback is handed the setting and reads
      the pace on the main actor.
- [x] [Correctness] A jump didn't end a travel animation still drawn (`GhostPointer.move`). It removes it.
- [x] [Correctness, Spec] The timing line noted the pace only for turns the brain finished. It is set in
      `finishTiming`, for every turn.
- [x] [Spec] The `pace` tool didn't settle a spoken note still owed, so the note came twice. `change(tell: false)`
      marks the pace as heard. Test.
- [x] [Spec] The island showed the pace only while working. It shows it in every phase but idle. Test.
- [x] [Spec] Two checklist lines promised more than the tests cover. Reworded to what is tested and what is
      checked by reading or by hand.
- [x] [Spec] The Steady note, the tool before confirmation, the ripple only on a press, and the note waiting
      for the next acting step are recorded in "What changed".
- [x] [Standards] `withPlanLine` renamed `withNotes`: it carries the pace note too.
- [x] [Standards] The "no tag at Steady" rule moved onto `Pace.tag`.
- [x] [Standards] A comment says why the pace setting decodes with `try?`.
- [x] [Standards] The key gap's reason and research reference carried over to `Pace.keyGap`.
- [x] [Standards] Steady's settle cap is `SettleRule().cap`, not a copy of it.
- [x] [Standards] `Pace.up` and `Pace.down` renamed `faster` and `slower`, apart from `Change.up` and `.down`.
- [x] [Standards] `changePace` is awaited and then returned from, not returned as a value.

### Not fixing

- [Correctness] One-word phrases ("faster") said over Sosia's voice are ignored, and two-word ones said before the
  first step cut the turn. Both come from the ported barge-in rule (two words to interrupt, SPEC §6), which this
  plan doesn't change. Sosia now says little while it acts, and plan 19's speech-off mode removes the case. Said
  while Sosia is quiet, every phrase works.
- [Correctness] A pace phrase while a confirm waits is dropped with the usual "Press Return" line. Everything said
  then is dropped by design; the pace can be changed once the confirm is answered.
- [Correctness] "no faster" is read as "faster", because "no" is a filler. Rare, and the result is harmless.
- [Spec] The reset on wake and sleep in `Talk` has no test: `Talk` needs the real audio and screen. `PaceSetting.reset`
  is tested.
- [Standards] The batching guidance is in the prompt, the tool description and the notes. Each reaches the model at
  a different moment (every turn, when choosing the tool, when the pace changes), so each keeps a short form.
- [Standards] Adding a tool touches its name in several places. That is how every tool is added; not this plan's to
  change.
- [Standards] `changePace` and `steer` share their closing lines. Two copies, short; a helper waits for a third.
