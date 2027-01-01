# Plan 118: why it stops at "Your turn"

**Date:** 2026-12-31
**Goal:** the owner found Sosia stopping in the middle of a job, with "Your turn" on the island and no sign of what for.
**Status:** part 1 built, and the first item of part 2, which the owner agreed to on 2026-12-31. Both reviewed. The second item
waits for them.

## Why

| Cause | What the owner sees |
|---|---|
| The words stay up after the wait is over, while Sosia is at work again | It looks stuck when it isn't |
| The model waits for the owner when the step is its own: "show me" taken for a lesson, or a step that failed | It is stuck |
| A wait that nothing comes of is begun again, with no limit | Stuck for minutes |
| A reply that ends in a question says "Your turn" too | Nothing says that an answer is wanted |
| A small movement of the mouse between two steps stops the job | "Paused", then often a question |

The first is certain from the code. Which of the others the owner met is not known: the logs keep no words.

## Part 1

- [x] The words go when the wait is over
- [x] The island says what the step is: "Your turn: click Allow access". It has room for 40 letters in all, and a longer step ends
  at a word with "…"
- [x] A reply that asks something says "Waiting for your answer"
- [x] The model is told what a wait is for, and what it isn't
- [x] No third wait in a row when nothing came of two
- [x] "Go faster" ends a wait, as any words do
- [x] A password field that holds the keyboard is named, rather than the step being handed over
- [ ] The new words tried with a real model
- [ ] Tried by the owner

## Part 2: for the owner to choose

Both change what is written in SPEC §11 or in how Sosia listens.

- [x] After their mouse or keys paused a job, Sosia looks again and carries on by itself once they have been still for a few
  seconds. Stop still ends everything, and steps that ask still ask
- [ ] While it is their turn, their words count without its name, when "Only when called by name" is on

### How it carries on

The call that was cut waits in the tool host (`Tools/Host/AfterPause.swift`), so the turn is still the same one. Its answer
ends the batch, so nothing the model sent before the pause is done, and carries the new look.

| Choice | Value | Why |
|---|---|---|
| Still for | 3 s | Longer than typing settles (1.5 s) and a hand rests between movements. Shorter than a background task's 4 s: this is the job they wait for |
| Gives up after | 2 minutes | They are doing something else by then |
| Pauses in a row | Carries on after two, leaves the third | It never fights for the mouse. A minute between them starts the count again |
| The app a cut step was opening | Counts as the job's, if it had no window in use before the step | Its window then came with the step. In an app that had one, it may be a window they clicked into |
| Another app or window, their typing, a password field, no look | Stays paused, and looks again every 3 s | They may come back to it. When it gives up, the model asks |

- [x] Stop is final before, during and after a pause; so are the owner's words and a new turn
- [x] Input during a step still halts it at once, and moving after it carried on pauses again
- [x] The pause is lifted only if no input came since it was judged, in one locked step
- [x] No "still working" is said while it is paused, and a click on a card then begins a turn
- [x] SPEC §8.2 and §11, the research, the handbook, the README, the model's instructions and what's new
- [x] CLAUDE.md's safety invariant: the owner said "add it" on 2026-12-31
- [x] Tried with a real model: the owner's own, in the same test
- [x] Tried by the owner on 1 January 2027 (the test given: move the mouse while it types a poem, then be still; Esc twice ends it for good): "all good"

## Code review — 2026-12-31, against 4d3ec10

### Fixes

- [x] [Correctness, Safety] After a cut step that opened an app, it could carry on in any window of that app, one the owner had
  clicked into too. Now only if the app had no window in use before the step. It is asked just before the step; if it can't be told, the
  job's own window counts, as after any other step
- [x] [Correctness] With the Claude API's own computer tools, a pause during `wait` wasn't carried on. It is, and the words of the look
  that comes with it are made safe like any other
- [x] [Correctness] The island knew the owner's turn by the words "Your turn", which the model's own could begin with. It is told
- [x] [Spec] "Your turn: click Allow access" was too long, so it said only "Your turn": what the owner complained of. The words have
  room for 40 letters now, and a longer step is shortened at a word. The pill is then never wider than the island with a question
- [x] [Spec] SPEC §11 didn't have the app that a cut step was opening

### Not fixing

- **A takeover is known by the words of the step's answer.** About 60 places in 26 files make such an answer, and one that was
  forgotten would quietly not carry on. The words alone do nothing: the pause itself must be on as well, and only the owner's input
  turns that on. So no page or app can bring it about
