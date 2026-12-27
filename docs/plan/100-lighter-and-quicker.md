# Plan 100: Lighter and quicker (0.1.5)

The numbers and the reasons are in `docs/research/lighter-and-quicker.md`. Each item has a measurement before and after. One that isn't
measurably better, or makes anything worse, comes out again, and the plan says so.

## Order

What is certain and small first. What changes the model's view of the screen comes last, behind the scorecard.

| Stage | What | Kept if |
|---|---|---|
| A. Quick | Smart Turn's threads, scrolling, stripping, edge strips, the build | The same answers and places, and quicker |
| B. Hands | Long text pasted, the clipboard's hold not waited for | Exact text and the owner's clipboard back, every time |
| C. Memory | Parakeet's packed weights mapped | The same words on every clip, within 3 ms |
| D. Tokens | One line for the steps inside a reply, looks that can say "the same", shorter tool descriptions | The scorecard passes as often as before |
| E. Long talks | A fresh start with a recap, while it is quiet | Tasks that look back 10 turns pass as before |

## Measured

| What | Before | After | Quality |
|---|---|---|---|
| Smart Turn, 108 turns from 27 clips | 52 ms | 14 ms | Every answer the same to the last bit |
| A whole 8 s turn | 50 ms | 24 ms | The same |
| The app on disk | 113 MB | 88 MB | Signed and checked; not yet run by the owner |
| The download | 61.1 MB | 58.4 MB | |
| A build after one edit | 60 s | 7 s | Only for working on Sosia. Releases are built as before |
| Asleep, the edge light's surfaces | about 29 MB | none | A wake that makes them again takes 11–20 ms |
| The speech models in memory, 81 clips | 1,033 MB | 185 MB | The same words; 63 ms a clip, both ways |
| The whole app, on the owner's Mac, just opened | about 1.1 GB | 564 MB | Activity Monitor; graphics are about 155 MB of it |
| Getting them ready | 1.5 s | 1.7 s; 2.3 s when the Mac has just started | In the background, at launch |
| A part of a picture in Excalidraw | 0.93 s | about 0.25 s | Worked out. 20 parts landed in place on a computer slowed 1, 4 and 8 times |
| A piece of three parts | One paste | Part by part | The owner's 189 pieces had all been one paste (below) |
| 1,000 letters | about 7 s | under half a second | Worked out. Read back from the field |
| Silence in a story, 20 parts, a piece every 4.2 s | 2.7 s | 2.6 s | The model's writing sets it, not the drawing |
| A scroll of 10 notches | about 245 ms | about 135 ms | Worked out |

**Left out: the turn's look beginning as speech stops.** It was to overlap Smart Turn's 50 ms. With that at 14, it would save as little, and
the model could be given an older screen.

**What the memory costs.** The packed copy takes 1.2 GB of disk, in `Models/packed`, left out of backups. It is made at the first launch, which
takes a second longer and as much memory as before; the saving comes from the second. With under 5 GB to spare it isn't made. It must
answer a fixed second of noise as the model itself does, to the last bit, at every launch; otherwise it goes, and the model loads as before. A
new model, runtime or processor makes a new one.

**Why pieces went on whole.** Sosia pastes a piece in one go when it can't read the canvas's zoom, and all 189 pieces in the owner's log
were single pastes. Plan 99's longer look had the same 0.4 s limit as the first, so a browser with a lot in it could use that up too. That is
the likely cause; it wasn't seen on the owner's screen. Now Sosia looks for that one button, from the end of the page, then reads it off
the picture. The log says which way worked.

**Where a story's wait is.** Its first word came 11 to 14 s after the owner's, once 36 s. The model begins in 1 s: the rest is it thinking before
it says anything. After that the voice sets the pace.

So Sosia is told to say the first line at once, before it plans, for stories too. Tried on the owner's plan with Claude Opus 5.6 at low effort, each
turn stopped at its first drawing:

| Asked for | First word: before | First word: now | First drawing: before | First drawing: now |
|---|---|---|---|---|
| Goldilocks, one minute | 25.2 s, 1.3 s | 1.4 s, 1.2 s | 27.9 s, 4.7 s | 4.6 s, 4.3 s |
| The Three Little Pigs | 25.1 s | 1.1 s | 32.4 s | 8.1 s |
| Little Red Riding Hood, two minutes | cut off by the test's time limit | 1.2 s | – | 5.9 s |
| The tortoise and the hare, 30 seconds | 1.1 s | 1.1 s | 5.0 s | 4.0 s |
| How a volcano erupts | 1.1 s | 1.1 s | 4.6 s | 4.5 s |

Few runs, but the long wait came only with the old words. Whole stories weren't heard to the end: that is the owner's try.

**A diagram's arrows.** The owner saw them beside their boxes. Three older faults, not this plan's: the research says which. Six boxes over six
calls: 5 of 6 arrows right before, 6 of 6 now.

## Checklist

### A. Quick
- [x] The log says what hearing the end of a turn took (`wordsMs`, `decisionMs`, `sureness`), and once, how big the microphone's pieces are
- [x] Smart Turn on four threads, and the silence before a short turn worked out once: 52 to 14 ms
- [x] Scrolling with half the events. The same distance; the time is worked out, not measured, as this needs a real app
- [x] The release stripped of symbols, with a copy kept for crash reports
- [x] The edge strips let go when the sleep fade ends
- [x] Everyday builds file by file
- [ ] The microphone comes in pieces of up to 4,800 samples (the owner's log, 27 December), about 100 ms: smaller ones

### B. Hands
- [x] Text over 200 characters pasted and read back, but typed in terminals, when the clipboard holds a secret, and when the field took nothing
- [x] A diagram's boxes go on once the app has read each, and the clipboard comes back once
- [x] The canvas's zoom found in a full browser, so a picture grows part by part
- [x] A diagram's arrows: the screen's scale read right, arrows from edge to edge, no new box under the side panel
- [x] A diagram at any zoom: sized for it, found again after it changes; and a scroll no longer keeps a shortcut's ⌘
- [x] "Stop" said once is enough: one word cuts in, a quick one too, and "stop the story" or "Sosia, stop" is a stop. Asked for by the owner
- [x] A story's first words sooner: what the model is told, tried on the owner's plan with their yes
- Dropped: the last paste's hold while the screen is looked at. The hold is now about 0.13 s

### C. Memory
- [x] Parakeet's packed weights made once on each Mac, mapped, with today's way if anything fails
- [x] A wake brings back what left memory in a long quiet, before the first words
- [x] The whole app's memory compared with 0.1.4
- [ ] The first words after an hour's rest compared with 0.1.4 (`wordsMs` in the log says)

### D. Tokens
- [ ] A step with another after it in the same reply gets one line; the last, a failed one and an asked-for look stay whole
- [ ] Elements keep their numbers between looks, so an unchanged window is one line
- [ ] Only then, and only if over 60% of lines repeat: what changed, in place of the whole
- [ ] `doing`, `because` and `routine` described once
- [ ] The scorecard before and after (the owner's yes first: it uses their plan)

### E. Long talks
- [ ] Past about 100k tokens, when it is quiet, a fresh brain with a fuller recap takes over
- [ ] A scorecard task that looks back 10 turns

### Asked of the owner
- [ ] Why words after a tool come all at once with Claude Code: 50 short turns on their plan
- [ ] Tried by the owner
