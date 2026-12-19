# Plan 18: "go faster": three paces

**Date:** 2026-12-19
**Status:** planned.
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

## Checklist

- [ ] `Pace` values, `up`, `down`, `note`, with tests
- [ ] `SteerWords.pace` phrases and look-alikes, with tests
- [ ] Pointer travel, key gap and settle cap follow the pace; tests
- [ ] Conversation: pace phrase changes pace at once and steers the note; idle pace change knocks; reset on sleep
- [ ] `pace` tool
- [ ] Settings: Pace choice, saved, default Steady
- [ ] Island pace tag
- [ ] Prompt: batching at higher pace, never skip the look before something new
- [ ] Confirm gate, input priority and Stop unchanged at Fastest (test)
- [ ] By hand: 2048 moves per minute at each pace, noted here
- [ ] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [ ] Code review (`sosia-code-review`), fixes, commit, push, roadmap row
