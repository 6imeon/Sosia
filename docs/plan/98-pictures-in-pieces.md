# Plan 98: The first line sooner

The owner: "the drawings are very good but it seems like it takes a long time before the first stroke". It took 15 to 23 seconds. The
measurements are in `docs/research/drawing-curves.md` §6.

## What it does

`sketch` takes `piece`: first, more, last. The model sends the biggest shapes first and the rest in calls of about four parts, all in one reply.
Each is drawn while the next is written.

## Decisions

| Question | Decision | Why |
|---|---|---|
| Read a call half written, or send several | Several | Works with every maker, and each still passes the gate whole |
| Where later pieces go | Where the first went, with its name and box | The model says it once, and nothing drifts |
| Looking after each piece | Only after the last | A look costs half a second, and the next piece looks for itself |
| With an API key | A reply's leading `sketch` calls run as they arrive | Sosia's own loop used to wait for the whole reply |
| An API reply that breaks off after a piece | It isn't asked again | It would draw the piece twice |
| `together` in Excalidraw | Still one call | One group needs one paste |

## What turned out differently

- **A pale edge along the whiskers.** The halo that keeps dark lines readable on a dark screen fell on the earlier pieces. It is now cut away
  where one of them is filled.

## Checklist

- [x] `piece`, and later pieces that join the first
- [x] No look between pieces
- [x] The API brains start pieces while the reply arrives, with tests
- [x] The halo, looked at on light and dark
- [x] What the model is told
- [x] Tried by the owner: the first line in 3.8 to 6.1 seconds, by Sosia's own timings. But the model sends most pieces in a reply of their own, not all in
  one, so they came about 5 seconds apart. Plan 99 answers it before each is drawn

## Code review — 27 December 2026, against bfafea2

One reviewer took all three axes, as the change is small. Nothing gets past the gate, Stop, the fence or the "never" rules: each piece goes
through them by itself.

### Fixes
- [x] [Correctness] With an API key, Stop while a cut reply's piece was drawing left calls unanswered, and every later request would be refused
- [x] [Correctness] With an API key, pieces drawn before a Stop, a lost line or a refusal weren't in the conversation, so "carry on" would
  draw them again. The next turn says what ran
- [x] [Correctness] A later piece could go on another whiteboard, or on the screen, once the window had moved or the tab had changed. It is refused,
  and the model looks again
- [x] [Correctness] A picture whose first piece failed left its rest to join the one before. So did one moved, scaled or cleared. The rest is now refused
- [x] [Correctness] When another model took over part-way through a reply, its calls could run beside a piece still drawing. They wait
- [x] [Correctness] After a cut reply that the owner spoke over, no piece of the next one began early
- [x] [Correctness] A piece's end could be said twice, or never
- [x] [Correctness] A reply's calls were read again at every event once one had to wait
- [x] [Spec] "Fills and words were left out" was said only for the pencil's last piece
- [x] [Standards] A test printed, and had half a second to finish. Tests cover Stop during a piece and during a cut reply, and speaking over one

### Not fixing
- After "carry on", a whiteboard the owner scrolled looks the same to Sosia, as Excalidraw doesn't say where it is. Scrolling while Sosia draws
  pauses it, and the model looks at the end
- When another model takes over part-way, what the first one drew is not said to it. It is rare
