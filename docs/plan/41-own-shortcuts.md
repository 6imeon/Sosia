# Plan 41: Sosia's own shortcuts don't stop Sosia

**Date:** 2026-12-21
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/app-shell.md` §4.3. From the owner: Blender's shortcut ⌃Space is Sosia's too, so
Sosia pressed it and stopped itself. "Can we make sure this doesn't happen in future in any app?"

## Goal

A key Sosia presses goes to the front app, even when it is one of Sosia's own shortcuts, and never fires Sosia.

**Done means:**

- Sosia pressing ⌃Space (or whatever the wake shortcut is) in any app sends it to that app, and Sosia stays awake;
- the shortcut works again for the owner straight after;
- the same for any shortcut Sosia registers (the Esc fallback too);
- keys that aren't Sosia's shortcuts go as before, with no wait.

## Left out

| What | Why |
|---|---|
| macOS's own shortcuts (⌃Space can switch input source) | Not Sosia's; Settings already warns when the wake shortcut clashes with one. |
| Telling the model about the clash | Not needed: the key now simply works. |

## Design

| Part | Where | What it does |
|---|---|---|
| `OwnShortcuts` | Hands | `setAside(chord)` returns a token; `restore(token, pressed)`. `.none` for tests. |
| `EventSynth.press` | Hands | Every key, from `keys` and typed Return and Tab: set aside a matching shortcut, check Stop and the owner's input again, press, restore. |
| `ShortcutWatch` | SosiaApp | Sosia's shortcuts behind a lock, so other keys don't wait; the key codes of Sosia's own presses seen reaching an app; the wait for one, up to 1 s, that a cancelled turn doesn't cut short. |
| `Hands(shortcuts:)` | Hands | Passes them to the synth. The conductor's and every task's hands get the live ones. |
| `HotKeyCenter.setAside`, `restore`, `isRegistered` | SosiaApp | Unregisters the shortcuts on that combination, counting presses, and keeps their actions; registers them again when the last press is done. A global key monitor runs only while one is aside. Changing or removing one while aside wins; setting the same one again waits for the press. |
| `KeyCombo(chord)`, `KeyCombo.ownShortcuts` | SosiaApp | A key Sosia presses as Carbon's key code and modifiers; the live hooks, on the main actor. |

## Checklist

- [x] `OwnShortcuts` and the hook in `EventSynth.keys`
- [x] `HotKeyCenter` sets aside and restores, and `unregister` drops one set aside
- [x] Live hooks passed to the conductor's and tasks' hands
- [x] Tests: `KeyComboTests` (a pressed key matches), `OwnShortcutTests` (set aside and back, two presses,
  removed or changed while aside, the wait)
- [x] Research written
- [x] Review, fixes, full checks, commit and push

## Hand tests (at the end)

- [ ] In Blender, ask Sosia to press ⌃Space over the 3D view. The view fills the window; Sosia stays awake.
- [ ] Straight after, press ⌃Space yourself: Sosia sleeps or wakes as usual.

## Review — 21 December 2026, against 601c7b7

### Fixes

- [x] [Correctness] A key could go after Stop or the owner's input: the hop to set the shortcut aside sat between
  the check and the press, for every key. Stop and input are checked again after it, and keys that aren't
  Sosia's shortcuts are told apart by a list behind a lock, with no hop.
- [x] [Correctness] A cancelled turn cut the wait short, so the shortcut could catch Sosia's own press and wake
  it after Stop. The wait runs detached and isn't cancelled.
- [x] [Correctness] 150 ms was a guess. Sosia waits until a global key monitor sees its own marked press reach an
  app, up to 1 s.
- [x] [Correctness] Return and Tab in typed text skipped the hook. They go through it.
- [x] [Correctness] Two presses close together could restore each other's shortcut, and setting the same
  shortcut again (the stop keys re-arming) put it back mid-press. Presses are counted per shortcut, and setting
  the same one again waits.
- [x] [Spec] "Keys that aren't Sosia's shortcuts go as before, with no wait" wasn't met. It is now (first fix).
- [x] [Spec] Changing a shortcut while aside wasn't tested. It is, with the same and with another combination.
- [x] [Spec] The research said every key went through `EventSynth.keys`. It names typed Return and Tab too.

### Not fixing

- No test drives `EventSynth.press` itself: it posts real key events to the system. The watch, the counting and
  the match are tested on their own.
- If a shortcut won't register again, the menu still shows it. It is logged; it would need another app to take
  the same combination in the moment it was aside.
- The owner's own Esc presses during a press under the Esc fallback go to the app. The fallback is only used
  without Accessibility, and Sosia can't press keys without it.
- `isRegistered(id:)` is used only by tests: it is small and reads clearly.
