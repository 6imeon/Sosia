# Drawing curves

**Date:** 27 December 2026. **Asked by:** the owner, after Sosia said of its own drawing in Excalidraw: "My mouse can only press,
move in one straight line and let go, so each pencil stroke comes out straight." Later the same day: Sosia's own drawing on the
screen should get better too.

## 1. What was wrong

| Part | Before | What came of it |
|---|---|---|
| The mouse | `drag_to`: a press, a straight line, a let-go | No curve, whatever the app |
| One call for each stroke | A rabbit is 16 calls, each with a look after it | Slow, and parts that don't meet |
| `draw` on the screen | One line through 2 to 50 points. No fill, no width | A picture was a few loose lines |

## 2. How fast to move the mouse

Measured in the real excalidraw.com, in a headless Chrome at 60 frames a second, by reading back the points it kept. "Worst" is the
furthest the true curve is from what was kept.

| Way | Circle, 220 pt radius | Circle, 28 pt radius | Three waves |
|---|---|---|---|
| 15 steps, 14 ms apart (the old drag's) | 19.1 pt, 0.25 s | 2.4 pt, 0.24 s | 23.8 pt, 0.24 s |
| A point each 6 pt, 8 ms apart | 0.2 pt, 1.87 s | 1.4 pt, 0.27 s | 1.8 pt, 1.89 s |
| A point each 8 pt, 16 ms apart | 0.1 pt, 2.80 s | 1.1 pt, 0.38 s | 1.4 pt, 2.83 s |
| A point each 8 pt, 17 ms apart | 0.1 pt, 2.98 s | 0.3 pt, 0.41 s | 0.4 pt, 3.01 s |
| **Closer on bends (0.3 pt), at most 24 pt, 17 ms apart** | **0.3 pt, 1.07 s** | **0.3 pt, 0.40 s** | **1.1 pt, 1.51 s** |

- **Excalidraw keeps one place for each frame.** Its pointer-move handler is throttled to animation frames (`App.tsx`,
  `withBatchedUpdatesThrottled`; read at commit c2afe49b). At 8 ms half the points were lost. At 16 ms about 3 in 100 were, now and then on
  a bend. At 17 ms none were.
- **Points belong on the bends.** Spacing them by how sharply the line turns halves the time at the same closeness.
- Not measured: a real mouse event from Sosia (these came through Chrome's own test interface), and a 120 Hz screen, which loses fewer.

## 3. Pasting real shapes

Excalidraw's paste (`live-diagrams.md` §2) also takes a `line` through many points.

- Close to the true curve, about 0.3 s a shape however long it is, with any colour, width and fill. The pencil needs the app's colour
  picker for each.
- A `line` through few points with Excalidraw's own rounding left a gap where the ends meet. Many points and no rounding didn't.
- **It fills only a closed line.** An open one with a fill needs a closed one without an outline under it.
- A pasted `freedraw` came out about five times too thick.
- A paste is centred on the pointer and scaled by the zoom, so the zoom has to be known. The page's own button says it: "Zoom: 90%".
- Its parts are loose unless they came in one paste, where `groupIds` keeps them together.

- With its hand-drawn wobble (`roughness: 1`) small fills with no outline came out ragged, so those go without.
- **An empty Excalidraw has a menu in its middle.** Its buttons take a click ("Open", "Help", "Live collaboration"), and a paste over one is
  ignored: the first try drew nothing at all. Picking another tool (H) takes the menu away, and the first paste puts the pointer
  tool back. The box diagrams of plan 20 had the same fault.

draw.io has a shape for any outline, `mxgraph.basic.polygon`, with its points from 0 to 1 (`shapes/mxBasic.js`). `polyline=1` leaves it
open. A rabbit of 16 parts went in with one paste, grouped. On its dark page it turns the colours over itself, as Excalidraw does.

**The pencil.** The same rabbit, outlines only, took 35 strokes, 546 places and 11 s in Excalidraw. Its pencil smooths a stroke, so the end trails
behind and closed lines had a gap; going 12 pt on past the start closes it.

## 4. How the model should say a picture

The same two rabbits, one sitting and one mid-leap, asked of the same model twice: as SVG path data, and as lists of points.

| | Letters, sitting / leaping | What it looked like |
|---|---|---|
| Points, joined straight | 2,403 / 2,444 | A cut stone: corners on every round thing |
| Points, a smooth line through them | 2,403 / 2,444 | Good. The corners that should be sharp went round too |
| **SVG paths** | 2,736 / 2,497 | Best: round where round, sharp where sharp, and more in it |

Two pictures from one model are a small sample. The difference between straight and either curve is plain; between the two curves it is a
judgement.

## 5. What follows from it

1. A drag through points, for any app: a smooth line, closer points on the bends, 17 ms apart.
2. A tool for a whole picture in one call, in SVG paths in a box of its own, so the model thinks about the picture and not the screen.
3. Where Sosia knows the whiteboard, paste shapes. In another drawing app, use its pencil. Otherwise draw on the screen.

## 6. Why the first line came so late

The owner's first four pictures on 0.1.4, from Sosia's own timing file, in seconds after their last word:

| | The model began to write | First line drawn | Tokens written |
|---|---|---|---|
| 1 | 1.3 | 15.0 | 2,004 |
| 2 | 3.9 | 18.4 | 2,401 |
| 3 | 4.8 | 22.7 | 2,855 |
| 4 | 5.2 | 23.1 | 3,156 |

Drawing itself took 3 to 7 ms to begin. The wait is the model writing the whole picture, at 150 to 180 tokens a second, and before that up to
4 s of thinking.

**A call runs when it is written, not when the reply ends.** In all 29 recent turns with three or more calls in the first reply, the first
tool started 0.4 to 4.1 s before that reply was over. So a picture sent as several calls is drawn while it is being written.

| Way | First line | Needs |
|---|---|---|
| Read the call while it is being written | About as soon | The maker must send the call in bits. A whiteboard's step must pass the gate, and that needs a whole call |
| **Several calls, the big shapes first** | After about three parts | Nothing new with Claude Code. Codex also hands over each call by itself, not timed. With an API key, Sosia's own loop must start them early |
| Ask for a simpler picture | After all of it | Worse pictures |

The first three parts of the two sample rabbits are about a fifth of the whole. At the pace above that is 2 to 4 s of writing where it was 14 to 18.
