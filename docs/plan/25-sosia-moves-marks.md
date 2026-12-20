# Plan 25: Sosia moves and resizes its marks; callouts with a line

**Date:** 2026-12-19
**Status:** done.
**Based on:** `docs/research/guided-steps.md` §1–4, from the owner's Skydive screenshots of a tutorial, and their
correction: "Sosia can move and drag-resize all that stuff".

## Goal

Sosia can move what it drew to a new target, make a note bigger or smaller, and point a note at a control with a
line, as Skydive's callouts do. The owner sees each change happen: the mark glides, and a dashed frame with
handles shows round it for a moment.

**Done means:**

- `change_marks` takes `to`: an element id or a rect. A note is placed again near its new target; a writing is
  centred on it; a highlight takes its rect; any other mark keeps its shape and moves its centre there;
- notes come in three sizes, small (14 pt), medium (17 pt) and large (22 pt), on `note` and in `change_marks`; the
  widest line scales with the size;
- a moved note or mark glides to its new place over 250 ms; a resized or rewritten one changes in place. A dashed
  frame with eight handles then shows round it for 900 ms; with Reduce Motion it jumps, and the frame shows
  without fading;
- `note` takes `line` (default true when it has an anchor). The note then sits a little away from its target, in
  quiet space, and a curved 2 pt line in the note's own colours runs from a dot on its edge to the target's edge,
  ending 4 pt short;
- the line follows the note and its target when either moves, and goes with the note;
- with `line: false`, a note goes beside its anchor as in plan 24;
- `system.md` says to move one callout from step to step, not add a note per step.

## Left out

| What | Why |
|---|---|
| Waiting for the owner's click | Plan 26 (guided steps). |
| Free sizes in points | Three sizes keep text readable, as `write` does (research §3.2). |
| Lines on `write` text and highlights | A highlight is on its target already; `write` is placed on it. Only notes stand away from what they are about. |
| The owner dragging marks | Not asked for (research, top). |

## Dependencies

None.

## Design

### `to` in `change_marks`

| Mark | With `to` |
|---|---|
| Note | `anchor` becomes the new target; `Overlay` places it again beside or near it (plan 24's placer). Its old spot is not a keep-out. |
| Writing | Centred on the new rect, kept on its screen. |
| Highlight (`box`) | Its rect becomes the new rect. |
| Pointer, drawings | Moved so their centre is the new rect's centre; shape kept. |

`to` is an element id (`e14`) from the latest snapshot, or `to_rect` (four numbers, with `display`). Not both, and
not with `move`. The host turns either into a Quartz rect; `MarkEditor` turns that into AppKit points.

### Note sizes

| Size | Font | Widest text |
|---|---|---|
| small | 14 pt | 274 pt |
| medium | 17 pt | 332 pt |
| large | 22 pt | 430 pt |

`ScreenNote.size` is a `Writing.Size`, medium by default. `NoteMetrics` measures with it. A size change keeps the
top-left, then the note is checked against the keep-outs as a rewrite is (plan 24).

### Gliding and the frame

- **Notes**: `NotePanel.update` animates the panel's frame (250 ms, ease out) unless Reduce Motion.
- **Stage marks**: `MarksView.show` gives a mark that only moved its new layer at the old place, then animates its
  translation to zero over 250 ms, instead of fading one out and the other in.
- **Frame**: `Overlay` keeps the marks it just changed for 900 ms. Each stage draws, round each one, a 1 pt
  dashed line (4 on, 3 off) 3 pt outside it, in the orb colour, with eight 7 pt white squares with a 1 pt
  orb-colour border at the corners and side midpoints. It fades out over 200 ms. Changes by `change_marks` or a
  re-placed note show it; new marks don't.

### Callout lines

- **Placing.** With a line, the side spots sit 40 pt from the anchor, not 12. The scan only looks between 40 and
  160 pt from the anchor's edges. The scan penalty is 2, not 5, so a quiet spot a little further away can win over a busy
  one beside the target. The rest of plan 24's placer stays.
- **Drawing.** On the stage, which is above the note panels and never takes clicks:
  - the line starts at the point of the note's box nearest the anchor's centre, with a 5 pt dot there;
  - it ends on the anchor's edge, 4 pt short, on the line towards the note's centre;
  - it bends gently: a quadratic curve whose control point is offset to one side by 15 % of its length, up to
    40 pt;
  - it is 2 pt wide, in the note's own fill, edged 4 pt wide in the note's ink at half strength. The note's
    tone is chosen to stand out from the screen behind it, so the line does too.
- **Following.** The path animates with the note's glide. When the note goes, the line goes.
- **Pure.** `CalloutLine.path(from:to:)` gives the start, end and control point, for tests.

### The result words

`note` returns `ok: m3, a callout with a line to what it is about` when it has a line. `change_marks` reports
`m3 moved to e14` for a `to`. A size on a note no longer gives "whose size follows its words".

## Steps

1. **Overlay: sizes.** `ScreenNote.size`; `NoteMetrics` by size; `MarkEditor` applies `size` to notes.
2. **Overlay: `to`.** `MarkChange.to` (Quartz); `MarkEditor` moves each kind; `Overlay` re-places notes whose
   anchor changed.
3. **Overlay: callout lines.** `NoteRequest.line`; `ScreenNote.line`; `NotePlacer` with a line; `CalloutLine`;
   stages draw the lines.
4. **Overlay: gliding and the frame.** `NotePanel` animates; `MarksView` slides moved marks; `Overlay` tracks just
   changed marks; stages draw the frames.
5. **SosiaApp.** `note` schema: `size`, `line`. `change_marks` schema: `to`, `to_rect`. The host resolves them and
   words the results.
6. **Brain: `system.md`.** Callouts with lines; move one callout from step to step with `to`; sizes.
7. **SPEC §7 and §10.**
8. **Tests**, `swift format`, lint, tests twice, build the app, and a look by eye with the debug story.

## Checklist

- [x] `ScreenNote.size`; `NoteMetrics` by size (14, 17, 22 pt; widest 274, 332, 430 pt)
- [x] `MarkEditor`: `size` on a note re-measures it from its top-left
- [x] `MarkChange.to`; `MarkEditor` moves notes (new anchor), writing (centred), highlights (rect), the rest
      (centre)
- [x] `Overlay`: a note with a new anchor is placed again, its old spot not kept out
- [x] `NoteRequest.line`, `ScreenNote.line`; the placer's line spots (40 pt; scan within 160 pt; penalty 2)
- [x] `CalloutLine.path`: start on the note's edge, end 4 pt short of the anchor, gentle bend
- [x] Stages draw callout lines with a dot and a halo; they follow and go with the note
- [x] `NotePanel` glides; Reduce Motion jumps
- [x] `MarksView` slides a mark that only moved
- [x] The dashed frame with eight handles for 900 ms after a change; Reduce Motion without fading
- [x] `note` schema `size` and `line`; `change_marks` `to` and `to_rect`; checks (one target; not with `move`)
- [x] Result words for callouts and `to`
- [x] `system.md`; SPEC §7 and §10
- [x] Tests: sizes, `to` per kind, the placer with a line, `CalloutLine`, host arguments (the frame's timing by
      eye; see below)
- [x] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit, push, roadmap row
- [x] Owner checks by hand: a callout with a line to a small button; "move it to the Play button"; "make that
      bigger"; the frame as it changes. Done on 20 December 2026 with the Claude Code brain, on a YouTube player:
      all passed after the `point` change in the table below. "large" is the top size; a fourth was offered and
      left for now.

## What changed from the plan, and why

| Change | Why |
|---|---|
| The line is in the note's own fill, edged in its ink, not the orb colour with a white halo | By eye, the orb-colour line with a white halo all but vanished on a white page. The note's tone is already chosen against the screen behind it. |
| A callout's scan spots are at least 40 pt from the anchor, as well as at most 160 pt | Otherwise a scan spot 10 pt away beat the 40 pt side spots, and the line was too short to draw. |
| A callout with no room within 160 pt goes to empty space and keeps a long line; the result says so | The line still shows what it is about; the model hears "a callout in empty space with a long line…". |
| The frames' timers are cancelled when marks are cleared or removed | A frame could otherwise come back for a mark that had gone. |
| The quiet debug story shows a small callout, then moves it to a second control after 4 s | For the look by eye. |
| The line ends at the target's point nearest the note's dot, not on the line to the note's centre | Simpler, and from a note beside a long control it meets the control straight on rather than slanting to its middle. |
| The dashed frame shows after the glide, and only for moves, resizes and rewrites | From the review: at once, it sat round empty space for 250 ms; a pin or a colour changes nothing to frame. |
| A resized note changes in place rather than gliding; `to` turns a note's line on | From the review: the box drew at its new size in the old frame; a note given a target is a callout. |
| A moved callout uses the busy map by its new target and takes the tone there; a drawing and its label move together | From the review. |
| No test of the frame's 900 ms | It is a timer in `Overlay`, which needs real screens; checked by eye with the debug story. |
| `point` with words makes a small callout with an id, which fades; without words it is still the dot. A highlight's tag keeps one size, and asking to resize it says to use a note instead. The prompt asks for a note when the owner wants one pointing at something | Found in the owner's check (20 December 2026): "a note pointing at" made `point`'s labelled dot, which had no id, so "make that bigger" was refused and Sosia wrote large text beside it. Rewording the prompt and the tool did not change the model's choice, so a labelled `point` now makes what was asked for. |

## Code review — 2026-12-19, against b713297

### Fixes

- [x] [Correctness] A callout moved with `to` is placed without the busy map and keeps its old tone
      (`Overlay.replaceRewrittenNotes`) — the host passes the busy map to `changeMarks`; the new spot's tone is kept
- [x] [Correctness] `to` on a labelled drawing puts its label over the target (`Mark.moved(to:)`) — marks that share
      a tag move by the same offset as the first one
- [x] [Correctness, Spec] A note moved with `to` gets a line only if it had one — `to` turns the line on
- [x] [Correctness] A rewritten note's box changes size before its panel's glide ends (`NotePanel.update`) — the
      box takes its new size with the frame
- [x] [Correctness, Spec] The dashed frame shows at the destination while the mark glides, and for sticky-only or
      colour-only changes — it shows after the glide, and only for moves, resizes and rewrites
- [x] [Correctness] "m4 moved" is said for a mark removed in the same change; a move with no room near is not
      said — both fixed in the host's words
- [x] [Correctness] The debug story's delayed move is never cancelled — kept and cancelled with the story
- [x] [Spec, Standards] SPEC §10, Done means and research §4 say the line is in the orb colour — corrected
- [x] [Spec] The line ends at the target's point nearest the dot, not on the line to the note's centre — recorded
      under "What changed"
- [x] [Spec] The new `system.md` bullet split the `note` bullet — moved after it
- [x] [Spec] The tests item names "the frame's timing", which has no test — reworded
- [x] [Standards] Two copies of the fade-in in `MarksView` — one helper
- [x] [Standards] `NoteMetrics.font` (medium) has no callers — removed
- [x] [Standards] Note font sizes 14 and 22 are literals — in `Tokens.ScreenNote`
- [x] [Standards] "A line only comes with an anchor" is in three places — `NoteRequest` alone
- [x] [Standards] `editing` and `edited` hold the frame timers — renamed `frameTimers`, `showFrame`
- [x] [Standards] `moved` in `changeMarks` is shadowed inside the loop — renamed
- [x] [Standards] No tests for `to` with an element id or for the long-line words — added
- [x] [Standards] `guided-steps.md` cites a line number — cites the symbol

### Not fixing

- [Spec] A rewritten writing cross-fades rather than glides — its shape changes, so a fade reads better; Done means
  now says "moved" marks glide.
- [Standards] `placeNote`'s `stay` and `leaving`, the callouts tuple, `reshape` finding the dot by order, the
  repeated `switch kind`, unlabelled second arguments — judgement calls in line with the code around them; the
  churn buys little.
- [Standards] `guided-steps.md` names OpenAI and MacStories as sources — they are sources, not the owner's company.
