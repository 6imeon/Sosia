# Plan 69: quiet ways in

**Date:** 2026-12-24
**Goal:** Sosia can be used in an office, on a train or at night: type to it, or hold a key and speak softly.
**Based on:** `docs/research/next-level.md` §5.5.

## Design

| Decision | Choice | Why |
|---|---|---|
| Typing | ⌃⌥W, or "Type to Sosia…" in the menu, opens a field under the island. Return sends, ⇧Return starts a line, Esc closes and keeps the words | One key in, one key out |
| The keyboard | The field takes it without making Sosia the active app | The app in front keeps its focus and its selection |
| Sosia's own keys | Never land in the field | A step typing in the app behind must not write in it or send it |
| The answer | A typed turn is answered on screen. Speaking brings back the owner's own choice, and nothing is saved | Whoever types doesn't want it read aloud |
| Whose words | Typed words count as the owner's. Pasted ones count as text from the screen | A pasted address or amount must still ask (SPEC §11) |
| A question while typing | It comes up below the field, without the keyboard. Return or Esc closes the field, and then the question takes the keys, its wait begun again. If the owner clicks elsewhere, that is a no, as it is without the field. A click on the question while typing answers it and closes the field, its words kept. A message sent meanwhile is taken after the answer | The Return that sends a message, or one meant for another app, must never approve a step |
| While the field is open | No step goes, of the turn's or a background task's, however long it takes, and Sosia doesn't go to sleep | Nothing may land under the owner's fingers |
| Keys typed to Sosia | Not a takeover between steps, and not the step a guided lesson waits for. A step that is acting still stops at any key | They are for Sosia, not the app |
| Typing at a paused task | Starts a new turn, which lifts the pause | Steering would leave it paused |
| Hold to talk | ⌃⌥H. While it is down everything heard is one turn: no loudness gate, no end-of-turn guess, any pauses. Letting go ends it, 0.25 s later | Whispering doesn't pass the gate, and a hand is surer than a guess |
| Muted | Holding the key hears, whatever Mute says; letting go mutes again | The key is the owner's own "now" |
| Asleep | Both wake Sosia with the microphone muted | Nothing else in the room is heard until the owner says so |
| Shortcuts taken by another app | Settings → This Mac says so, as it does for Mute | |

## Checklist

- [x] The field: sends, closes, keeps its draft, grows downwards, notes what was pasted
- [x] A typed turn: shown, its own words only, steers, starts afresh when paused, can't answer a question
- [x] The listener's hold, and the microphone while muted and just woken
- [x] The two shortcuts, the menu item, Settings
- [x] Tests, SPEC, README
- [x] Review, tests twice

## Check by hand

1. Asleep, press ⌃⌥W and type "What's the time in Tokyo?" The answer must come on screen, without a voice, and the microphone must stay muted.
2. While Sosia types in an app, press ⌃⌥W. Its steps must wait, and none of its letters may land in the field.
3. Start typing, and let a question come up ("Send…"). Return must send your words, not answer it.
4. Paste an address and say "write to them". It must ask.
5. Hold ⌃⌥H, whisper a question, and let go. Then again in a noisy room.
6. Mute, hold ⌃⌥H and speak. It must hear, and be muted again after.
7. Press both keys in the apps you use most, in case one of them has the same shortcut.

## Code review — 2026-12-24, against b3201b8

### Fixes

- [x] [Correctness] Clicking away from the field gave the keyboard to a waiting question, so a Return meant for another app could approve it
- [x] [Correctness] After hold-to-talk mid-task, the next words in the room counted as the owner's
- [x] [Correctness] Steps were held for 8 s only, a cough let them go, and background tasks weren't held at all
- [x] [Correctness] Sleeping with the field open left Sosia thinking it was still open
- [x] [Correctness] A message sent while a question waited was lost, and the question could cover the field
- [x] [Correctness] Keys typed to Sosia counted as a takeover, and as the step a lesson was waiting for
- [x] [Correctness] On a first wake, a typed message waited for the microphone's permission
- [x] [Spec] Speaking in the middle of a typed task didn't bring the voice back
- [x] [Correctness] A long message didn't make the field grow (found by its test)

### Not fixing

- A key repeat after the modifiers are let go first can still count as a key for the app. It pauses Sosia, which is the safe way round.
