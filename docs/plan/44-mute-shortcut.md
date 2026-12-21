# Plan 44: A shortcut for mute

**Date:** 2026-12-21
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/app-shell.md` §4.4. From the owner: "I think we need a hotkey for mute and unmute."

## Goal

The owner mutes and unmutes Sosia's microphone from the keyboard, over any app, as the island's Mute button does.

**Done means:**

- while Sosia is awake, ⌃⌥M mutes, and pressed again unmutes; the island's button shows the same state;
- asleep or dozing, ⌃⌥M goes to the front app;
- Settings lists Sosia's shortcuts, and says when ⌃⌥M is taken by another app;
- Sosia pressing ⌃⌥M in an app doesn't mute itself (plan 41).

## Left out

| What | Why |
|---|---|
| A key recorder in Settings | The wake shortcut has none either. Both are saved settings, so one can come later for both. |
| Mute while asleep | The microphone is already off. |
| Letting ⌃⌥M through the input watch | Any key of the owner's pauses a step (SPEC §11). |

## Design

| Question | Choice | Why |
|---|---|---|
| Keys | ⌃⌥M, saved as `muteShortcut` | Free on this Mac; not a terminal or call-app key (research §4.4). |
| Registered | On wake, and taken off on sleep or doze | The front app keeps ⌃⌥M the rest of the time. |
| Action | `Talk.toggleMute`, the island button's own | One mute, one state. |
| Taken | Logged; after a wake that failed to register it, Settings says "⌃⌥M didn't work; another app may use it" | Known only once registering has been tried; another app is the likely cause, not the only one. |
| Guided steps | Sosia's own shortcuts don't count as the owner doing a step shown to them (plan 26) | Mute is the first shortcut that leaves Sosia awake, so its key press would otherwise end the wait as typing. It still pauses a step that is acting (SPEC §11). |

## Checklist

- [x] `KeyCombo.controlOptionM`, and letter names in `keyName`.
- [x] `SosiaSettings.muteShortcut`, read with a default when missing.
- [x] `AppDelegate`: register the mute shortcut on wake, take it off on sleep and doze; it toggles mute only while
  awake.
- [x] Settings: a Shortcuts section with wake, mute and stop; the mute row says when it is taken.
- [x] Tests: the key's name, the setting's default and decoding, the Settings rows.
- [x] README: the shortcut.

## Hand tests (at the end)

1. Wake Sosia and press ⌃⌥M: the island's microphone shows muted, and speech isn't heard. Press it again: it
   listens again.
2. Asleep, ⌃⌥M reaches the front app: in an app with a ⌃⌥M shortcut of its own, that shortcut works.
3. Settings → Shortcuts lists ⌃Space, ⌃⌥M and Esc twice.

## Code review — 2026-12-21, against c6531e0

### Fixes

- [x] [Correctness] ⌃⌥M during a guided step (plan 26) counted as the owner typing, and ended the wait as if the
  step were done, OwnerTurn.swift — the input watch now marks Sosia's own shortcuts, and the wait ignores them.
  They still pause an acting step (SPEC §11).
- [x] [Correctness] Any failure to register showed as "taken by another app" — the row now says another app may
  use it, and the flag is `muteShortcutFailed`.
- [x] [Correctness] Settings refreshed on every wake — only when the failure changes.
- [x] [Spec] SPEC §10 had no Mute shortcut — added.
- [x] [Spec] README's module table named only the wake shortcut — now both.
- [x] [Standards] The plan's "taken" wording differed from the code — the plan follows the code.
- [x] [Standards] Hot key ids were spread across files — `HotKeyCenter.ID` holds all three.
- [x] [Standards] `SettingsWindow.init`'s unused default for the new closure — removed.

### Not fixing

- A ⌃⌥M press Sosia set aside, cleared by a sleep and re-registered by a wake within milliseconds — sleep halts
  Hands first, so it can't happen in practice.
- The wake and mute closures could be one "shortcut status" value — two closures are still clear; worth doing if
  a key recorder comes.
- `registerMuteShortcut` repeats `registerWakeShortcut`'s shape — two copies, each with its own extra step.
- `shortcutRows` is a tuple keyed by its text — three fixed rows.
