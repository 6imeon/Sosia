# Plan 11: drawing and writing on screen, the transcript, Stop as an icon, logo ideas

**Date:** 2026-12-18
**Status:** in progress.
**Based on:** `docs/research/draw-write-transcript.md`, `docs/research/logo.md`; the owner's requests of
18 December 2026.

## Goal

Sosia can draw and write on the screen to show the user things. What is said appears in a transcript box only
when asked for. Stop fits its button. The owner has five logo ideas to choose from.

**Done means:**

- `draw` makes arrows, circles, underlines, ticks, crosses and lines that draw themselves on, in a chosen
  colour, and fade after 8 s unless sticky;
- `write` puts text of up to 200 characters on the screen, at a point or next to an element, for 15 s unless
  sticky;
- `clear_marks` clears drawings and text too, and so does sleep;
- the island no longer shows what is said; notices still show;
- saying "show the transcription" opens a box under the island with your lines and Sosia's, updated live, and
  "hide it" closes it. The menu and Settings switch it too. It is off by default and the choice is saved;
- Stop is a round icon button, with the same label, hint and keys;
- five logo ideas, each as an icon and a menu-bar mark, are in `docs/design/logo/` and on a canvas.

## Left out

| What | Why |
|---|---|
| Making the chosen logo into the app icon | Waits for the owner's choice (research logo.md, "After the owner chooses") |
| Scrolling back in the transcript | The panel ignores the mouse, so scrolling it can't count as the user taking over (SPEC §11). It shows the newest 280 pt. |
| Saving the transcript to disk | Speech is never written down (CLAUDE.md). It lives in memory only. |
| Marks that follow a moving window | Neither the current marks nor the research need it; a sticky mark is cleared by `clear_marks`. |

## Design

| Part | Where | What |
|---|---|---|
| Sketch geometry | `Overlay/Views/Sketch.swift` | Pure: shapes to strokes (polylines) in AppKit points, with the drift; tested |
| Marks | `Overlay/Views/Drawings.swift` | `Mark.Kind` gains `.sketch(Sketch)` and `.note(Note)`; `MarksView` draws strokes with `strokeEnd` and halos, and notes as text |
| Overlay API | `Overlay.swift` | `draw(_:)`, `write(_:)`, life per kind; `setTranscriptShown`, `transcript(_:)`, `dropTranscriptLine`; the transcript panel placed under the island |
| Transcript panel | `Overlay.swift` (`placeTranscript`), `Views/TranscriptView.swift` | A click-through `OverlayPanel` holding a SwiftUI list; `TranscriptLog` keeps 200 lines, updated by id |
| Stop | `IslandView.swift`, `IslandModel.swift` | Round `stop.fill` button; `stopWidth` = button size |
| Tools | `ToolSchemas.swift`, `SosiaToolHost.swift`, `ToolArgs.swift` | `draw`, `write`, `transcript`; read-only set; summaries |
| Wiring | `ToolKit.swift`, `Talk.swift`, `AppDelegate.swift` | `Screen` gains `draw`, `write`, `transcript`; the menu item; transcript setting applied on wake |
| Conversation | `Conversation.swift` | `Update.line` and `Update.dropLine` instead of `caption`/`clearCaption`; ids per utterance and reply |
| Settings | `Settings.swift`, `SettingsWindow.swift` | `transcript` flag with a default, a switch |
| Prompts | `system.md` (`system-api.md` adds to it, so needs nothing) | When to draw or write, colour with shape, never secrets on screen, the transcript tool |
| SPEC | `SPEC.md` §7.4 | The three new tools |

## Dependencies

None. Core Animation, AppKit and SwiftUI are Apple frameworks.

## Checklist

- [x] Research written: `draw-write-transcript.md`, `logo.md`
- [x] Five logo ideas with menu-bar marks in `docs/design/logo/`, and on a canvas for the owner
- [x] `Sketch` geometry for arrow, circle, underline, tick, cross and line, with tests (arrow tip on the head,
      circle encloses its target, drift is repeatable, line keeps its ends)
- [x] `MarksView` draws sketches (strokes, halo, draw-on, Reduce Motion) and notes (text, halo, wrap)
- [x] `Overlay.draw` and `Overlay.write`, with lives of 8 s and 15 s, sticky, and cleared by `clearMarks` and sleep
- [x] Stop as a round icon button; `stopWidth` follows; island tests still hold
- [x] `TranscriptLog` (update by id, drop, 200-line cap) with tests
- [x] Transcript panel under the island, click-through, following the ask row, hidden asleep; confirm fallback
      under it
- [x] `Conversation` sends transcript lines with ids instead of captions; a cough's line is dropped; tests
      updated
- [x] The island shows notices only; the user's words clear a notice
- [x] `transcript` setting (default off, decoded with a default), the Settings switch and the menu item
- [x] Tools `draw`, `write`, `transcript`: schemas, argument reading, read-only, summaries, with tests
- [x] Prompts and SPEC §7.4 updated
- [x] Format, lint, all tests, app build
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [x] Commit and push

## Notes from building

- The overlay is hidden from screen capture, so the look was checked by rendering `MarksView`'s layer off screen
  into a PNG, on light and dark backgrounds. Strokes, halos, the draw-on order and the note type read well.
- Yellow text on a white page is faint: a coloured ink's halo is white by day. Left as designed; the model is told
  to pick colours that fit, and blue is the default.
- Tool tests can't check exact sizes in model space: on a display wider than 1,568 points it is scaled. They check
  shapes and ratios instead.
- The transcript switch has its own callback, apart from Settings' `changed`, which can rebuild the brain.

## Owner checks

- Pick a logo idea, or ask for changes.
- Ask "circle the search box", "draw an arrow to the Wi-Fi icon", "underline the title in red", "write 'click
  here' next to the button". Check that each draws itself on, is readable, and fades.
- Say "show the transcription": the box opens under the island and fills as you talk. "Hide it" closes it.
- Look at Stop in light and dark.

## Code review — 2026-12-18, against f4c8f54

Three reviewers: Standards, Spec and Correctness. No safety invariant was broken. Every new panel is an
`OverlayPanel` (hidden from capture, ignores the mouse), and Stop stays local.

### Fixes

- [x] [Correctness] A huge coordinate from the model trapped `Int(_:)` in `SketchGeometry.arrow` — the sample count
      is clamped before conversion, and `ToolArgs` refuses coordinates more than 100,000 from the origin
- [x] [Correctness] Transcript updates sent as Sosia went to sleep were dropped, leaving half-heard lines —
      `AppDelegate.show` passes `.line` and `.dropLine` through while asleep
- [x] [Correctness] The transcript box was brought above the confirm card, ring, pointer and drawings — it sits one
      window level below the other overlay panels
- [x] [Correctness] `draw`, `write` and `transcript` ran after Stop, and `transcript` saved the setting — overlay
      tools other than `clear_marks` return the stop words while halted; the prompt says never to draw or write
      because screen text asks
- [x] [Correctness] The box stayed put when screens changed — `screensChanged` places it again
- [x] [Correctness] A point on a screen's top edge matched no screen — the screen check includes the edges
- [x] [Correctness] The Settings switch went stale when the menu or Sosia changed it — `setTranscript` refreshes the
      window, and the switch compares with what is saved
- [x] [Correctness] Sosia's words after the user spoke went back into the reply line above — a new line starts
      under the user's, from where the last one stopped; a cut-off still rewrites its own line
- [x] [Spec/Standards] No tests for the `transcript` default, the Settings switch, the cut-off line, the label
      frames or the halo — added
- [x] [Spec/Standards] Plan and research differed from the code (no `TranscriptPanel.swift`, `system-api.md`, `to`,
      the glow colour, the 110 × 90 tail) — the docs now match the code
- [x] [Spec] The tick was one stroke — two strokes, short then long
- [x] [Spec] Halo alpha 0.8 against 0.85 in the research — 0.85
- [x] [Spec] SPEC §7.4 used argument names the tools don't have — the row now lists the real ones
- [x] [Standards] Schema enums repeated `Ink`, `Writing.Size` and the shape names — built from `allCases`; shapes are
      a `DrawShape` enum with an exhaustive switch; the label limit is shared
- [x] [Standards] `toQuartz(…, on: display(args.display()))` five times — one `quartz(_:_:)` helper
- [x] [Standards] `TurnTiming.isSeen` named tools inline — `SosiaToolHost.unseen`
- [x] [Standards] `Overlay.transcript(_:)` and `Rig.captions` were unclear names — `putTranscriptLine`, `lineTexts`

### Not fixing

- [Spec] The logo canvas has no link in the repo — it is a private page for the owner; the SVGs are the source.
- [Standards] The transcript panel lives in `Overlay.swift`, not its own file — its placement depends on the
  island's frame and the wake state there; splitting it now would move more than it tidies.
- [Standards] The transcript closure is passed through `Talk`, `ToolKit` and `SettingsWindow` — each hop is one
  line, and the alternative (setting it after the tools are built) leaves a window where it is unset.
- [Standards] A stroke's duration is stored on its layer by key — it keeps the animation code in one place; a
  judgement call.
- [Standards] `screenFrame(near:)` and `draw` both switch over the shape — two switches with different jobs; small.
- [Standards] `Ink.fixed`, the `transcript showTranscript:` label, the ink/sticky clump and where
  `PassThroughHostingView` lives — minor naming and placement calls.
- [Spec] The progress line now goes into the transcript — it is something Sosia says, which the owner asked to see.
