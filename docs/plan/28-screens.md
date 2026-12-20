# Plan 28: Screens

**Date:** 2026-12-20
**Status:** planned.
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

1. **Names.** `ScreenNames.current()` maps each `CGDirectDisplayID` to `NSScreen.localizedName`, matched through
   `deviceDescription["NSScreenNumber"]`. It is read on the main actor and kept with the displays the turn uses.
2. **The turn line.** `ScreenLine.text(displays:names:here:fence:)` gives
   `Displays: 1 Built-in Retina Display 1512×982 (main, you're here) · 2 LG UltraFine 2560×1440`. It is added
   by `newTurn()` only when there is more than one screen, or a fence. With a fence it ends
   `Use display 2 only: the user asked.` "You're here" is the screen that holds the pointer.
3. **The fence.** `ScreenFence` is a small value: the fenced display ID, or none. It answers:
   - `resolve(number:in:)`: with a fence, 0 means the fenced display and any other number is refused;
   - `allows(point:)` and `allows(rect:)`: a rect is allowed when its centre is on the fenced display.
   It lives in the tool host's state and is pure, so it is tested without screens.
4. **The tool.** `screens` with `only` (a display number) or `all: true`, and `because`. Only `because: user`
   may set or lift the fence: the screen can't fence or unfence Sosia. With neither argument it returns the
   screen line.
5. **Checks.** Every place that picks a display goes through `display(_:)`, which applies the fence. `pointer()`
   refuses a target off the fence, and `perform()` refuses any step whose aim is off the fence, so a target that
   moved in between is still caught. Notes, highlights, writing and drawings placed off the fence are refused.
   A snapshot of a window that sits off the fence is refused, with "its window is on display 1; ask the user
   to move it, or lift the limit". Refusals start with `fenced:`.
6. **Opening.** `open` gains `display`. After an app opens or a link opens in it, its front window moves onto
   that display, or onto the fenced one, through accessibility position and size. It keeps its size when it
   fits the screen's visible frame, and shrinks to fit when it doesn't. A move that fails is reported, not
   thrown.
7. **Island.** The island gets a fence tag, drawn like the pace tag: "Screen 2 only".
8. **Settings.** "Screens Sosia may use": All screens, or one screen by name. It is stored by display ID with the
   name kept for when that screen is away. A wake starts with the default fence; the owner's words change it
   until Sosia sleeps.
9. **Screen changes.** The app watches `NSApplication.didChangeScreenParametersNotification`. If the fenced
   screen goes away, Sosia stops (locally, as Esc twice does) and says "Display 2 was disconnected, so I've
   stopped." The fence stays, keyed by ID, so it applies again if the screen comes back.
10. **Prompt.** `system.md`: the display line; "use this screen only" or "only use the left screen" means
    `screens` with the number from the line; a `fenced:` refusal means asking the owner, not working round it.

## Checklist

- [ ] `ScreenNames` maps display IDs to their names
- [ ] `ScreenLine` builds the turn line, with tests for one screen, two screens, "you're here" and a fence
- [ ] `newTurn()` adds the line when there are two or more screens, or a fence
- [ ] `ScreenFence` resolves numbers and allows points and rects, with tests
- [ ] `screens` tool: schema, `only`, `all`, `because: user` only, the line on its own
- [ ] `display(_:)` applies the fence everywhere a display is picked
- [ ] `pointer()` and `perform()` refuse targets and aims off the fence
- [ ] Marks placed off the fence are refused
- [ ] Snapshots of windows off the fence are refused with the reason
- [ ] `open` takes `display`, and the opened window moves onto it or the fenced screen
- [ ] The island shows the fence tag
- [ ] Settings: default fence by display ID, with the name kept
- [ ] An unplugged fenced screen stops Sosia locally and says why
- [ ] `system.md` explains the display line, the `screens` tool and `fenced:` refusals
- [ ] Tests for the tool's argument rules and the refusals
- [ ] Format, lint, test twice, build the app
- [ ] Owner check by hand: two screens named, "use this screen only" holds, unplugging stops

## What changed from the plan, and why

| Change | Why |
|---|---|
