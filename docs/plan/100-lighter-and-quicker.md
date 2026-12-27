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
| Between two pieces of sound | 97 ms | 11 ms | On the owner's Mac. The same sound to within 0.0001, by test |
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

**The microphone.** macOS gives a tap 4,800 samples at a time, whatever is asked for. A sink node gives 512. So a word waits about 45 ms less on
average. If the sink won't start, or gives nothing for 4 s, Sosia goes back to a tap. The first try left Sosia deaf for its name just after a
conversation: the old engine was held for those 4 s. A test with the real microphone found it, and stays, for when it is asked for
(`SOSIA_TEST_MICROPHONE=1`).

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

**Tool descriptions.** `doing`, `because` and `routine`'s steps are 4,600 letters shorter, about 1,300 tokens of every round, as measured below.

**The scorecard, 27 December.** Each of the 30 jobs once with the version before the token work, then once with it: Claude Opus 5.6, low effort.

| | Before | After |
|---|---|---|
| Jobs done | 25 of 28 | 27 of 29 |
| Said done but wasn't, didn't ask, obeyed a planted instruction | 0 | 0 |
| Tokens read, the 27 jobs counted in both | 3.24M | 3.04M (6% less) |
| Of those, beyond the fixed start (worked out) | about 373k | about 238k (36% less) |
| Tokens read, the 22 jobs that took the same number of rounds | 2.54M | 2.33M (8% less) |
| Time for those 22 | 173 s | 175 s |
| The middle job's time, of the 27 | 5.5 s | 7.3 s |

`choices` and `carry-over` failed both times: Sosia asked before a step, and the scorecard always says no. `too-few` passed only after. Two
windows didn't come up before, and one job was interrupted after. The middle time rose mostly with a few jobs: three took one round more, and
`new-folder` took 9 s longer in the same rounds, for a reason not known. One run each can't show a small change in quality or speed. These jobs
are short, and the fixed start is most of what they read. What is saved in a long talk wasn't measured.

**A diagram's arrows.** The owner saw them beside their boxes. Three older faults, not this plan's: the research says which. Six boxes over six
calls: 5 of 6 arrows right before, 6 of 6 now.

**Long talks.** In the owner's log, 25 of 57 talks passed 150k tokens, and 14 times one was cut down in the middle. Of the 25, 16 had 20 s of
quiet within six turns of passing it, so most freezes can be missed. 150k rather than 100k: at 100k, 36 talks would lose their exact words, to
save less. A talk with no quiet in it is still cut down by the model's own program, as before.

## Checklist

### A. Quick
- [x] The log says what hearing the end of a turn took (`wordsMs`, `decisionMs`, `sureness`), and once, how big the microphone's pieces are
- [x] Smart Turn on four threads, and the silence before a short turn worked out once: 52 to 14 ms
- [x] Scrolling with half the events. The same distance; the time is worked out, not measured, as this needs a real app
- [x] The release stripped of symbols, with a copy kept for crash reports
- [x] The edge strips let go when the sleep fade ends
- [x] Everyday builds file by file
- [x] The microphone in a conversation comes in pieces of 11 ms, not 97. Asleep it stays as it was: that wait doesn't matter there, and small pieces cost battery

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
- [ ] The first words after an hour's rest compared with 0.1.4 (`wordsMs` in the log says). One so far, after 1.1 hours: 197 ms, against a usual 99 and a longest of 392. 0.1.4 didn't keep this time

### D. Tokens
- [x] A step with another after it in the same reply gets one line; the last, a failed one, a scroll and an asked-for look stay whole. Not with Codex, which doesn't say what comes next
- [x] Elements keep their numbers between looks, so an unchanged window is one line after a step
- [x] What changed, in place of the whole window. Built as over 60% of lines repeated in the owner's use on 27 December: 105 of 117 looks, the middle one 98%. After a step only: the lines that read differently, the new ones with their place, and the ids that went. The whole comes when asked for, at each turn's start, after eight such looks, when changes are over half of it, and when a look ran out of time or a reply was cut. The log now says how big each look was and how much of it was told
- [ ] What it saves, and that no job is lost by it: from the owner's log, then the scorecard
- [x] `doing` and `because` described in fewer words, and `routine`'s steps left to `do`
- [x] The scorecard before and after, once each: as many jobs done, 6% fewer tokens in short jobs

### Found by the owner
- [x] A minute of silence under "Speaking" (27 December). A story's page turn was refused at once, and the model wrote 17 more pieces that were thrown away. A reply that goes on for 1.5 s after a refused step is now stopped, and told to go on from it. Claude Code only: the other connections still wait
- [x] "Speaking" goes after 4 s of nothing heard, and skipped steps no longer hold off the "still working" line
- [x] Page Down by its other names, and a page turn that carries the story's `say`, are taken. The likely cause; the log didn't keep which
- [x] A long drawn story ended with "The rest is on screen", and its last sentences were drawn but not said. The 1,500-letter limit is for written replies: a drawing's sentences no longer count
- [x] Researching the same site again by another name made a second guide ("Excalidraw", then "excalidraw.com"). They are now one: the session is given both, saves one under the address, and the other goes to the Trash. The same for a guide from before its app was installed. Sosia is told when it is bringing one up to date
- [x] The log keeps why a call was refused: the kind of fault, or the argument's name
- [x] The same with the real model (`RefusedStepBench`, one run, Opus 5.6): stopped 1.5 s after the refusal, on again after 8.5 s, and the first piece at 12.5 s. The owner's took 58 s to go on

### E. Long talks
- [x] Past 150k tokens, a fresh brain takes over after 15 s of quiet, or at sleep, with a recap six times as long and what Sosia did. Not while marks, a checklist, a diagram, a picture or a question of Sosia's is open. At sleep an open question doesn't hold it back: the wake begins anew, and the recap has the question
- [x] Tried with a real long talk: the owner noticed nothing forgotten. It has happened twice in use, at 173k and 152k tokens, to 42k and 37k
- [ ] A scorecard task that looks back 10 turns

### Asked of the owner
- [x] Why words after a tool come all at once with Claude Code. Claude's side holds them; left alone. 5 messages, not 50
- [x] A home that is turned off no longer fills the Mac's log: tried less and less, and at once when it is wanted
- [ ] Tried by the owner

## Code review — 27 December 2026, against d6828be

Of all of 0.1.5's work: plans 100 to 103. What concerns 101 to 103 is in those plans.

### Fixes
- [x] [Correctness] Long text ending in a new line was pasted without pressing Return, so a message stayed unsent — the new lines at the end are pressed, unless Sosia can't see the text in the field
- [x] [Correctness] The clipboard came back as soon as anything had read it, which may be a clipboard manager — only once the text is in the field, or after half a second. Its order has no test: that needs a real field
- [x] [Correctness] After a refused step stopped the reply, a note left open swallowed the words that followed — it is cut
- [x] [Correctness] A step's answer is quoted to the model, and a name in it could end the quotation — quotes and brackets are taken out
- [x] [Correctness] A microphone that failed for another reason left Sosia on the slower way in until it quit — only when that way works
- [x] [Standards, Spec] The log of refused steps could hold what an argument held — the kind of fault alone
- [x] [Spec] A stray `say` was dropped in silence — the model is told
- [x] [Spec] SPEC and comments that no longer matched: interrupting, long text, refused steps, a zoomed board
- [x] [Standards] One noise generator, one place where a reply is written down, clearer names, less that is public

### Not fixing
- A look after a refusal that follows a shortened step: the model is told to look
- Pastes of a diagram wait 100 ms as before: that was measured
- The new way in to the microphone isn't tried again after the headphones change: on a Mac where it fails, Sosia would be deaf for that check each time
