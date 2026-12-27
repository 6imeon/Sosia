# Explaining as it draws

The owner's site says: "It opens Excalidraw and adds one shape at a time as it talks. Ask for a change and it moves that one shape." Asked
whether that was true, the answer was: not quite. This is what was missing, and what was measured on 27 December 2026.

## 1. What Sosia did before

| The site's words | Before |
|---|---|
| Opens Excalidraw | Only when asked for it by name. Otherwise it drew on the screen |
| One shape at a time | Meant to. In the owner's drawings each piece went on in one paste (§3) |
| As it talks | No. The model was told to say nothing after it draws, and words between two tools are dropped (plan 12) |
| Moves that one shape | Yes, but a shape's word stayed behind |

## 2. How the model really sends pieces

Plan 98 took it that all the pieces come in one reply. The owner's drawings that day, with Claude Code, say otherwise: nearly every reply had one
piece, and waited for it to be drawn. From `timings.jsonl`, 15 such replies:

| | Time |
|---|---|
| First line, from the end of the question | 3.8 to 6.1 s (15 to 23 s before plan 98) |
| From one piece to the next | 3.5 to 6.8 s, most about 5 |
| Of that, the model: reading the result and writing the next | 2.5 to 7.3 s, middle 4.4 |
| Of that, drawing, and the gate | about 1.3 s |

A short sentence lasts 3 to 5 s. So a voice that waits its turn with the drawing is silent for some 2 s after every sentence.

## 3. Why a piece went on in one paste

Every piece took 0.92 to 0.94 s, which is one paste, whatever it held. Sosia pastes a piece whole when it can't read the canvas's zoom. The page's button
does say "Zoom: 100%", but a look at a window stops at 200 lines, and a browser with many tabs and bookmarks can fill those first. That is the likely
cause; it wasn't seen on the owner's own screen. A longer look of Sosia's own (800 lines, about 50 ms) now follows, and the log says whether it found it.

## 4. Three ways to keep the voice and the drawing together

Sosia's own voice, conversation and tools, in real time, with six sentences about the tides. The model is played by a clock: a piece every 4.4 s as
measured, or every 3.2 s as a shorter piece may take. A part takes 0.925 s, as in the logs. `ExplainingBench` runs it.

| Way | Drawing and sentence apart, at most | Silence, 4.4 s a piece | Silence, 3.2 s a piece | Over after |
|---|---|---|---|---|
| Each at its own pace | 0.17 s | 12.7 s | 6.4 s | 41.4 s, 34.2 s |
| In step; the model waits for each piece | 0.21 s | 12.8 s | 6.8 s | 41.7 s, 34.7 s |
| **In step; the model writes the next meanwhile** | **0.21 s** | **3.0 s** | **none** | **32.8 s, 29.2 s** |

"Silence" counts pauses over 0.6 s between the first word and the last. The first way only keeps together because this model is slow; when pieces
come faster than they can be said, the drawing runs ahead of the words.

Not measured: a real model writing the sentences. The clock stands in for it.

## 5. In the real Excalidraw (Chrome without a window)

- A shape and its word pasted with one group id are picked up and moved as one, and everything else stays.
- A word placed by its left edge sat 6 points off, as Excalidraw measures it itself. Placed by its middle, it is exact.
- Page Down moves the canvas on by its own height, so there is clear room without touching what is drawn.
- With nothing cached, the page can be drawn in after 5 to 6 s. The zoom button is there once it can.
