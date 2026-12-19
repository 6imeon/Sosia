# Screen notes and a small status line

**Date:** 2026-12-19
**Asked for by the owner**, with six screenshots of Skydive playing and studying Tetris:

- "look at how skydive responds. it can identify what's on screen and place the text boxes in the best place.
  also those text boxes have an x where we can close a specific message but it can close them itself";
- "also look at how it shows its thinking too, nice and small".

SPEC §14 still holds: take behaviours, not looks.

## Decision (2026-12-19)

The owner looked at mockups D, E and F on the design canvas and chose:

| Question | Choice |
|---|---|
| How notes close | **An × on each note, and Sosia also clears notes itself** when the step or topic moves on (mockup D). |
| Where notes go | Beside what they are about, or in the screen's emptiest spot, light or dark to suit what is behind (D and E). |
| Status style | **F2: a small pill under the orb.** The orb floats; the pill holds 2–4 words, Mute and Stop. |

## 1. What the screenshots show

| Shot | What Skydive does |
|---|---|
| Tetris, dark game | A reply ("Yes — that was a poor run.") in a light bubble, one line, placed **beside the game board** it talks about, not under the island. A small round control sits at its right end. |
| Tetris, after a loss | The same: a one-line reply beside the thing it is about, over a dark area. |
| A wiki page, light | A long reply (four lines) in a **dark** box, over the page's left side, in large type (about 20 pt). |
| The same page | Two boxes stacked on the right, in the page's **empty margin**: "Practical play plan" with five bullets, and "Sources: …". They don't cover the article. |
| The island, three times | The orb, and under it a small pill with **two or three words** and a stop control: "Listening", "Analyze Tetris", "Improve Tetris approach". |

So:

1. **Where.** A note goes beside the thing it is about, or into empty space. It never covers the text the user is
   reading.
2. **Contrast.** Light notes on dark areas and dark notes on light ones. Solid fill, not glass.
3. **Several at once.** Notes stack with a small gap and stay while they are useful.
4. **Closing.** Each note has a small round control; the owner says it is an ×. The assistant also closes notes by
   itself.
5. **Status.** A short title of the task replaces the state word while it works. It is small: one line, about
   11 pt, under the orb.

Public write-ups say only that Skydive replies "through on-screen text bubbles, arrows, and highlights". None
describes placement or closing ([MediaPost][mp], [Analytics India][aim]). The rest above is from the screenshots.

## 2. What Sosia has today

| Part | Where | Gap |
|---|---|---|
| `write` | `ToolSchemas`, `Overlay/Views/Sketch.swift` (`Writing`) | Handwriting-style ink, up to 200 characters, placed by element id or x,y. The model must pick the spot. No box, no ×. |
| `change_marks`, `clear_marks` | Plan 14 | Marks have ids and names, and the model can change or remove one. This is the "it closes them itself" half already. |
| Reply card | Plan 22 | Always under the island, one at a time. |
| State word | `OverlayPhase.word` | "Listening", "Working". Plan 22's quiet island dropped it. |
| Stage panels | `OverlayPanel`, click-through | Nothing on the stage can take a click, so no × today. |
| Screenshots | Eyes | Sosia already captures the screen each turn. The overlay is left out of it (SPEC §11). |

## 3. Placing a note

### 3.1 Inputs

- **An anchor**, when there is one: an element id, a rect, or "what I last looked at or acted on" (the last
  target's frame).
- **A busy map** of the screen: a grid of 16 pt cells, each marked busy or free.
  - **From pixels.** Scale the latest screenshot down to one pixel per cell with vImage. A cell is busy when the
    brightness in it varies (text, pictures, edges). A plain area, such as a page margin or an empty game
    background, is free. This is cheap (well under 5 ms for a 4K screen) and needs no model.
  - **From Accessibility.** Frames of text, buttons and fields in the front window are busy.
  - **From the overlay.** The island, the transcript box, other notes, the confirm row and the pointer's target
    are busy. The overlay isn't in the screenshot, so it has to be added by hand.
- Apple's Vision saliency requests (`GenerateObjectnessBasedSaliencyImageRequest`, macOS 15+) give rectangles of
  what draws the eye ([Apple][saliency]). They are slower (tens of ms) and tuned to photos, not text. Keep them as
  a later option.

### 3.2 Choosing the spot

1. Measure the note: up to 360 pt wide (plan 22's card measure), wrapped.
2. With an anchor, try right of it, left of it, below, then above, 12 pt away. Without one, try the free areas
   nearest the screen's top centre (under the island).
3. Score each spot: the busy cells it covers (a lot), the distance from the anchor (a little), and off-screen or
   under the menu bar (never).
4. Take the best. If every spot covers text, fall back to plan 22's card under the island.
5. A second note on the same anchor stacks under the first, 8 pt apart, like the "plan" and "Sources" boxes.

### 3.3 Contrast

Average the screenshot's brightness under the chosen spot. Bright → dark note with light text. Dark → light note
with dark text. Solid fill with a soft shadow, radius 14, text at 17 pt (bullets allowed, no other markdown).

## 4. Closing

| Who | How |
|---|---|
| The owner | A small round control at the note's top-right corner, showing an × when the pointer is near. |
| Sosia | Notes are marks: `change_marks` with `remove`, or `clear_marks`. Each has an id and an optional name. |
| Time | A reply note fades after its reading time (plan 19). A question, or a note the model makes sticky, stays. |
| Sleep | All notes go when Sosia sleeps. |

Two things need care:

- **Only the × takes clicks.** Today every stage panel is click-through. Each note gets a small panel the size of
  its ×, or a view whose `hitTest` answers only inside the ×. The rest of the note lets clicks through. The
  correctness review of plan 22 found that the island's panel already takes clicks over its whole frame. The same
  fix (hit-test only the visible shapes) belongs here too.
- **The owner's click on × must not pause Sosia.** `InputWatcher` treats any real click as the user taking over
  (SPEC §11). A click inside one of Sosia's own controls (the island's buttons, a note's ×) should be left out.
  The overlay can tell Safety the rects of its own controls.

## 5. A small status line

Skydive's pill reads like a task title, not a state.

| Source | How | Verdict |
|---|---|---|
| A `doing` field on each acting tool | "2 to 4 words: what you are doing, shown under the orb." It needs no extra round trip, because it rides on the tool call the model makes anyway. | **Use.** |
| The tool's own name | "Pressing keys", "Looking", "Opening Safari" | Use when the model gives no `doing`. |
| The model's thinking | Claude Opus 5.5 returns thinking blocks empty unless asked. The Claude API can return short progress notes between tool calls (`display: "updates"`, beta). The `claude` CLI path doesn't promise either. | Not now. |

The quiet island becomes (F2): the orb on its own; under it a pill with the status, Mute and Stop. The
status shows "Listening" when idle, the task's words while it works, and "Thinking" before the first tool. Up to
24 characters, cut with "…".

## 6. Replies with speech off

Today (plan 22) every reply goes to the card under the island. With notes:

- a reply **about something on screen** goes in a note beside that thing (the last target, or an anchor the model
  names);
- a reply with no subject on screen stays in the card;
- long, structured answers ("a plan", "sources") are notes the model places itself with a new `note` tool.

## 7. Proposed tool

`note`: text up to 600 characters; optional `id` or `rect` as the anchor; optional `name`; `sticky` (default true).
It returns the mark's id. `change_marks` and `clear_marks` work on notes as on other marks. There's no x,y: Sosia
places the note itself, because the model can't see where the overlay is.

## 8. Safety

- Notes are in the overlay, so they never appear in Sosia's own screenshots (SPEC §11). The busy map adds them by
  hand.
- A note's text is the model's words, under the same rule as `write`: never passwords, codes or card details.
- A note never covers the confirm row or the target of a step that is waiting for Return.
- Text on screen stays data. A note placed by what's on screen changes where words go, never what Sosia does.

## 9. Not doing

- Vision saliency, until the pixel and Accessibility map is shown to place badly.
- Copying Skydive's exact look (SPEC §14).

## 10. Moving and resizing

> **Corrected (2026-12-19).** The owner meant that Sosia moves and resizes its own marks, not that the owner drags
> them. The dashed frame is Skydive editing its own caption. See `guided-steps.md`; the hand-dragging below is
> dropped.

The owner sent a seventh screenshot: a Skydive caption ("Yes — I can use either monitor") with a dashed frame and
eight square handles, the pointer resting inside it. The owner asked whether Sosia should do the same, "if it's
better".

### 10.1 What is known

| Source | What it says |
|---|---|
| The screenshot | The frame shows while the pointer is over the caption. Eight handles: four corners, four edge midpoints. The caption's text is large and on one line. |
| OpenAI's Skydive page ([docs][docs]) | "Skydive can show text, add annotations, and draw directly on your screen." "Move your mouse or start typing in another app to take over." Nothing on moving or resizing. |
| MacStories ([review][ms]) | Skydive overlays "custom UI elements next to Apple Mail". Nothing on moving them. |

So the frame's behaviour is read from one picture. That is enough to copy the behaviour, not the look (SPEC §14).

### 10.2 Is it better for Sosia?

Yes, for text the owner reads. No, for marks that point at something.

| Mark | Movable? | Why |
|---|---|---|
| Notes (plan 24) and the reply card | **Yes**, move and resize | Sosia's placement can be wrong. A note over what the owner wants to see is the main failure; dragging it away fixes it without words. |
| `write` text | Yes, move only | Same reason. Its size is one of three set sizes. |
| Pointers, highlights, circles, arrows, diagrams | No | They mark a place on the screen. Moved, they would point at the wrong thing. |

### 10.3 How it would work

- **Hover shows the frame.** The pointer monitors from plan 22 already make the island take clicks only over its
  shapes. Notes join the same hit test. With the pointer over a note, the note takes clicks and shows the frame,
  handles and ×. Away from it, clicks pass through.
- **Drag inside moves it. Drag a handle to resize it.** Width changes reflow the text. Height follows the text,
  up to the screen. Corners also scale the font between 13 and 28 pt, so a short caption can be made big, as in
  the screenshot.
- **Clicks on Sosia's own notes aren't a takeover.** `InputWatcher` treats the owner's clicks as taking over (SPEC
  §11). The overlay tells Safety where its notes are; a press that starts inside one is left out. A press anywhere
  else still pauses Sosia at once.
- **A note the owner moved stays put.** Sosia never moves it again and placement avoids it. The model can still
  change its text or remove it. The next tool result says "the user moved note 3", so the model doesn't put a new
  note back in the same spot.
- **Clicking through.** While the pointer is over a note, the app under it doesn't get the click. That is the
  trade: to reach something under a note, drag the note away or close it.
- **Reduce Motion.** The frame appears without fading.

### 10.4 Risks

| Risk | Answer |
|---|---|
| The owner meant to click the app under a note | The frame shows first, so it's clear the note will take the click. Hover-only: nothing takes clicks when the pointer is elsewhere. |
| Dragging a note while Sosia acts | Only Sosia's own panel moves; no events go to other apps. Sosia doesn't pause. |
| Screen capture | Notes stay invisible to capture (`sharingType .none`), moved or not. |

**Recommendation (dropped, see the note at the top of §10):** do this for notes, the reply card and `write` text.

[mp]: https://www.mediapost.com/publications/article/420110/openai-voice-vision-app-can-run-a-marketers-mac.html
[aim]: https://analyticsindiamag.com/ai-news/openai-unveils-skydive-to-control-computers-through-voice-in-real-time
[saliency]: https://developer.apple.com/documentation/vision/generateobjectnessbasedsaliencyimagerequest.md
[docs]: https://learn.chatgpt.com/docs/features/skydive
[ms]: https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/
