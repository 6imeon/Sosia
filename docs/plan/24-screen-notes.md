# Plan 24: screen notes and the status pill

**Date:** 2026-12-19
**Changed by plan 63:** notes now take clicks whoever is talking, and are shut only during Sosia's own pointer steps. Where
this plan says "only while Sosia listens or rests", that is how it began.
**Status:** done.
**Based on:** `docs/research/screen-notes.md` (§1–9). The owner chose mockup D (an × on each note, and Sosia
clears notes itself) and F2 (a small pill under the orb).

## Goal

Sosia can put a note on the screen beside the thing it is about, or in empty space, light or dark to suit what is
behind it. The owner closes a note with its ×; Sosia removes notes itself when they stop being useful. With
replies on screen, the island is the orb alone with a small pill under it that names what Sosia is doing.

**Done means:**

- the model has a `note` tool: up to 600 characters, an optional anchor (element id or rect), a name, sticky by
  default; it returns the note's mark id;
- the note never covers its anchor, the island, the transcript box, the confirm row or another note, and avoids
  text and pictures on the screen when the screen can be seen;
- a note over a bright area is dark, and over a dark area light;
- each note has a 22 pt × at its top-right corner, which shows while the pointer is over the note; a click closes
  the note, and the model hears about it on the next turn;
- `change_marks` and `clear_marks` work on notes; each new turn lists the notes on screen so the model can remove
  stale ones; at most four notes show, and a fifth replaces the oldest;
- only a note and its × take clicks; everywhere else, clicks pass through;
- every tool takes an optional `doing` (2–4 words) that the island shows while that tool runs;
- the quiet island (replies on screen) is the orb alone, with a pill under it: the status, Mute and Stop; the
  status says "Listening", the tool's `doing` words or its own summary, or "Thinking" before the first tool, cut to
  24 characters with "…";
- notes never show in Sosia's own screenshots (they are overlay panels, `sharingType .none`).

## Left out

- **Moving and resizing** (research §10). Plan 25, so this plan stays reviewable.
- **Replies moving into notes by themselves** (research §6, first bullet). Sosia can't tell from a reply alone
  whether it is about something on screen. The model decides: `system.md` says to use `note` beside the thing for
  an answer about something on screen; the card keeps the rest.
- **Accessibility frames in the busy map** (research §3.1). AX frames are whole windows and groups, far bigger
  than the text in them, so they would mark most of the screen busy. The pixel map finds text and pictures
  itself.
- **Vision saliency** (research §9).
- **Leaving clicks on notes out of the takeover rule** (research §4, §10.3). The pointer has to move to reach a
  note, and a move of 3 points is already a takeover while Sosia acts (SPEC §11). Leaving out the click alone
  would change nothing; leaving out the moves would weaken the rule. Notes take clicks only while Sosia listens or
  rests anyway; reaching for one while Sosia acts moves the pointer, which pauses Sosia as it does today.

## Dependencies

None added. Core Graphics and ImageIO for the busy map.

## Design

### The note

| Part | Value |
|---|---|
| Width | Text up to 332 pt wide, plus 14 pt padding each side: at most 360 pt. |
| Text | 17 pt medium, line spacing 3, left aligned. Lines starting "- " or "* " become "• ". |
| Box | Solid, radius 14, soft shadow. Light: `#F4F6FA` with dark text. Dark: `#22252E` with light text. |
| × | 22 pt circle, its centre 2 pt inside the box's top-right corner. Shows while the pointer is over the note; always there for VoiceOver ("Close note"). |
| Panel | One small panel per note, the note plus a 24 pt margin for the × and the shadow. `OverlayPanel(interactive: false)`, so `sharingType .none`, one level under the island. It ignores the mouse unless the pointer is over the note's box or its × and Sosia is listening or resting; then `setOpen` lets it take clicks. |
| Life | Sticky by default. Not sticky: 15 s plus 0.3 s a word, at most 60 s. All go on sleep. |

A note is a mark (kind `.screenNote`), so ids, names, `change_marks` and `clear_marks` work as for other marks. The
stage views don't draw it; the overlay keeps one panel per note mark in step with `marks`.

### Placing it (`NotePlacer`, pure)

Everything in Quartz points (y down), the same space as Accessibility and the screenshot.

1. **The busy map** (`BusyMap`): the latest screenshot of the display, drawn into a grey bitmap of 4 × 4 pixels for
   each 16 pt cell. A cell is busy when its pixels' standard deviation is over 10 (out of 255); its brightness is
   their mean. No Screen Recording, no map: every cell is free.
2. **Keep out:** the anchor, the island and its card, the transcript box, the confirm row and its target, and
   other notes, each with 8 pt room. The menu bar and off-screen are out too (the visible frame).
3. **Candidates:** with an anchor, its right, left, below and above, 12 pt away, aligned with its top or left edge
   and slid back on screen. Always also a scan of the visible frame on a 24 pt grid.
4. **Cost:** busy share × 1,000 + distance to the anchor's centre (or, with none, the point under the island) ÷ 10.
   Anything in a keep-out area is not a candidate. The anchor's sides get no bonus; their short distance wins.
5. **Tone:** the mean brightness of the cells under the chosen spot. Over 0.55 → dark note; else light. With no
   map, the note matches the system appearance.

### The pill (F2)

The quiet island, while nothing waits for Return:

| Part | Value |
|---|---|
| Orb | Alone, in its usual cell, no glass behind it. |
| Gap | 5 pt. |
| Pill | 26 pt high, radius 13, glass. Padding 10 pt left, 3 pt right; 4 pt gaps. |
| Status | 11.5 pt semibold, at most 24 characters then "…". |
| Mute, Stop | 20 pt circles. |

Only the pill and the card take clicks. With a question waiting, the island goes back to its plan 22 shape with the
ask row.

### Telling the model

- `note` returns `ok: m7 (plan), a note beside what it is about`, `… in empty space`, or `… in empty space; there
  was no room beside it`, then `, until removed` or `, for a while`.
- A new turn's note (with the plan and approvals notes): `Notes on screen: m7 (plan) “Practical play plan…”, m9
  “Sources…”. The user closed m5. Remove notes the new request makes stale with change_marks; keep the ones still
  useful.` Nothing when there are no notes and none were closed.

## Steps

1. **Overlay: notes model.**
   - `ScreenNote` (text, tone), `Mark.Kind.screenNote`, `NoteTone`;
   - `NoteMetrics`: bullets, size of the text, the × rect;
   - `MarkEditor`: rewriting a note re-measures it, keeping its top-left; colour and size don't apply to notes.
2. **Overlay: `BusyMap`** from a JPEG or `CGImage` and its display frame; cell lookups by rect.
3. **Overlay: `NotePlacer`**, pure, with the candidates, keep-outs, cost and tone above.
4. **Overlay: note panels.**
   - `NoteView` (SwiftUI) and `NotePanel`;
   - `Overlay.note(_:)`, the four-note cap, the sync of panels with `marks` (add, change, remove, theme);
   - `pointerMoved` also switches each note panel's mouse handling and its hover;
   - the × removes the mark, sticky or not, and calls `onNoteClosed`; `onNotesChanged` reports what is on screen.
5. **Overlay: the pill.** `IslandModel` sizes, hit rects and status for the quiet island; `IslandView`'s quiet
   layout.
6. **SosiaApp: the `note` tool.** Schema, `ToolArgs` checks, the host's `note(args)` (anchor from an id's live frame
   or a rect; busy map from `capture.frame(of:)` when allowed); `Screen.note`; `TurnTiming` counts it as seen.
7. **SosiaApp: `doing`.** Every tool's schema gains `doing`; `summary(for:)` shows it first.
8. **SosiaApp: notes in the turn note.** `NotesShown` (a `Mutex` holder) fed by the overlay's callbacks; the
   host's `newTurn()` adds its line.
9. **Brain: `system.md`.** When to use `note`, `doing`, and removing stale notes.
10. **SPEC.** §7 tool table (`note`, `doing`), §10 overlay (notes and the pill).
11. **Tests** (below), `swift format`, lint, tests twice, build the app.

## Checklist

- [x] `ScreenNote`, `NoteTone`, `Mark.Kind.screenNote`; stage views skip notes
- [x] `NoteMetrics`: bullets, size (≤ 360 pt wide), × rect
- [x] `MarkEditor` rewrites a note's text and re-measures it from its top-left; colour and size are reported as not
      applying
- [x] `BusyMap`: from a `CGImage` and from JPEG data; busy by standard deviation over 10; brightness
- [x] `NotePlacer`: anchor sides, grid scan, keep-outs with room, visible frame, cost, tone
- [x] `NoteView` and `NotePanel`: solid box, 17 pt text, × on hover, VoiceOver label, Reduce Motion
- [x] `Overlay.note(_:)`: places, adds the mark, returns the frame and how it was placed
- [x] At most four notes; the oldest goes
- [x] Note panels follow `marks`: change, remove, clear, fade, sleep, theme
- [x] `pointerMoved` switches note panels' mouse handling and hover
- [x] × closes a note and calls `onNoteClosed`; `onNotesChanged` after each change
- [x] Quiet island: orb, 5 pt gap, pill with status, Mute, Stop; sizes and hit rects; "Thinking"; 24 characters
- [x] `note` tool schema and host; returns the mark id and where it went
- [x] `doing` on every tool; `summary(for:)` uses it
- [x] `NotesShown` and the turn note
- [x] `system.md`: `note`, `doing`, stale notes
- [x] SPEC §7 and §10
- [x] Tests: metrics, editor, busy map, placer, island pill, tool schema, `doing`, note args, turn note
- [x] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit, push, roadmap row
- [x] Owner checks by hand: a note beside a game board; one in a page's margin; × closes it; Sosia removes a stale
      one on the next question; the pill's words while it works (20 December 2026: all passed, after the busy map
      and note-position fixes in e832d8a)

## What changed from the plan, and why

| Change | Why |
|---|---|
| The placer's cost uses the distance between the note's edge and the anchor, plus a small penalty by side (right 0, left 0.5, below 1, above 1.5) and 5 for a grid-scan spot | With the centre distance, a wide note below a tall anchor beat the same note to its right. Edge distance and the side order make "right if free" hold. |
| Notes take clicks only while Sosia neither acts nor waits, and Sosia's own events never open them | A note under one of Sosia's own clicks would have caught it. Checked with `SyntheticMarker`, as the takeover rule is. |
| Text over 600 characters is cut, not refused | `ToolArgs` does not enforce `maxLength`. Cutting matches `write`, and the model still sees its note. |
| `Parts.busyMap` can be swapped | Tests never capture the screen. The app uses `capture.frame(of:)` when screen recording is allowed. |
| Debug story: `--quiet` | Shows the pill and a note on the real overlay for a look by eye. Debug builds only. |
| Note panels fade in and out under Reduce Motion | A fade is the Reduce Motion substitute for movement. The hover change has no animation then. |
| Notes take clicks, and show their ×, only while Sosia listens or rests (since plan 63: at any time but during Sosia's own pointer steps) | A step can run while Sosia speaks or hears, not only while it works. Found in review. |
| Note panels sit one level under the island | The island grows for a question or the reply card after a note is placed. Under it, the ask row and the ring round its target are never hidden. Found in review. |
| A rewritten note stays at its top-left if that is still free, else it is placed again beside its anchor | Grown from its top-left, a note left of its anchor would cover it. Found in review. |
| `doing` names only steps that change no app | A click, a key or an opened app shows what it does, so the owner watches the real action. Found in review. |
| With a checklist, the pill shows its current item; with a pace other than the default, the pace's tag comes first | As the island did before. The checklist item says more than one step's `doing`. |
| The busy map also counts a plain cell as busy when it is more than 14 levels from the page's background (the brightness most plain cells share) | Found in the owner's check (20 December 2026): a note went over a 2048 board, whose flat tiles read as quiet space. |
| Sosia is told where each note is: `note` returns its place, and the turn's note lists each note's place, in model space | Same check: screenshots never show the overlay, so when told a note covered the board Sosia could only guess where it was. `change_marks` doesn't give places yet, as a moved callout is placed again after it answers. |

## Code review — 2026-12-19, against 1f0b365

### Fixes

- [x] [Correctness] A note could open to clicks while Sosia spoke or heard during a step, and catch one of Sosia's
      own clicks (`Overlay.pointerMoved`). Notes open only while Sosia listens or rests.
- [x] [Correctness] [Spec] Note panels drew over the island, so a question or card that came later could be
      hidden (`NotePanel`). Panels sit one level under the island, at the transcript's level.
- [x] [Correctness] Rewriting a note grew it from its top-left over its anchor or other things (`MarkEditor`).
      `ScreenNote` keeps its anchor; `Overlay.replaceRewrittenNotes` keeps it there if free, else places it again.
- [x] [Correctness] With a big anchor, such as a whole page, every note fell back under the island, over
      everything (`NotePlacer`). The placer tries again without the anchor before falling back.
- [x] [Correctness] `doing` replaced the summary of steps that act (`summary(for:)`). Only tools that change no
      app use it; `system.md` and SPEC §7 say so.
- [x] [Correctness] [Spec] `change_marks` let a highlight's or pointer's label reach 600 characters. Cut to 200
      again.
- [x] [Correctness] The busy map sampled with low interpolation, so thin text could be missed. Now `.medium`.
- [x] [Correctness] A note on a display that was unplugged stayed listed. `screensChanged` drops it.
- [x] [Spec] The orb was not kept out, only the pill. The whole island group is a keep-out.
- [x] [Spec] A note placed with no busy map kept the tone of the theme when it was placed. Its tone is now nil and
      follows the theme.
- [x] [Spec] SPEC §10's note sentence contradicted itself; §7's row said notes always stay. Both fixed.
- [x] [Standards] [Spec] The plan's panel row, the tool result's wording and the stale "Left out" bullet are
      corrected; the research's §10 recommendation says it became plan 25.
- [x] [Standards] Fonts are defined once, for measuring and drawing (`Font(NoteMetrics.font)`,
      `Font(IslandMetrics.pillFont)`).
- [x] [Standards] The note's colours and the pill's icon sizes are tokens.
- [x] [Standards] `Overlay.screenNotes` replaces the repeated filter; note placement is its own `placeNote`.
- [x] [Standards] `SyntheticMarker.isOurs(_: CGEvent)` replaces the copied field reads in `Overlay`.
- [x] [Standards] Renames: `IslandModel.showsPill`, `NotesShown.turnLine()`, and `Look` for the `T` alias.

### Not fixing

- `StopKeys.isOurs` reads only the marker, not the process id. Stop is a safety path; changing what it ignores is
  out of this plan's scope.
- "Note" also names a `write` mark (`Mark.Kind.note`). Renaming that kind touches plans 9–14's code and tests for
  no change in behaviour.
- The cut with "…" in `IslandMetrics.cut` and `NotesShown` stays in two places: one cuts by characters for a
  display, the other quotes the model's text. Small enough to leave.
- The 600 and 200 cuts in `NoteRequest`, `MarkChange` and `rewritten`: each guards a different input.
- `NotePlaced.frame` is unused in the app but used by tests and costs nothing.
- `NotePlacer.place` has six parameters; a type to hold them adds little for one caller and its tests.
- Repeated `switch` on `Mark.Kind`: the existing pattern for every kind.
- `let h = primaryHeight`: the file's existing style.
- The "Thinking" word: it is the pill's own word, not a phase's.
