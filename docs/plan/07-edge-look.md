# Plan 07: the Edge look

**Date:** 2026-12-17
**Status:** planned.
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

## Checklist

- [ ] `Tokens.swift` with every value from research §1.1 (day and night)
- [ ] `OverlayShaders.swift` (source string), `OverlayRenderer` (device, queue, two pipelines), and a `ShaderCompileTests` check of the uniform layouts (112 and 96 bytes)
- [ ] `FrameClock` display link: runs only while awake, with the frame-rate ranges above
- [ ] `OrbAnimator` (per-state targets, smoothing) and `OrbLayerView` in the island; offscreen render test (not blank, symmetric)
- [ ] `EdgeAnimator` and the four strips; levels from `VoiceLevels`; state-dependent level source
- [ ] `IslandView` in full: orb, state and timer, caption with provisional tail, Mute, Stop, ask row; widths and curves; night mode
- [ ] `GhostPointer` (720 ms arc, 140 ms press, 520 ms ripple; returns at 80 % of the move) with `ScreenSpace` conversions and tests
- [ ] `Drawings`: highlight boxes, point markers, the target ring, and the confirm tag beside the target
- [ ] Hands and Safety call the new API (pointer before each action, confirm beside the target)
- [ ] Reduce Motion, Increase Contrast, Reduce Transparency, VoiceOver labels
- [ ] `StoryPlayer` and `--debug-story [--at ms] [--pause] [--dark]`
- [ ] Visual check: native screenshots at 600, 2100, 6100, 13500, 15000/15500 and 17600 ms, day and night, beside headless-Chrome shots of the mockup; any differences noted in this plan
- [ ] Energy check with `powermetrics`: idle 60 s shows no Sosia GPU work; awake 60 s figures recorded
- [ ] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push (no screenshots of personal content staged)
