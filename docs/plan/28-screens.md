# Plan 28: Screens

**Date:** 2026-12-20
**Status:** done; owner check by hand to come.
**Based on:** `docs/research/long-tasks.md` (Screens), from the owner: "it should be able to tell how many screens
are connected so if a user asks it use this screen only it does that".

## Goal

Sosia knows which screens are connected, which is the main one and which one the owner is on. When the owner says
"use this screen only", Sosia keeps to that screen. The limit is held in Sosia's code, not left to the model.

**Done means:**

- with more than one screen, each turn names them: number, name, size, main, and "you're here";
- a `screens` tool sets or lifts a fence to one screen; only the owner's words can set or lift it;
- while fenced, screenshots and snapshots cover only that screen, and clicks, drags, scrolls, typing targets and
  marks outside it are refused with the reason;
- `open` takes a `display`, and a window Sosia opens moves onto it, or onto the fenced screen;
- the island shows "Screen 2 only" while fenced;
- Settings can make one screen the default fence;
- if the fenced screen is unplugged, Sosia stops acting and says so.

## Left out

| What | Why |
|---|---|
| Research on the other screen | It needs background tasks (plan 30) and the research session (plan 32). This plan gives them the screen line and the window move to build on. |
| Moving windows the owner opened | Only windows Sosia opens move. The owner's own layout stays as it is. |
| Spaces | The fence is a screen. Spaces on that screen behave as now. |
| A key-window "you're here" | The pointer's screen is enough to start. The key window can be added if the owner finds it wrong. |

## Steps

1. **Names.** `ScreenDetails` maps each `CGDirectDisplayID` to `NSScreen.localizedName` and its visible frame,
   matched through `deviceDescription["NSScreenNumber"]`. It is read on the main actor when the screens change,
   and kept for the tool host to read.
2. **The turn line.** `ScreenLine.text(displays:names:here:fence:)` gives
   `Displays: 1 Built-in Retina Display 1512×982 (main, you're here) · 2 LG UltraFine 2560×1440`. It is added
   by `newTurn()` only when there is more than one screen, or a fence. With a fence it ends
   `Use display 2 only: the user asked; …`. "You're here" is the screen that holds the pointer.
3. **The fence.** `ScreenFence` is a small value: the fenced display's ID and name. It answers:
   - `resolve(number:in:)`: with a fence, 0 means the fenced display and any other number is refused;
   - `allows(point:)` and `allows(rect:)`: a rect is allowed when its centre is on the fenced display.
   It lives in the tool host's state and is pure, so it is tested without screens.
4. **The tool.** `screens` with `only` (a display number) or `all: true`, and `because`. Only `because: user`
   may set, move or lift the fence: the screen can't fence or unfence Sosia. Moving it to another screen also
   needs the owner's recent words to speak of screens, and lifting it needs a word about screens and a widening
   word ("both", "all", "lift"…). With neither argument it returns the screen line.
5. **Checks.** Every place that picks a display goes through `display(_:)`, which applies the fence. `pointer()`
   refuses a target off the fence, and `perform()` refuses any step whose aim is off the fence, so a target that
   moved in between is still caught. Notes, highlights, writing and drawings placed off the fence are refused.
   A snapshot of a window that sits off the fence is refused, with "Mail's window is on display 1, and the user
   asked Sosia to use display 2 only; ask them to move it there, or to lift the limit". Refusals start with
   `fenced:`.
6. **Opening.** `open` gains `display`. After an app opens or a link opens in it, its front window moves onto
   that display, or onto the fenced one, through accessibility position and size. It keeps its size when it
   fits the screen's visible frame, and shrinks to fit when it doesn't. A move that fails is reported, not
   thrown.
7. **Island.** The island gets a fence tag, drawn like the pace tag: "Screen 2 only".
8. **Settings.** "Screens Sosia may use": All screens, or one screen by name. It is stored by display ID with the
   name kept for when that screen is away. A wake starts with the default fence; the owner's words change it
   until Sosia sleeps.
9. **Screen changes.** The app watches `NSApplication.didChangeScreenParametersNotification`. If the fenced
   screen goes away, Sosia stops (locally, as Esc twice does) and says "The screen LG UltraFine was
   disconnected, so I've stopped." The fence stays, keyed by ID, so it applies again if the screen comes back.
10. **Prompt.** `system.md`: the display line; "use this screen only" or "only use the left screen" means
    `screens` with the number from the line; a `fenced:` refusal means asking the owner, not working round it.

## Checklist

- [x] `ScreenDetails` maps display IDs to their names
- [x] `ScreenLine` builds the turn line, with tests for one screen, two screens, "you're here" and a fence
- [x] `newTurn()` adds the line when there are two or more screens, or a fence
- [x] `ScreenFence` resolves numbers and allows points and rects, with tests
- [x] `screens` tool: schema, `only`, `all`, `because: user` only, the line on its own
- [x] `display(_:)` applies the fence everywhere a display is picked
- [x] `pointer()` and `perform()` refuse targets and aims off the fence
- [x] Marks placed off the fence are refused
- [x] Snapshots of windows off the fence are refused with the reason
- [x] `open` takes `display`, and the opened window moves onto it or the fenced screen
- [x] The island shows the fence tag
- [x] Settings: default fence by display ID, with the name kept
- [x] An unplugged fenced screen stops Sosia locally and says why
- [x] `system.md` explains the display line, the `screens` tool and `fenced:` refusals
- [x] Tests for the tool's argument rules and the refusals
- [x] Format, lint, test twice, build the app
- [ ] Owner check by hand: two screens named, "use this screen only" holds, unplugging stops

## What changed from the plan, and why

| Change | Why |
|---|---|
| An unplugged fenced screen halts acting but doesn't put Sosia to sleep | Esc twice puts Sosia to sleep, and asleep it couldn't say why it stopped. Halting stops every step at once, locally, and the notice says what happened. |
| Moving the limit needs the owner to have said "screen", "display" or "monitor" in this turn or the last; lifting it also needs a widening word such as "both", "all" or "lift" | `because: user` is the model's word. The check in code means text on the screen can't talk Sosia out of the limit. "Use this screen only" names a screen but doesn't widen, so it can't lift. Setting a first limit needs no such check: it only narrows what Sosia does. |
| Menu-bar snapshots pass the fence | The menu bar belongs to the app, not a place on a screen. Menu steps are still checked against the app's window. |
| Typing, keys and menu steps are checked against the app's focused window | They have no point to check, but they act in a window, and that window may be off the fenced screen. |
| Opening a link moves the window of the app that shows it | That may be a browser window the owner already had open. With a limit on, keeping it on the owner's chosen screen is what they asked for. |
| Switching to an app that is already open moves its window only when a display is named | The owner's own layout stays as it is unless they asked. If that window is off the limited screen, its steps are refused and Sosia asks. |
| `media` steps skip the screen check | They work through the app's own commands and show nothing on a screen. |
| Capture starts on the limited screen, and moves when the limit moves | Steps there wait for that screen to settle (plan 16). |
| `screens` changes nothing after Stop | Stop halts every step; a limit set or lifted after it would be a step the owner didn't see. |
| `ui_snapshot` with `scope: app` is refused while limited | It reads every window of the app, on every screen. A look at the window is still allowed. |
| The unplug halt happens once, when the limited screen goes from plugged in to gone; a sleeping monitor doesn't count | Every later screen change would otherwise halt again, and a monitor that sleeps is still there. |
| A saved screen whose ID changed is found again by its name, when exactly one screen has that name | Display IDs can change after a restart or a replug. |
| The overlay refuses a `change_marks` move or resize that would leave a mark off the limited screen | A mark placed on the screen could otherwise be moved off it. |

## Code review — 20 December 2026, against 3699ff1

### Fixes

- [x] [Correctness] Moving the limit to another screen skipped the words check (`screens` `only`) — moving needs the owner's words to name a screen
- [x] [Correctness] The lifting check passed on "use this screen only" itself — lifting needs a screen word and one of all, both, every, other, lift, remove
- [x] [Correctness] `ui_snapshot scope=app` read every window, whatever the screen — refused while limited, with advice to look at the window
- [x] [Correctness] A thin menu-bar look could attach a screenshot of another screen — no frame of a screen outside the limit
- [x] [Correctness] Placing the window after `open` ignored Stop and the owner's input — it runs under Hands' stop check
- [x] [Correctness] Marks placed by coordinates could land on the other screen — checked, including `change_marks` moves and resizes
- [x] [Correctness] Capture stayed on the old screen after the limit changed — it moves to the limited screen
- [x] [Correctness] A refused look still used up a remembered snapshot — the window is checked before the snapshot is taken
- [x] [Correctness] The halt fired on every screen change while the limited screen was missing, and a sleeping monitor counted as unplugged — halt only when the screen goes from online to gone
- [x] [Correctness] A saved display ID can change after a reboot — fall back to the one screen with the same name
- [x] [Correctness] The limit was checked only before the confirm wait — checked again after it
- [x] [Spec] SPEC.md didn't mention `screens`, `open`'s `display` or the limit — tool table and §11 updated
- [x] [Spec] A refusal didn't say where the window is — it names the display it is on
- [x] [Spec] Missing tests — words checks, placement words, coordinate marks, moving the limit, the unplug notice
- [x] [Spec] Plan text out of date (`ScreenNames`, wording) and unrecorded behaviour (`media`, capture on the limited screen, `screens` after Stop) — plan and table updated
- [x] [Spec] Switching to an app already open moved the owner's window — an already-open window moves only when the owner named a display
- [x] [Spec] `placed` counted a window that only touched the display — its middle must be on it
- [x] [Standards] One helper for "focused window, else main window"; drop the unused `wait`
- [x] [Standards] Split `ScreenFence.swift`; fix the pointer helper's comment
- [x] [Standards] Clearer names: `checkFence` for the throwing checks; `placeOpened`, `openerID` in `open`
- [x] [Standards] `wake()` reads displays through `parts.displays()`
- [x] [Standards] Settings reads the screens once per refresh, not on every look
- [x] [Standards] Merge the island label's two doc comments

### Not fixing

- Tests for clicks, typing and keys off the limit — the test rig has no Hands, so those steps fail before the fence; the owner's check by hand covers them.
- Keys or typing into an app with no window aren't checked — there is no window to check, and nothing on a screen to protect.
- `ScreenFence` throwing the host's `Failure` — every tool error already uses it, and the words go straight to the model.
- Fence and displays travelling together — two values; a type for them adds more than it saves.
- The screen-number lookup repeated in Overlay — Overlay can't import SosiaApp.
- Steps checked by tool name — the host's existing pattern; a change belongs in its own plan.
- Small repeats in `open` and the two polling loops — they differ once the stop check is in.
