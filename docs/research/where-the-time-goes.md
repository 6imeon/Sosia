# Research: where the time goes

**Date:** 2026-12-31
**Asked for:** Sosia should be efficient everywhere, measured before and after, "without quality degrading".
**Status:** measured on the owner's Mac while other work ran on it, so times are a little long. The prompts were
compared with a real model on the owner's Claude plan, with their yes, and with every tool answered by made-up words.

It adds to `latency.md` (what a turn waits for) and plan 100 (memory, tokens and waits).

## Prompt

What every conversation carries before its first word. Letters are counted by a test; tokens are the CLI's own figure, with a small
made-up window in the note.

| Part | Before | After | Saved |
|---|---|---|---|
| The standing prompt (`system.md`) | 36,145 letters | 20,575 | 43% |
| The tools' descriptions | 78,264 letters | 67,624 | 14% |
| The first round of a conversation | 44,292 tokens | 35,876 | 8,416, or 19% |

- It isn't quicker to answer: the first token came after 1.26 s with either, as `latency.md` found before. What it saves is room in the
  conversation, part of a plan's limit or of an API bill, and the first turn after the cache has gone.
- What was cut comes back when it is used, once in a conversation: about 300 to 3,000 letters for each kind of thing.
  A conversation that used every one of them would carry about 20,000 letters more, and so save little. Most use none, or one or two.
- `present` (3,000 letters), `note` (2,300) and `review` (1,700) are the longest.

How it works, and how the two were scored, is in `docs/plan/123-shorter-prompt.md`.

## Replies

From the last word to the first sound, without the model.

| Step | Now | Found |
|---|---|---|
| Speech is taken to have stopped | 192 ms of quiet | Ported (SPEC §6.1): left alone |
| Words, and whether they have finished | 115 ms and 31 ms on a busy Mac; the words are begun early, 64 ms into the pause | See below |
| The turn's look at the screen | about 47 ms | Left alone; the reasons are in plan 123 |
| The voice's first piece | 13–14 ms | **About 40 ms after 10 s of quiet**, which is most replies |

**Asking Smart Turn early.** Over 37 pauses in 25 recorded clips, its answer 64 ms into the pause was compared with its answer at 192 ms.
The words were the same in 33. The decision was the same in only 34: twice it would have ended a turn that goes on now, and once the other
way. So it isn't built: about 15 ms isn't worth cutting somebody off.

**Waking the voice.** The Neural Engine rests after some seconds. One short piece, made and thrown away when the owner's words go to the
model, has it quick again by the time there is something to say.

| First piece of speech | Median |
|---|---|
| Straight after another | 13 ms |
| After 2 s of quiet | 14 ms |
| After 10 s of quiet | 40 ms |
| After 10 s of quiet, woken a second before | 19 ms |

The last two are 12 of each, one after the other. When the Mac was very busy there was no gain: it was awake already.

**Listening to a quiet room.** While Sosia is awake the voice detector (Silero) ran for each 32 ms, though speech also has to be loud
enough to count. Now it runs only when it is.

| 60 s of a quiet room, processor time | Before | After |
|---|---|---|
| Very quiet (noise at 0.0005 of full level) | 232 ms | 49 and 69 ms |
| With a loud hiss (0.01), which passes for loud enough | 215 ms | 218 and 232 ms: no gain |

The windows it didn't hear are kept, 5 s at most, and it hears them first when somebody speaks, so its answers are the same to the last bit.
25 recorded clips, each at three loudnesses with quiet before and after, gave the same 997 events both ways: the same times, words and
decisions.

## Looking

What a step waits for once it is done: the screen to settle, then the look and its picture. Built in plan 121,
`docs/plan/121-quicker-looks.md`. The pictures were made up, or were of a test window with everything else left out.

| Part | Before | After | n each |
|---|---|---|---|
| A new picture of the screen | 90 ms | 49 ms | 40 |
| A picture of one app (a background task, a presentation) | 77 ms | 36 ms | 40 |
| Which screen that app is on | 21 ms | 10 ms | 30, 40 |
| Waiting for the screen to settle, by kind of change | 254–499 ms | 223–482 ms: 16 to 31 less | 23–47, 25–39 |
| Finding a whiteboard's 24 labels, on a busy Mac | 472 ms | 295 ms | 384 |

**Listing the windows costs more than the picture.** macOS lists every app and window for a new filter. A filter goes by app, so the
last one still holds when windows open, close or move. It is made again when the display, or the apps to leave out, change.

**Seeing a change sooner.** At 15 frames a second a change is seen up to 67 ms late. The stream runs at 60 only while a step is
waited for. The rule for "still" is the same: shorter gaps gave wrong pictures. With a video playing, 60 all the time would cost about
16% of a processor core more.

**Reading labels.** Vision has two readers. The older one, without its dictionary, takes about half the time.

| 384 whiteboards, 9,216 labels, in Excalidraw's, tldraw's and draw.io's own typefaces | Found |
|---|---|
| Today's reader | 9,173 |
| The older one alone | 9,166, but 9 to 10 fewer of 576 on a small, zoomed-out board in Excalidraw's typefaces |
| **The older one, and today's when a label is missing** (built) | **9,202** |

No label was taken for another in any of them. Both readers read English, German, French, Spanish, Polish, Russian and Bulgarian labels
alike (32 of 32 found in each), and neither reads Japanese as Sosia asks them to.

**A smaller JPEG reads worse.** On ordinary pages 0.5 read as well as 0.75. On small text in eight pairs of colours it didn't, so the
quality stays at 0.75.

| Quality | Size | Words read, big screen (13,440) | Words read, laptop (6,144) | Photos: likeness, worst hundredth |
|---|---|---|---|---|
| 0.75 (kept) | 366 KB | 47.7% | 88.9% | 0.939 |
| 0.6 | 272 KB | 43.9% | 88.2% | 0.894 |
| 0.5 | 217 KB | 39.5% | 86.7% | 0.849 |

**Next: only the part that changed.** Most of a picture's cost is the model reading it. Whether a model clicks as well from a part has to be
tried with a real one, so it isn't built.

| What changed | Tokens now | Tokens for the part |
|---|---|---|
| A typed line | 1,960 | 76 |
| A menu | 1,960 | 168 |
| A dialog | 1,960 | 308 |
| A scrolled column | 1,960 | 1,071 |
| A new page | 1,960 | More than now: send the whole |

## Drawing

From plan 122, `docs/plan/122-labels-that-line-up.md`.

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
