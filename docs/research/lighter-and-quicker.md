# Research: lighter and quicker, the whole app

**Date:** 27 December 2026. **Asked for:** "make the app more efficient, faster, snappier … use benchmarks to test new ideas, try get a 20x
faster, simpler, more token efficient, all without degrading quality".

Five reviewers read the app, one area each: tokens, talking, acting, the machine, and simplicity. They used the owner's timing logs (numbers
only) and small benchmarks of their own. No model was called. Gains marked "estimate" have no before and after yet.

## Is 20x there?

No. The model's own start is about 0.9 s of a first word that comes at 1.1 s when no tool runs. Steps, with the waits after them, are 16% of
turn time. These are what can be had:

| What | Now | Can be | Known how |
|---|---|---|---|
| Memory | 1.0–1.17 GB | 0.2–0.35 GB | Estimate; its biggest part measured alone, 988 to 140 MB |
| Tokens read | 110k a round (median) | about half | Estimate, by replaying the log |
| Long freezes | 20–29 s, 13 in 522 turns | none | Seen in the log; the cause is inferred |
| Typing 3,663 characters | 25.8 s | about 0.6 s | Estimate |
| A diagram of about 20 parts | 18 s | 12–13 s | Estimate |
| Last word to sent, on every spoken turn | about 340 ms | about 245 ms | Part measured, part simulated |
| App on disk | 113 MB | 87 MB | Measured |
| A build while working on Sosia | 83 s | about 40 s | Estimate |

## Where the tokens go

Input was 149.8M tokens in 1,120 rounds: 142.1M from the cache, 7.76M new. By cost, new ones are 49%, cached 45%, answers 6%.

| Part | Size |
|---|---|
| The fixed start: 46 tools and the prompt | 34.7k tokens |
| Each turn's start, mostly the window in front | 5.5k (median) |
| A step's result | 5.6k with a picture, 3.3k without |

1. **A reply with several steps gets a whole look after each.** The model only reads them at the end. 216 such rounds added 2.57M tokens.
2. **"Same screen as before" can never be said.** The elements' numbers always go up and the header has the time taken, so no two looks match.
3. **Long talks freeze.** At 306–366k tokens the history is shrunk while the owner waits.
4. **Turns the owner talks over leave their look behind.** 136 of 500.
5. **`doing` is described 46 times and `because` 21**: about 2k tokens. `routine` has a second copy of `do`'s steps: 430.

How each is met:

- **1.** Claude Code names each call as the model starts to write it, so a step waits up to 0.4 s to learn whether another comes. The other
  connections have the whole reply first. Codex doesn't say, so every step there keeps its look. Sosia still looks after each step, for the
  safety rules; it only doesn't send it.
- **2.** A control has the same number for as long as it is there: the same element, role and label. A list's row that is used again for something
  else gets a new one. The time taken is out of the header.
- **3.** Sosia starts the talk afresh itself, before that, while it is quiet. The new session is ready before the old one goes, and words that come
  meanwhile are answered by the old one. The recap has no labels from the screen, as it is told in Sosia's voice.
- A look counts as seen only if the model got it. After a cut reply the next look is whole.

## Where the time goes

| What | Why |
|---|---|
| Smart Turn, 44–55 ms | One thread. With four, 12–28 ms, and the same answers (two reviewers) |
| The turn's look, 47 ms | Begins after Smart Turn, though it could begin as speech stops |
| The microphone | Pieces of up to 4,800 samples, about 100 ms (the owner's log). The size asked for is only a hint to macOS. A sink node gives 11 ms |
| The words after a tool come all at once | 216 of 219 rounds with Claude Code. Claude's side holds them until they are whole (below) |
| Typing, 7 ms a character | A 6 ms sleep each |
| A box in a diagram, 0.9 s | 0.5 s is the clipboard being held |
| A sketch by itself, 0.9 s | The same hold, waited for |
| A long scroll, 466 ms | Twice as many events as it needs |

## How soon after a paste is it safe to go on?

macOS can hand text over only when it is asked for, which tells Sosia that a paste has been read. Between two programs the signal came with the read,
and never before it. A clipboard manager can also ask, so Sosia counts only what comes after ⌘V, and waits a little more.

How much more was measured in the real Excalidraw, in a Chrome without a window. 20 parts of a story were pasted, and the pointer moved on after
each wait. "Slowed" is Chrome's own setting for a slower processor.

| Wait | Out of place: as it is | Slowed 4 times | Slowed 8 times |
|---|---|---|---|
| 400 ms | 0 | 0 | 0 |
| 150 ms | 0 | 0 | 0 |
| 80 ms | 0 | 0 | 0 |
| 40 ms | 0 | 1 | 0 |

Sosia waits 100 ms, then its usual gaps. When nothing says the text was read, it waits 500 ms, as before.

## Why a diagram's arrows went wrong

The owner saw arrows beside their boxes. All three faults are older than the quicker pasting. They were found in the real Excalidraw.

| Fault | What happened | Now |
|---|---|---|
| Scale | macOS doesn't enlarge a capture unless told to. On a screen with one pixel a point, Sosia's picture sat in a corner of its frame. A square at (450, 170) was read at (368, 138) | Told to: (450, 170) |
| Where an arrow is let go | Middle to middle, Excalidraw now leaves the arrow over the words. Up to 14 points outside the edge at 100% it joins with a neat gap; further out it doesn't join | From edge to edge, by the box's shape and the zoom |
| The side panel | It covers about 210 points on the left of a wide window while a box is chosen. A drag begun there is lost | In a wide window, no new box goes there |

Six boxes drawn over six calls: 5 of 6 arrows were right before, and all 6 join at both ends now.

The owner's next try went wrong another way: 12 boxes squashed together, then the same 12 as specks far apart. Two more old faults:

| Fault | What happened | Now |
|---|---|---|
| A scroll after a shortcut | Sosia pressed ⌘0, then scrolled. The scroll still carried the ⌘, and ⌘ with a scroll is a zoom: 14 notches take Excalidraw from 100% to 10% | A scroll carries no keys |
| Zoom | A diagram's boxes were always drawn at the size for 100%, though placed by what is on screen. Zoomed in they overlap; zoomed out they are specks | Boxes, words and lines are sized for the zoom, and boxes drawn before are looked for again after a zoom |

The owner's 12 boxes and 11 arrows, drawn again in the real Excalidraw at 10%, 50%, 100% and 270%: no overlaps, and every arrow joined at both ends.
At 10% the arrows' points are too small to see: Excalidraw doesn't let their size be set. draw.io is sized the same way, checked only by unit tests.

## Why "stop" had to be said more than once

The owner had to repeat it over a story. Two rules did it. Over its own voice Sosia took no notice of fewer than two words, or of less than
0.4 s, as Spark does for coughs: "stop" is one short word. And "stop the story" or "Sosia, stop" wasn't a stop: it went to the model as a remark.

Stops spoken by six of macOS's voices were played to the real listener while Sosia "spoke": "Stop", "Sosia, stop", "Stop the story", "Can you
stop?". "Leak" is how much of a story also reached the microphone, beside the voice's own level.

| Leak | "Stop" alone, before | All four, now |
|---|---|---|
| None | 0 of 6: one word is never enough | 23 of 24 |
| 1% | not measured | 24 of 24 |
| 3%, clear and without a pause | not measured | 11 of 24 |

At 3% the speech is still cut, but the words are mixed with the story's, so the model decides what comes next. macOS's echo canceller should leave
less than that; it wasn't measured on the owner's Mac. "Okay" and "mm" still don't stop it.

## Why words after a tool come all at once

Five short messages on the owner's plan, three with Opus 5.6 and two with Sonnet 5.6. Words before a tool come as they are written. Words after a
tool's result come in one lump, once they are all written, with either model. So it isn't Sosia, or the choice of model.

In the owner's log those answers are 29 tokens (median, 370 rounds), so the wait it adds is a few tenths of a second. Left alone.

## A minute of silence in a story

The owner's log: the story's first step ended 6 ms after it began, refused. The model wrote on for 58 s, 17 more calls, all skipped as calls after a
failed one are. Then it saw the answer, and the same key worked. The clock for "still working" started again at each skipped call, and
"Speaking" stayed, as nothing had ended it.

## A home that is turned off

Sosia tried Home Assistant again every 60 s for ever. Each try makes macOS write about 22 lines of its own to the log: roughly 1,200 an hour.
Sosia can't silence those, so it tries less: after 1, 3, 10, 30 and 60 s, then 5 and 15 minutes. That is about 80 lines an hour, worked out and not
measured. It tries at once when the owner asks about their home and when Sosia wakes. A home turned on again while nobody asks may take up to 15 minutes to
be noticed.

## Where the memory goes

Parakeet's encoder is 960–990 MB: its weights are packed again on the heap at each launch. ONNX Runtime can save them packed, and map the
file. The screen's edge strips keep 29 MB while Sosia sleeps. Idle, Sosia uses no processor.

## Left alone, and why

- **The waits in SPEC §6**, and the time a screen takes to go still (60 and 150 ms): they are the quality.
- **The window in the turn's note.** It saves a look of 1.1–1.4 s.
- **Old looks in the history.** Dropping them each turn breaks the cache, and costs more.
- **The picture with a look.** 250 of 254 clicks were by coordinate.
- **Unloading speech while asleep.** A slower first word, for less than mapping it saves.
- **Splitting the long files.** They hardly repeat themselves: exact copies come to 306 lines of 81,600.
