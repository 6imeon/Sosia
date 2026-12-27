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
| A scroll of 10 notches | about 245 ms | about 135 ms | Worked out |

**Left out: the turn's look beginning as speech stops.** It was to overlap Smart Turn's 50 ms. With that at 14, it would save as little, and
the model could be given an older screen.

**What the memory costs.** The packed copy takes 1.2 GB of disk, in `Models/packed`, left out of backups. It is made at the first launch, which
takes a second longer and as much memory as before; the saving comes from the second. With under 5 GB to spare it isn't made. It must
answer a fixed second of noise as the model itself does, to the last bit, at every launch; otherwise it goes, and the model loads as before. A
new model, runtime or processor makes a new one.

## Checklist

### A. Quick
- [x] The log says what hearing the end of a turn took (`wordsMs`, `decisionMs`, `sureness`), and once, how big the microphone's pieces are
- [x] Smart Turn on four threads, and the silence before a short turn worked out once: 52 to 14 ms
- [x] Scrolling with half the events. The same distance; the time is worked out, not measured, as this needs a real app
- [x] The release stripped of symbols, with a copy kept for crash reports
- [x] The edge strips let go when the sleep fade ends
- [x] Everyday builds file by file
- [ ] If the microphone comes in pieces of 100 ms: smaller ones

### B. Hands
- [ ] Text over about 200 characters pasted, but typed in terminals and when the clipboard holds a secret
- [ ] The last paste's hold runs while the screen is looked at
- [ ] A diagram's boxes go on once the app has read each, and the clipboard comes back once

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
