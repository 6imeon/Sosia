# Plan 97: Drawing pictures, with curves

Sosia told its owner why its rabbits were made of straight lines. The measurements are in `docs/research/drawing-curves.md`.

## What it does

- **`sketch`** draws a whole picture in one call: parts, each an SVG path with its line, fill and width, or a few words. The model draws in
  a box of its own (400 by 400 unless it says), and says where the picture goes.
  - In **Excalidraw** each part is pasted as a real shape, one after another as the owner watches. `together` pastes it all at once,
    grouped, so it moves as one.
  - In **draw.io** it goes in one paste, grouped.
  - With `how: pencil`, the strokes are drawn with the mouse in the app in front, with whatever pencil is chosen there.
  - Otherwise **on the screen**, on Sosia's overlay: one mark with fills and widths that draws itself on, and that `change_marks` moves,
    resizes or takes away whole.
- **`click` takes `path`**: a drag that follows points in a smooth line, in any app.

## Decisions

| Question | Decision | Why |
|---|---|---|
| Paths or points | SVG paths for pictures, points for the drag | Research §4 |
| Pace of the mouse | 17 ms a point, closer on bends, at most 24 pt | Research §2 |
| Paste or pencil in Excalidraw | Paste | Exact, any fill, about 0.3 s a part |
| A part at a time | Yes, unless `together` | The owner watches it grow, as in plan 39 |
| The zoom isn't known | One paste | Parts pasted one by one would drift apart |
| Safety of the pencil | Every stroke's ends are looked at, all in the front app's window and none on a control | A stroke is a drag, and a drag can move things |
| Words in a picture | Checked as a diagram's labels are | The same rule on words from the screen |

## What turned out differently

- **An empty Excalidraw has a menu in its middle**, which took the click and ignored the paste, so nothing was drawn. Both `sketch` and the
  diagrams of plan 20 now press beside it and pick another tool, which takes it away. When no menu is there, a diagram begins as before.
- **`change_marks` takes `scale`**, for a picture, a drawing and written words. Without it "make it bigger" meant drawing it all again.
- **The Mac's own mouse events weren't measured.** The pace comes from Chrome's test interface (research §2). The owner's try is the check.

## Checklist

- [x] A smooth line through points, and its pacing, with tests
- [x] `Hands`: a drag along a path, and a gesture for it
- [x] `click` takes `path`
- [x] SVG path reader, with tests
- [x] The picture's request and its placing
- [x] Excalidraw, draw.io, the pencil
- [x] The overlay's picture mark: fills, widths, moving, resizing
- [x] The tool, its safety, what the model is told, the handbook
- [x] Tried in the real Excalidraw (headless): the paste Sosia makes
- [x] Tests, documents, review
- [x] Tried by the owner: "the drawings are very good", but slow to begin (plan 98)

## Code review — 27 December 2026, against 06db284

### Fixes
- [x] [Correctness] The pencil's check ended at the first stroke that would ask, so later ones weren't looked at. Every stroke is judged, one the
  rules block comes before one they ask about, and all their ends count for what the owner said never to touch
- [x] [Correctness] A huge text size crashed the paste. Sizes and places have limits
- [x] [Correctness] The opening click went to a corner without looking. It goes only when the menu is there, to a place with no control on it
  and no other window over it
- [x] [Correctness] A picture was walked and looked up before it was known to fit; a long straight line was slow to thin. It is checked first,
  thinning looks a short way ahead, a pencil draws 300 lines at most, and Stop ends the looking
- [x] [Correctness] A drag that ends on the control it began on presses it, but was judged as a drag. It is judged as a click, for `drag_to` too
- [x] [Correctness] Small circles lost their shape
- [x] [Correctness] After Stop the model wasn't told how much was drawn
- [x] [Correctness] A part outside its place could be drawn on a screen Sosia is kept off
- [x] [Correctness] Every place of a stroke asked the window server which window is there; now every sixth, and the last
- [x] [Spec] A ring was a hole on the screen and a disc in Excalidraw. Fills are solid everywhere, and the model is told
- [x] [Spec] "Undo it with cmd+z" took back the last part, not the wrong one
- [x] [Spec] `scale` on a highlight, pointer or note said it had worked
- [x] [Spec] `display` was ignored in an app
- [x] [Spec] Words counted as no size, so a caption at the edge moved a picture pasted at once
- [x] [Spec] On the API's own computer tools the model was sent to `click` with `path`, which isn't there
- [x] [Spec] Drawing a picture again took away anything with its name; now only when a picture has it. One without a name gets its own
- [x] [Standards] The change to the diagrams' beginning is noted above; "closed or meeting" is said once; clearer names

### Not fixing
- `PictureDrivers.runs` asks which driver it has: a method on `WhiteboardDriver` would make `Diagram` know of `Sketching`, which is above it
- The canvas checks are like `DiagramTool`'s, but the words and the areas differ
- With the pencil in an app Sosia doesn't know, a stroke could begin on something that isn't a control, such as a file's icon. `click` with `drag_to`
  can do the same, and is judged the same
- The pencil's refusals have no test of their own: they need a real window. The order of verdicts and the strokes are tested
