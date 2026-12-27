# Plan 99: It explains as it draws

The owner asked if the site's "Draws while it explains" was possible. It was half true. "do it dont change wording. and benchmark it". The
measurements are in `docs/research/explaining-as-it-draws.md`.

## What it does

"Draw me how tides work." Sosia sums it up in a sentence, opens Excalidraw if no whiteboard is in front, and draws a few pieces, each as its sentence is
heard. "Move the Moon up": only the Moon moves, with its word.

- `sketch` and `diagram` take `say`, a short sentence. Sosia says it after what it is saying, and draws as it begins to be heard.
- A piece that another follows is answered at once, and drawn while the model writes the next. What goes wrong with it is the next call's answer.
- Parts take `group`: neighbours of one group go on together and move together.
- After opening a whiteboard, `sketch` waits for the page itself. If it doesn't come in 12 seconds, the picture goes on the screen.
- In an Excalidraw with a drawing where the picture would go, Sosia pages down to clear canvas first. It never deletes the owner's drawing.

## Decisions

| Question | Decision | Why |
|---|---|---|
| Words between tools, or words in the call | In the call | Words between tools are dropped, and nothing ties them to a shape. This works with every maker |
| What waits for what | The drawing for its sentence, the sentence for the one before | The voice sets the pace |
| Answer the model before the piece is drawn | Yes, one piece ahead | Silence went from 12.8 s to 3.0 s |
| The owner speaks meanwhile | The voice stops, and pieces not yet drawn wait for the answer | Else they would hear the rest first |
| Replies on screen | Each sentence is shown, for as long as it takes to read | Nothing is heard to keep time by |
| Which drawings are explained | "How does it work" ones. "Draw a rabbit" stays silent | The owner likes few words |

Every piece still goes through the gate, Stop, the pause on the owner's input and the screen limit by itself, as before.

## Checklist

- [x] The voice tells when a sentence begins to be heard
- [x] `say`, for `sketch` and `diagram`
- [x] Pieces drawn while the model writes the next
- [x] The owner's words, Stop and a new turn, each with a test
- [x] `group`, in Excalidraw and on the screen
- [x] Excalidraw opened, waited for, and clear canvas found
- [x] The zoom read by a longer look
- [x] What the model is told
- [x] The benchmark
- [x] Looked at in the real Excalidraw: the tides, then the Moon moved
- [ ] Tried by the owner: "Draw me how tides work", then "move the Moon up"

## Code review — 27 December 2026, against f6e2429

### Fixes
- [x] [Correctness] Where a piece goes was judged before its sentence, and acted on after it. Now the sentence comes first, then the look
- [x] [Correctness] A piece could wait for ever for a sentence, or for the owner to finish. Now 30 and 20 seconds at most
- [x] [Correctness] A reply that was cut or failed left its last piece being drawn. Now the piece stops with it
- [x] [Correctness] Only the first piece's place was checked for clear canvas. Now the whole picture's is, and Sosia says when no page had room
- [x] [Correctness] Words the owner said while the first piece got ready were missed. Now the next piece waits for the answer
- [x] [Correctness] After a piece that failed, another tool's call still ran. Now it doesn't, as with any call after one that failed
- [x] [Correctness] A whiteboard still loading was drawn in. Now the picture goes on the screen
- [x] [Correctness] A reply could end before its last piece was drawn. Now it waits
- [x] [Correctness] A cancelled piece could still mark the screen
- [x] [Spec] No test for a new turn, a page still loading, or clear canvas
- [x] [Spec] `say` was missing from `diagram` in SPEC.md
- [x] [Standards] A comment line too long

### Not fixing
- The model isn't told when a picture ends on `more` and that last piece fails: its reply is over by then
- A canvas the owner scrolls between pieces: as in plan 98
