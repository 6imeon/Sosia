# Plan 46: Settings with a live preview

**Date:** 2026-12-23
**Status:** done; owner checks pending
**Based on:** `docs/design/settings.html`, idea B. From the owner: "can we improve Sosia settings design, it looks
very basic", then "do live preview, it's the best".

## Goal

Settings looks like Sosia, and shows what each choice does as it is made.

**Done means:**

- the window has two sides: a preview in the orb's colour on the left, seven tabs of settings on the right;
- the preview follows the tab, and each choice that can be shown: voice, name, replies, colour, approvals, pace,
  sleep, model, guides and permissions. Screens, answering only to the name, the transcript, Claude Code's hook and
  start at login are explained in words beside them;
- a voice can be heard before it is chosen;
- every setting the old window had is still there, saved and applied as before.

## Tabs

| Tab | Settings | Preview |
|---|---|---|
| Voice | Voice, name, answer only by name, replies, transcript | The live orb, moving with the voice as it plays |
| Look | Orb colour | A small screen with the island, the edge light and the pointer |
| Approvals | The seven kinds, and what always asks | The confirm row for the kind last touched, or the step going ahead |
| Working | Pace, screens, sleep when quiet, remember after sleep | The pointer travelling at the chosen pace |
| Claude | Connection, model, effort, fast mode, API key, Claude Code's hook | The orb joined to the model |
| Guides | App guides | The guides, as cards |
| This Mac | Permissions, shortcuts, start at login | The wake keys, and any permission that needs the owner |

## Design

| Question | Choice | Why |
|---|---|---|
| The orb | Sosia's own shader, live, with the voice's real level | The mock-up's picture is a still of it. |
| The colours | `Theme` and `OrbColour`, by day and night | One source for the look. |
| Controls | The system's own pickers, switches and fields, tinted | They work with the keyboard and VoiceOver. |
| Playing a voice | It doesn't choose it | "Hear before choosing". |
| What it says | "Hello. I'm Sosia. What shall we do first?", with the saved name | It is made on the Mac, by the voice itself. |
| Sosia hearing the sample | The listener is muted while it plays and just after | It says the name, which would wake Sosia, and asks a question, which Sosia would answer. |
| Waking, Stop, Esc in the window, closing it, changing tab | Each stops the sample | Stop is at once (SPEC §11). |
| Sosia starting to speak | Stops the sample, and none starts while it speaks | Only one voice at a time. |
| Phonon not installed | Apple's voice plays, and the preview says so | Otherwise the sample would mislead. |
| The preview's keys | A picture: no clicks, hidden from VoiceOver, whose words carry the meaning | Nothing in it can look like a real confirm. |
| The first launch | Opens on This Mac: the wake keys and Esc twice | It is what the welcome said. |
| A permission not allowed | A dot on This Mac | It is seen from any tab. |
| Reduce Motion | The pointer and waveform stand still | As the overlay does. |

No new dependency. Settings are saved in the same place, in the same form.

## Left out

| What | Why |
|---|---|
| Changing voice without a restart | Was left out here; done later, see the end. |
| Changing the shortcuts in the window | Not there before; its own piece of work. |

## Checklist

- [x] `Overlay`: the look's colours for a window, a live orb, orb stills, the small screen and the confirm row's
  picture.
- [x] `VoiceSample`: plays a voice, stops at once, says when Apple's voice stood in.
- [x] `Talk`: the listener is muted while a sample plays, whatever Mute says, and goes back after.
- [x] The model, window, tabs and previews in `Sources/SosiaApp/Settings/`.
- [x] Every setting of the old window is in the new one.
- [x] The preview's words follow the settings.
- [x] First launch, a dot for permissions, messages shown where they belong.
- [x] Day and night, all eight colours; text contrast tested.
- [x] Fits a small screen: scrolls, and never opens larger than the screen.
- [x] `--debug-settings` in debug builds, to look at a tab with throwaway settings.
- [x] Tests (the window's clicks with `SOSIA_UI_TESTS=1`, the real voices with `SOSIA_LIVE=1`); README and SPEC §10; roadmap row.

## Hand tests (at the end)

1. Open Settings and press play on each voice: the orb moves with it, and Sosia neither wakes nor answers.
2. Choose another colour: the window, the island and the menu bar orb change together.
3. Change an approval: the preview shows what Sosia will do.

## Code review — 2026-12-23, against 0a74104

### Fixes

- [x] [Correctness] Mute could be lost while the microphone switched during a sample — it is set again after each
  start.
- [x] [Correctness] A sample never ended if the speakers went away — it ends, and the listener comes back.
- [x] [Correctness] A sample while Sosia was awake could leave the conversation stuck in "hearing" — it starts
  listening afresh.
- [x] [Correctness] The orb's clock left its power observer behind — removed with the clock.
- [x] [Correctness] A window covered by others opened with no orb — it draws one frame at once.
- [x] [Spec] The list of what always asks was incomplete — one list, in `Safety`, now with restarting and logging
  out.
- [x] [Spec] Esc did not stop a sample while Sosia slept — it does, in the window.
- [x] [Spec] Two voices could speak at once — Sosia comes first.
- [x] [Spec] Apple's voice standing in was said late, and stayed said — said while it plays only.
- [x] [Spec] The Look picture and the "another app's AI" example did not match what Sosia shows — they do.
- [x] [Spec] The hint for answering only by name was lost — back. No permission dot during the welcome.
- [x] [Standards] Dimming and colours were worked out twice, `hasGuides` was unused, `hush` had a silent default,
  comments were out of date — corrected.
- [x] [Standards] A failed sample was logged without a reason — its kind and number are, never its text.
- [x] [Standards] The debug window could fall back to the real settings — it uses throwaway ones, or doesn't open.
- [x] [Tests] The test that opens a window held the main thread and failed the conversation's timing tests — it
  and the real-voice test run only when asked.

### Not fixing

- `SettingsWindow` keeps many injected closures — the older shape; its own piece of work.
- Several switches over `SettingsPlace` — the compiler catches a missing case.
- The chosen and hover background is written in two buttons — they differ in shape.
- Mute on the island can also leave "hearing" stuck — older than this plan; worth its own fix.

## After: changing voice without a restart — 2026-12-23

The owner asked for it. `SpeakQueue` held one voice from launch; now it can be given another.

- [x] The new voice loads beside the one in use, which carries on until then.
- [x] It takes over at the start of a reply, never half way through one. The last voice chosen wins.
- [x] The old voice's model leaves memory.
- [x] Tests; the words in Settings.

Hand test: with Sosia awake, choose another voice and ask something. The answer is in the new voice.

## After: asking Sosia to change its voice — 2026-12-23

The owner asked whether Sosia can be told to. It is harmless and easily undone, so it needs no Return, as with
`replies`.

- [x] A `voice` tool: "change your voice", "use the woman's voice". Only when asked; saved; not after Stop.
- [x] What Sosia says next is in the new voice, so the owner hears it at once.
- [x] It says so when Apple's voice stands in, or when replies are on screen.
- [x] An open settings window shows the change.
- [x] The prompt, the note in Settings, SPEC §10; tests.

Hand test: "change your voice", "which voices do you have?", "go back to the deep one".
