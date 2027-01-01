# Plan 122: labels that line up

**Date:** 2026-12-31
**Goal:** the owner found that the labels of a drawing sometimes don't line up with it. Drawing in a whiteboard should be quicker too.
**Status:** built and reviewed. Two ways are off until the owner has tried them (below).

## The owner's choice

31 December 2026: a diagram in a whiteboard **always grows box by box**, never all at once. So it doesn't go on as one paste, though
that would be quickest. As before, one paste is used only where the canvas is below 50% or above 200%, as an arrow drawn by hand
there would be a hair or a bar (plan 100), and in draw.io (plan 39).

## What was wrong

| Fault | Now |
|---|---|
| An arrow's label was at its tail, inside the box it leaves | Beside the arrow's middle, clear of boxes, other words and other arrows |
| Two boxes side by side were 60 points apart, too near for most words | As far apart as the arrow's words need, where the row still fits |
| A box's label went onto a new line at 360 points, whatever the size of its box | It wraps and shrinks to its box, ellipse or diamond |
| A "box" was one curve bent through its corners | Straight sides and small round corners |
| Long words in a picture went onto two lines, set from the left | One line, centred |
| Words made smaller or bigger kept a frame that no longer fitted them | Measured again |
| A highlight's tag could be off the screen | It goes above instead, and stays on the screen |
| A drawn line's label was under the box round the line | By the line itself |
| Words were there before the shape they name | They come as their shape is finished. The whole takes no longer |
| Finding a box by its label stopped at the first line that was near enough | Lines are joined until they are the label |
| In Excalidraw every letter was taken to be half as wide as it is high | Each letter's own width, from a small table |
| In draw.io each piece of a picture moved to the grid by itself | All pieces move together |
| In Excalidraw the words of an arrow from A to C were typed into B, when B lay between, and could become B's | They are typed where the arrow is clear, so they are the arrow's. Excalidraw still shows them on its middle, so they can lie over B until `slidesWords` is proven |
| The same in one paste, below 50% or above 200% | The paste says how far along the arrow they go (`labelPosition`). An older Excalidraw keeps them in the middle |

The table of letters is in `Sources/Features/Diagram/ExcalidrawLetters.swift`. It holds widths measured from Excalifont, not the font.
Excalifont is under the SIL Open Font License 1.1.

## Before and after

Points, on the code as it was and as it is. The same labels in both: short, long and very long, with sizes from 9 to 96.

| Measured | n | Before | After |
|---|---|---|---|
| A diagram's box label, past the side of its box | 12 | 31 on average, 63 at worst | 0 |
| An arrow's label, how much of it lies on a box | 12 | 71% on average | 0 |
| An arrow's label, from its edge to the arrow's middle | 12 | 21, 32 at worst | 10, 12 at worst |
| Side by side in a whiteboard: how far "sends audio" went over each box | 1 | 23 | 0, with 30 to spare on each side |
| The same for "asks for the weather" | 1 | 58 | 0, with 42 to spare |
| A shape's outline, off its true sides | 2 | 25 for a box, 8 for a diamond, both at worst | 5 at a box's round corners, 1 for a diamond |
| A drawn line's label, from the line | 15 | 53, 178 at worst | 6, 8 at worst |
| Words made smaller or bigger, how far their frame was wrong | 20 | 23, 94 at worst | 0 |
| A picture's words, off their middle | 16 | up to 33 and on two lines | 2 at most sideways, one line |
| Highlights near the screen's edge whose tag was partly off it | 6 | 5 | 0 |
| A wrapped label found in a whiteboard, off its middle | 5 | 12 (3 of 5 wrong) | 0 |
| Words in Excalidraw, off their middle, sizes 12 to 96 | 18 | 11, 61 at worst | 0.1, 1 at worst |
| Pieces of a picture in draw.io, off each other | 3 | 5, 13 at worst | under 0.1 |
| Words before their shape was drawn | 1 | up to 2.8 s | 0 |

The time a diagram takes in Excalidraw at the "Steady" pace, worked out from its own steps and waits, not timed in the real app:

| Boxes and arrows | Before | Now | With `growsQuicker` |
|---|---|---|---|
| 3 and 2 | 4.1 s | 2.3 s | 1.8 s |
| 12 and 14 | 21.7 s | 12.5 s | 9.0 s |
| 30 and 36 | 54.8 s | 31.5 s | 22.5 s |
| Any, in draw.io (one paste) | 0.8 s | 0.5 s | |

The gap between two steps is 40 ms at most, as it already was for pictures, and none after a paste, which has its own wait.

## Checklist

- [x] Each fault above, with a test that measures the distance: `WordPlacingTests` and `LabelsLineUpTests`
- [x] The same tests run on the code as it was, where they fail
- [x] Pictures of a diagram both ways round, diamonds with long words, drawn curves and a scaled picture, before and after, looked at
- [x] The shorter gap between steps, and none after a paste
- [x] A diagram with labelled arrows, and a box added to it, tried by the owner in Excalidraw on 1 January 2027: "looks good"
- [ ] The same on the screen, outside a whiteboard app
- [ ] A picture in pieces tried by the owner in draw.io
- [ ] `growsQuicker` tried by the owner
- [ ] `slidesWords` tried by the owner
- [ ] `labelPosition` tried by the owner

### To try by hand

The first two are constants at the top of `Sources/Features/Diagram/ExcalidrawDriver.swift`. Excalidraw's source says all three work. Only
the real app can prove it. Set one to `true`, build, and draw in an empty Excalidraw at 100%. The third is on: only zoom out first.

| Constant | What it changes | Ask for | It works when |
|---|---|---|---|
| `growsQuicker` | The pointer moves to the next box's place, with no click and no Esc. An arrow is dragged in 6 moves, not 15 | "Draw how an online shop works, with about 12 boxes and words on the arrows", three times | Every box is there. Every arrow is joined at both ends: move a box and its arrows follow. No words are missing or in the wrong place |
| `slidesWords` | The words of an arrow that runs under another box are dragged along it to where it is clear | "Phone, server and store, one below the other. Phone to server, server to store, and phone to store with the word backup" | "backup" is beside the server box, not on it, and the arrow hasn't moved |
| `labelPosition` | In one paste, how far along its arrow a label goes | The same three boxes, with the board at 40% | "backup" is clear of the server box |

If a box is missing with `growsQuicker`, the paste came while Excalidraw was still closing the last arrow's words.

## Left as it is

- **A browser page's own zoom.** At 125% the shapes are 25% too big. The browser doesn't give Sosia its page zoom in a way that can be
  relied on, and a wrong guess would put every shape in the wrong place.
- **An arrow you ask for by itself** keeps its words at its tail: there they are a note that points at something.
- **An arrow from A to C still runs across B** when B lies between. On the screen its words are clear of B, but the line itself isn't. In
  Excalidraw its words can lie over B too, until `slidesWords` is proven.

## Code review — 2026-12-31, against 4d3ec10

### Fixes

- [x] [Spec] This plan and what's new said an arrow's words are clear of the box it runs under. In Excalidraw they are no longer
  typed into that box, but can still lie over it. Both say so now
- [x] [Spec] `labelPosition` wasn't in the plan, nor among what to try by hand
- [x] [Spec] What's new gave a figure for quicker diagrams that was worked out, not timed. It gives none
- [x] [Spec] SPEC §9 had neither the shorter gap between the steps of a drawing nor where labels go
- [x] [Standards] `link` had a second form without the place for the words, used only by two tests. It is gone

### Not fixing

- **`growsQuicker` and `slidesWords` stay off.** Only the real app can prove them, and that needs the owner's screen
