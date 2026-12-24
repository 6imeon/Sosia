# Plan 79: permissions in one go

**Date:** 2026-12-24
**Goal:** One button gives Sosia everything it needs, with one restart at the end instead of one after each.
**Based on:** the owner's words: "at the moment you need to apply one permission, quit the app, apply the next, quit
the app".

## What was wrong

macOS makes an app quit after Screen Recording and after Input Monitoring. Sosia asked for each only when it first
needed it, so they came one at a time.

## Design

| Decision | Choice | Why |
|---|---|---|
| Input Monitoring | No longer asked for, unless macOS still keeps the keys from Sosia | Accessibility already gives it. An Apple engineer says so: <https://developer.apple.com/forums/thread/828052> |
| Being sure of that | After the input watch starts, Sosia reads back whether macOS lets it hear keys. If not, it doesn't act, and Input Monitoring joins the list | `CGEvent.h`: without permission, macOS may start the watch but leave the keys out. Pausing when the owner types must not fail unseen (SPEC §11) |
| Order | Microphone, Accessibility, Screen Recording | Only the last needs a restart |
| Moving on | Sosia looks twice a second, and goes to the next as soon as one is given | Nobody has to come back and press anything |
| Looking twice | A moment after any change in the Accessibility list, Sosia has macOS tell apps to look again | Seen in the first real test: macOS told Sosia to look 2 ms before it saved the change, and Sosia kept the old "no" |
| The restart | macOS offers "Quit & Reopen"; the card has "Restart Sosia" too, for whoever pressed Later | |
| After it | Sosia carries on where it was, for ten minutes after it quit | Later than that, a start at login must not open System Settings |
| Showing where you are | A small card beside System Settings: three lines, ticks, and what to do now | System Settings covers Sosia's own window |
| Saying no | "Don't Allow" for the microphone is an answer: it goes on to the next. "Later" on the card ends it | |
| Asked in the middle of a job | The card, once per launch, for all that is missing. Nothing opens until Start is pressed | The owner may be typing in another app (plan 76) |

macOS doesn't let an app turn these on for itself, so the switches stay the owner's to press.

## Checklist

- [x] The input watch runs on Accessibility, and checks that it hears keys
- [x] `PermissionWalk` and its tests
- [x] The card, and "Allow everything" in Settings → This Mac
- [x] Carries on after the restart
- [x] Input Monitoring gone from what Sosia says, README and SPEC
- [x] Review, tests twice

## Check by hand

1. System Settings → Privacy & Security → Input Monitoring: turn Sosia off, and restart it. Ask it to type something long,
   and press a key while it does. Does it still pause?
2. In a new user account, or after taking Sosia out of the three lists: Settings → This Mac → Allow everything. Is there only one restart, and does it
   come back finished?

## Code review — 2026-12-24, against c5f9063

### Fixes

- [x] A refused microphone was asked for again after the restart. The refusal is kept until the walk is over
- [x] With Accessibility on and the keys still withheld, Sosia couldn't act and nobody was told why. Input Monitoring is
  then asked for
- [x] The input watch said it was running after macOS had ended it. It asks macOS each time, and starts afresh
- [x] A background task lacking a permission would have put System Settings in front of the owner. It shows the card
- [x] Taking over Esc again in the middle of a wake could have lost "Esc twice". It stays as it was until the next wake
- [x] A watch that didn't start at once after the grant wasn't tried again
- [x] Somebody slow with the switches came back to nothing after the restart. The ten minutes count from the quit
- [x] A wake during the walk asked again
- [x] The check that the watch hears keys could have looked at an old one
- [x] Found by the owner's test: Accessibility was on, but the card kept waiting for it. Sosia now looks twice

### Not fixing

- The card can be seen in the owner's own screen recordings. Sosia's own pictures leave out all its windows
- `--debug-permissions` wasn't in the plan. Debug builds only; it shows the card without asking macOS for anything
