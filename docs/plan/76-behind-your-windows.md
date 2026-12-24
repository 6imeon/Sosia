# Plan 76: work behind your windows

**Date:** 2026-12-24
**Goal:** a background task gets on in its own app while you type in yours. Nothing comes forward.
**Based on:** `docs/research/next-level.md`, idea 10. Decision 2 of 24 December: a task may act while the owner types.

## Tried first

`--debug-behind` in a signed debug copy, 24 December 2026, on macOS 26.6.2. Another app was in front all along.

| Step in an app behind | Result |
|---|---|
| Calculator: press 5, press 7 | Worked, in 10 and 2 ms |
| Calculator: a key typed | Worked, in 27 ms |
| Dictionary: a word typed | Worked, in 65 ms |
| Opening both | Neither came forward |
| TextEdit | Not tried: it was in use |

Two of Apple's own apps. Web pages and web-based apps are not tried yet.

## Design

| Decision | Choice | Why |
|---|---|---|
| Which steps | Opening a page or an app, pressing, choosing, opening a row and setting a value through accessibility, and typing one line | They go to the app itself, not to whatever is in front |
| Which don't | Clicks at a point, scrolls, drags, keys, menus and the buttons that open them, several lines, bringing a window up | They need the pointer or the front, or were not tried |
| When | The task's app isn't in front, and the step needs no question | A question would take the keyboard from under the owner's hands. It is asked in front, once they are idle, as before |
| The owner's input | Doesn't pause such a step. It stops at the next letter if they come to that app | Their own app is theirs; the task's isn't in it |
| The conductor's turn | A task waits only while one of its steps is being done. Then what the task's step acts on is read again | Its own steps come first, and may have changed things |
| Nothing changed | If the window reads the same after a press, or the field after typing, that app is worked in front from then on | Some apps take nothing while behind |
| It came forward by itself after a press | The owner's app goes back at once, and that app is worked in front from then on | Their next key must not land in it |
| Shown | No pointer and no ripple. The task's card says what it is doing | There is nothing to point at |
| Stop | Ends it at once, as ever | SPEC §11 |
| Not built | The last picture of the window on the task's card | See whether it is missed |

## Checklist

- [x] The probe
- [x] Typing to one app; the stop controller
- [x] The way behind, and the way back to the front
- [x] Tests, SPEC, README
- [x] Review, tests twice

## After the first hand test, 24 December 2026

The owner typed while a task looked something up in Chrome. It worked, but took 16 and 29 seconds to open its page.

| Cause | What changed |
|---|---|
| Opening a page or an app still waited until the owner was idle, as it brought that app forward | It opens behind, at once, on a chosen screen too |
| After a step behind, the task was given a look at the owner's front app, and a picture of the whole screen | It gets its own app's window, and no other |
| Tried again, it still took 26 seconds. A step behind also waited while Sosia was hearing or speaking, and the noise of keys counts as hearing | It waits only for a step of the conductor's to end |
| A task looked at its app before it opened a page | It opens the page first. With the real model and a made-up page: asked for after 1.7 and 2.3 seconds, from 3.7 |
| Nothing said what a step had waited for | The action log has the wait, and why a step needed the front |
| The third time, it waited 31 seconds. `open` was still on the list of tools that take the hands before anything else, and the tests began after that point | It is off the list. The tests now go through the call itself, and `--debug-behind` runs a real task's tools while a pretend owner never stops typing: Calculator opens in 1.2 s; before, never |
| The same probe: after one press, the next waited for the front. Calculator doesn't say when it changes, and that was taken for "nothing happened" | What the window shows decides. Three presses take 2.7 s |
| "… is done", and never the answer | A task's report has `tell`, the words Sosia says: the answer itself, or why it failed. An address in it still asks |
| The fourth time it worked, but Chrome came to the front and went back. It brings itself forward at every link, 17 ms after, though asked to stay behind. The front went back only once the page had settled, 541 ms later, and keys typed meanwhile went to Chrome | `FrontKeeper` watches from the start of any step to 3 s after it, whatever the app, and gives the front back at once. `scripts/measure/pushy.sh` makes an app that pushes itself forward at each link and press, and again later: it is in front for 18 to 39 ms each time |
| An app that came forward was marked as working only in front, so each later step in it waited for the owner to stop | Only a press that brings it forward marks it, as a key typed in that moment would land there at each press. Opening a page doesn't |

## Check by hand

1. Start a task in an app with buttons and fields. Type in another app the whole time. Does the task get on? Does any letter
   land in the wrong place?
2. The same in a browser and in a web-based app such as VS Code.
3. Go to the task's app while it types. Does it stop?
4. Press Esc twice while it works.

## Code review — 2026-12-24, against 5e315e6

One reviewer read this plan and plan 75.

### Fixes

- [x] Typing behind could go to another field, or to a password field, if the app moved the keyboard. It is refused
- [x] With no field to type in behind, the step now goes to the front, as before
- [x] What a step acts on was read before a wait for its turn. It is read again after it
- [x] Buttons that open a menu are worked in front: a menu takes the keyboard
- [x] Giving the front back to the owner's app could undo the owner's own switch. It is done only after a press, and only
  while the task still has its turn. (Since the fourth hand test: after an opening too, and not when the owner has just
  clicked, pressed Return or switched apps)

### Not fixing

- Nothing left over. `CLAUDE.md`'s rule about the owner's input now has this exception too, with the owner's yes
