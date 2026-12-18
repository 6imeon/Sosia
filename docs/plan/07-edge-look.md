# Plan 07: the Edge look

**Date:** 2026-12-17
**Status:** built and reviewed. Owner checks listed under "Owner checks".
**Based on:** `docs/research/edge-look.md` (all: the visual spec in §1, rendering in §2, the orb in §3, the
edge light in §4, the island in §5, the pointer and confirm in §6, accessibility in §7, and the plan
recommendations in §8). SPEC §10. The mockup is `docs/skydive-style-assistant-spec/mockups/1-edge.html`.

## Goal

The plain overlay from plans 01 and 06 becomes Look 1, Edge:
- an edge light that moves with both voices;
- the island under the notch, with Spark's orb, the words, Mute and Stop;
- the ghost pointer with its arc and ripple;
- highlight boxes and point markers;
- the confirm row beside the target as well as in the island.

**Done means:**

- `Sosia --debug-story` plays the mockup's 22.5 s story natively.
- Screenshots at the six chapters, in day and night, match the mockup by eye.
- Idle shows no GPU or display-link activity.

## Design (summary — details in the research)

- **Runtime-compiled Metal:** the shader source is a string, built with `MTLDevice.makeLibrary(source:)`. This
  Mac has no Metal Toolchain, and this route needs none. A test compiles it.
- **Two `CAMetalLayer` pipelines:** the orb (in the island) and the edge light (four 20 pt strips round the
  active screen). One display link runs only while awake: 60 fps, or 30 fps while waiting or in Low Power Mode.
- **SwiftUI for the island's text and buttons.** Core Animation for the pointer, ripple and drawings.
- **Levels:** AudioIO writes the mic and playback levels into `VoiceLevels` (two atomics). Which one moves the
  light depends on the state.
- **Tokens:** all colours, curves and sizes from research §1.1, day and night, in `Style/Tokens.swift`.
- **The `Overlay` API grows to the full §8.3 shape:** captions, pointer, click, highlight, mark,
  confirm-beside-target and Mute. It keeps no business logic.
- **Decisions for the open questions in the research** (reversible):
  - the confirm appears both in the island and beside the target;
  - the step label gets a wider island and truncates by words;
  - no separate "Thinking" state for now (working covers it);
  - frosted `NSVisualEffectView`, not Liquid Glass;
  - an action starts when the pointer is about 80 % of the way there.
- **Accessibility:** Reduce Motion (cross-fades instead of motion), Increase Contrast, Reduce Transparency, and
  VoiceOver labels on Stop and Mute.

## As built

Where the build differs from the design above, and why.

| Area | As built |
|---|---|
| Island width | 268 pt clips "Listening" plus the timer, so the narrow island grows to fit its label (about 292 pt for "Listening 0:01"). `IslandMetrics.width(label:wide:)` |
| States | Hearing is labelled "Listening", as in the mockup. No Thinking state (working covers it) |
| Captions | One `Caption` type (`.you` or `.sosia`, text, provisional words). "You" is at 62 % opacity, the provisional tail at 50 % |
| Levels | `Overlay.levelSource` is a closure that returns the mic and playback levels. The app passes `Talk.levels`, which reads the microphone's `Level` and the playback's `Level` |
| Mute | The island's Mute calls `Overlay.onMuteToggle`, which the app routes to `Talk.toggleMute()`. Muted, the mic level is 0, so the light doesn't follow the mic. Mute resets when Sosia sleeps |
| Pointer and actions | The pointer moves before the confirm, then the action runs. Click and `ui_act` also play the press and ripple. Each move takes 240–720 ms |
| Ring | As the mockup: from 1 to 3 pt outside the target, 14 pt round its outer edge, with the target's own glow (34 pt blur) outside it |
| Confirm tag | 12 pt right of the target's ring (15 pt from the target), centred on it; else left; else under (else above); always 8 pt inside the visible frame. Its width is tested against SwiftUI's own layout |
| Edge corners | 10 pt radius on built-in displays (the rounded screen corners); square on external ones |
| Drawing | One command buffer per frame for the orb and the four strips. Three drawables per layer (the system default), so asking for one doesn't block the main thread |
| Story | `--dark` and `--light` set the app's appearance, so the island's glass follows too. Its hooks into the overlay are debug-only |
| Captions | They clear 800 ms after the user's turn starts (or their speech comes to nothing) and 1.1 s after Sosia's words stop (before a tool, and at the reply's end); the island narrows. New words cancel a pending clear |
| Waiting | The state line says "Waiting for you"; the question is in the ask row and the tag |
| Pointer steps | The pointer travels for click, `ui_act`, `type` into a field and scroll; it presses (with the ripple) only for click and the `ui_act` verbs that press |
| Level mapping | `Level` keeps the raw RMS; the overlay maps it to 0…1 (`levelFromRMS`), not AudioIO as research §4.4 put it. AudioIO stays free of overlay rules |
| Confirm keys | As in plan 06, the tag becomes key without activating Sosia, rather than the input tap swallowing Return and Esc (research §6.5) |

## Visual check — 2026-12-18

Native shots from `Sosia --debug-story --at <ms> --pause [--dark | --light]` on this Mac (2294 × 1432 pt, one screen,
no notch), beside headless-Chrome shots of the mockup. The shots stay in the session's scratch folder; none are
committed.

| Moment | Native | Matches the mockup? |
|---|---|---|
| 600 ms (idle) | Nothing shown | Yes |
| 2100 ms (hearing) | "Listening 0:01", "You Find" with the tail faded | Yes, but the island is wider (see "Island width") |
| 6100 ms (acting) | "Opening the invoice 0:05", wide island, the pointer on the search field | Yes |
| 13500 ms (speaking) | "Speaking 0:12", the caption half-revealed | Yes |
| 15500 ms (waiting) | Ask row "Send this reply to Dana?" with ↩ Send and esc Cancel; the ring round the reply; the tag beside it; the edge dimmed | Yes. The tag beside the target is ours (the mockup has it in the island only) |
| 17600 ms (done) | "Speaking 0:16", "Sent." | Night yes. The day shot couldn't be taken: the screen locked |

15000 ms wasn't shot separately: 15500 ms is the same chapter (waiting) half a second on. The review then moved
the ring 2 pt in and changed the waiting label and caption timing; those were checked by tests and a full run of
the story, not by new shots (the screen was locked).

Differences found and fixed:

- **The confirm tag truncated its question.** Its width formula left out one 8 pt gap. Fixed, with a test that
  compares it with SwiftUI's own layout.

Differences kept:

- **The edge light's gaps.** The conic has dark sections (as the mockup's has), so a still frame can show one side
  unlit. Where it is lit, the profile matches: about 3 px of line and 3 px of glow, brightness 120–170 of 255 at
  night.
- **The first look at the edge light seemed blank.** That was a cropping mistake in the check, not the overlay.

## Energy — 2026-12-18

`ps -o %cpu` every 2 s over 10 s, on the M3 Pro, one screen at 60 Hz. The story's own 60 Hz timer adds about 2 %.

| State | Debug build | Optimised build |
|---|---|---|
| Speaking (60 fps) | 17 % (25 % before batching the draws) | 15 % |
| Waiting (30 fps) | 11 % | 10 % |
| Asleep | 0.4 % | 0.3 % |

Asleep is fine: the display link stops and nothing draws. Awake is above the research's "a few per cent". On
the main thread a frame costs about 3 % of a core; most of the rest is kernel and driver time for the five
drawables a frame (each `nextDrawable` sets up an IOSurface event). Options, for the owner to choose:

- the edge light at 30 fps while the orb stays at 60 (halves the drawables; the light moves slowly);
- one drawable for the top and bottom strips and one for the sides;
- accept it while awake (Sosia is awake only during a turn).

`powermetrics` (GPU power, idle and awake for 60 s) needs `sudo`, so it is an owner check.

## Owner checks

- [ ] Look at the story by eye, day and night (`SOSIA_CONFIG=debug scripts/build-app.sh`, then
      `build/Sosia.app/Contents/MacOS/Sosia --debug-story` with `--dark` or `--light`).
- [ ] `sudo powermetrics --samplers gpu_power,cpu_power -i 1000` for 60 s idle and 60 s awake.
- [ ] Choose an energy option above, or accept the figures.
- [ ] On a Mac with a notch: the island sits under it.
- [ ] Clicks pass through the island's transparent margins.
- [ ] The edge light's corner radius on the built-in display.
- [ ] The pointer adds up to about 0.6 s before each action. Too slow?
- [ ] Mute: does the behaviour feel right?
- [ ] The island grows to about 292 pt for "Listening". Fine, or shorten the label?
- [ ] The reversible defaults: no Thinking state, glow softness, glass style, confirm placement, pointer pace.
- [ ] Hearing says "Listening" (the mockup) where SPEC §10 says "hearing you". Which?
- [ ] Highlights last 8 s; research §6.3 says 1.5 s after the action. Which?
- [ ] After the review: the ring's new place, "Waiting for you", and captions clearing, by eye.

## Checklist

- [x] `Tokens.swift` with every value from research §1.1 (day and night)
- [x] `OverlayShaders.swift` (source string), `OverlayRenderer` (device, queue, two pipelines), and a `ShaderCompileTests` check of the uniform layouts (112 and 96 bytes)
- [x] `FrameClock` display link: runs only while awake, with the frame-rate ranges above
- [x] `OrbAnimator` (per-state targets, smoothing) and the orb's layer in the island (`OrbSurface`); offscreen render test (round, lit from the top left, clear corners — the light is off-centre, so not symmetric)
- [x] `EdgeAnimator` and the four strips; levels from `VoiceLevels`; state-dependent level source
- [x] `IslandView` in full: orb, state and timer, caption with provisional tail, Mute, Stop, ask row; widths and curves; night mode
- [x] `GhostPointer` (720 ms arc, 140 ms press, 520 ms ripple; returns at 80 % of the move) with `ScreenSpace` conversions and tests
- [x] `Drawings`: highlight boxes, point markers, the target ring, and the confirm tag beside the target
- [x] Hands and Safety call the new API (pointer before each action, confirm beside the target)
- [x] Reduce Motion, Increase Contrast, Reduce Transparency, VoiceOver labels
- [x] `StoryPlayer` and `--debug-story [--at ms] [--pause] [--dark | --light]`
- [x] Visual check (day 17600 ms and the post-review look are owner checks): native screenshots at 600, 2100, 6100, 13500, 15000/15500 and 17600 ms, day and night, beside headless-Chrome shots of the mockup; any differences noted in this plan
- [ ] Energy check with `powermetrics`: idle 60 s shows no Sosia GPU work; awake 60 s figures recorded (needs `sudo`: owner check; CPU figures from `ps` are below)
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push (no screenshots of personal content staged)

## Code review — 2026-12-18, against d6e59d3

Three reviewers: Standards, Spec, Correctness. All the plan's work was uncommitted, so the diff was the working
tree against d6e59d3.

### Fixes

- [x] [Correctness] A Stop while the pointer moved could be lifted by a quick re-wake or a new turn, and the old
      step then ran (`SosiaToolHost.perform`). `StopController.mark()` takes a ticket before the move; `perform`
      checks it after the move and after the confirm. `resume()` now also counts, so a ticket from before it
      fails. Tested in `GateOrderTests`.
- [x] [Correctness] `nextDrawable` could block the main thread for up to a second, holding up Stop. At most two
      drawables per layer are now in flight; otherwise the layer skips the frame.
- [x] [Correctness] The pointer's first move of a turn could start from a stale presentation position. It now
      starts where `place` put it.
- [x] [Correctness] The ripple played for `ui_act` verbs that don't press (focus, set_value, raise) and before
      the halt check. It now plays only for pressing steps (`Step.presses`), after the re-check.
- [x] [Correctness] Waking during the sleep fade could leave the frame clock on a released view. `wake` now
      stops the clock before starting it.
- [x] [Correctness] Mute pressed while the microphone started left a gap of tens of milliseconds. The microphone
      now sends the mute state before the engine starts.
- [x] [Correctness] A click answer was judged by `NSApp.currentEvent`, which could be an old event. It must now
      be a left-mouse press or release, under 0.5 s old, in the tag or the island. Tested.
- [x] [Spec] Captions never cleared. `Overlay.clearCaption(after:)`, driven by the conversation (800 ms, 1.1 s).
- [x] [Spec] The waiting state line showed the question (twice with the ask row, and VoiceOver said it twice).
      It now says "Waiting for you"; the confirm's announcement carries the question.
- [x] [Spec] Island curves: opacity eases out over 300 ms, the caption fades in over 260 ms, scaling is from the
      centre, and with Reduce Motion the island fades rather than popping.
- [x] [Spec] The ring was 2 pt too far out, with its glow from the ring. Now as the mockup (see As built).
- [x] [Spec, Standards] The story's hooks (`levelOverride`, `elapsedOverride`, `storyPointer`, the non-key
      confirm) are debug-only.
- [x] [Standards] Tests: the gate's order, the ripple rule, the stop-during-move case, the frame-rate ranges,
      the click freshness rule.
- [x] [Standards] Source notes at the top of `UnitBezier.swift`, `Tokens.swift` and `GhostPointer.swift`.
- [x] [Standards] Smaller smells: `OverlayRenderer.Item` for the layer-and-shader pairs; `KeyCap.Key` instead of
      comparing glyph strings; the press scale from `Tokens`; one `middle(of:)` for aim points; the doubled
      `.block` case gone; `FrameClock.isRunning` and `GhostPointer.show`'s unused parameter removed.

### Not fixing

- [Standards] No test for `Talk.toggleMute`: `Talk` builds the real microphone and brain. The logic is three
  lines; Mute is an owner check.
- [Standards] `Overlay.swift` changes for many reasons, `IslandView.swift` holds several small views, and
  `without` lives in `GhostPointer.swift`. Judgement calls; splitting them now would churn the files just
  reviewed. Worth doing when the overlay next grows.
- [Standards] Sizes repeated between `ConfirmPanel.size(for:)` and `ConfirmTag`, and between `IslandMetrics`
  and `IslandView`. Panels need their size before SwiftUI lays them out; the width test guards the tag.
- [Standards] Other judgement calls (repeated opacity animations, `OverlayPhase` switches, `MarkGeometry.cocoa`
  forwarding, the story's tuple tables and names, `Screen` closures defaulting to no-ops, `ScreenSpace.ax` used
  only in tests, `renderOffscreen` in the production type, unused default parameters). Small, and each reads
  clearly where it is.
- [Spec] The energy figures are above "a few per cent" awake. Measured, explained and left to the owner (see
  Energy).
- [Spec] Not every size is a token (the 40 pt column, key caps, the tag's radius), and the glass is
  `NSVisualEffectView`'s `.popover` material rather than CSS's blur 26 and saturate 1.7. The colours, curves and
  timings are tokens; the rest are layout values used once.
- [Spec] Hearing is labelled "Listening", as the mockup has it, while SPEC §10 says "hearing you". Kept as the
  mockup; raised with the owner.
- [Spec] Highlights last 8 s (plan 06), not 1.5 s after the action (research §6.3). The model's highlights answer
  "where is…", and 1.5 s is too short to find them. Raised with the owner.
- [Spec] Weights 650 and 550 are drawn as semibold and medium (SwiftUI has no in-between weights), and Mute uses
  the SF Symbol microphone rather than the mockup's SVG.
- [Correctness] The Mute fix leaves a window of microseconds (a press between reading `muted` and the
  microphone's first yield). Closing it needs shared state between two actors for no visible gain.

