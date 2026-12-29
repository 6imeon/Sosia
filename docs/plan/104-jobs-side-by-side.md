# Plan 104: Jobs side by side

**Date:** 2026-12-28
**Goal:** Claude Code builds while Codex checks, or two projects move on at once. Each has its own card.
**State:** Built on 28 December 2026, reviewed, not committed. To be tried by the owner.

## What went wrong

Claude Code was at work on the owner's game. They asked for Codex as well. Sosia answered: "I can only hand over one background job at a time, and
Claude has that slot."

**Why.** Plan 87 chose it: "One at a time. Usage. More after a week of use, if missed". It is missed now. Nothing in the agents asks for it.

## What the code had

| Part | Ready for more than one? |
|---|---|
| The board and its cards | Yes. Six cards fit, and each job holds its own state |
| The records on disk | Yes. They go by folder |
| Sosia's own tasks and research | Yes. They already run beside each other |
| `Handovers` | No. It holds a single `Run`, and four places refuse a second |
| `JobRunner` (tell, send, halt, end) | Nearly. It asks "is this the job?", and must ask "is this one of the jobs?" |
| Two jobs in one folder | No. They would write over each other, and a commit would take in the other's half-done work |

## What it does

| The owner says or does | What happens |
|---|---|
| "Get Codex to build me a timer", while Claude Code works on the game | The usual card, which now says what else is at work. One press, and both work |
| The same, with as many at work as they allow | Sosia says so, and that the number is in Settings |
| "Get Codex to test the game too", the project Claude Code is in | Sosia says no: one at a time in each project |
| "Tell it to use blue", with two at work | If it isn't clear which, Sosia asks in a few words |
| "What are they working on?" | A sentence for each |
| Stop on a card | That job ends, without a question. The others go on |
| Esc twice, or Stop on the island | Everything of Sosia's own stops at once. If jobs are at work, a card asks "Stop Claude Code too?" |
| Quits Sosia | All of them end, as before |

## Decisions

| Question | Decision | Why |
|---|---|---|
| How many at once? | The owner sets it: Settings → Model → "Jobs at once", 1 to 6. Two at first | The owner's choice, 28 December 2026. Six is what the board has room for |
| Lowered while more are at work | Those go on, and no new one starts | A setting shouldn't end work |
| Two in one project | Refused. Also a folder inside it, and a copy of it on a branch, told by Git's own note in the copy | The owner's choice, instead of a copy. Two would write over each other |
| Esc twice with a job at work | Sosia stops first, then asks about the jobs. Return or a click on "Stop it" ends them. Anything else, or a minute without an answer, leaves them at work | The owner's choice. Long work was lost to a key pressed to quiet Sosia |
| Is that still "Stop acts at once"? | Yes, for all that speaks, listens or touches the screen, mouse or keyboard. A job does none of that | SPEC §11 |
| Stop on the island | The same as Esc twice | They have always been one thing |
| Sosia's own background tasks | End at once, without a question | They use the mouse and keyboard |
| One question for several jobs | Yes, with a line for each. To stop one of them, its card has Stop | One modal, not a row of them |
| Usage | The card says when another job runs on the same plan | They use it up sooner |

**Left out:** agents that talk to each other; two in one project; a queue of jobs; a question before quitting.

## Checklist

### Build
- [x] `Handovers` holds its runs by job, each with its own token, questions and program
- [x] The number and the project are checked again with the runs locked, so two starts at once can't both get in
- [x] `haltAll` ends every run, also one still being started; `halt` ends only its own
- [x] `owns` and `isOwn` look at all the runs, so no job is listed twice
- [x] `JobRunner` passes tell, send, halt and end to the right job
- [x] `hand_over`: no question for a job that can't start; "Also at work" on the card
- [x] "Jobs at once" in Settings, counting at once; the handbook knows it
- [x] Esc twice and Stop: Sosia stops and dozes, the jobs work on, the card asks
- [x] The question goes when the last job finishes, when Sosia wakes, or when another takes its place
- [x] `system.md` and the tool's description
- [x] The five agents run twice at once: each job is a program of its own that talks over its own pipe, with no fixed port or lock (read from the code).
  Hermes' shared background program is never killed by Stop, so one job's Stop leaves the other
- [x] SPEC §10 and §11, plan 87

### Tests
- [x] Two jobs run, and each one's steps, questions and end reach its own card
- [x] Stop on one leaves the other; ending all also ends one that is starting
- [x] A second job in the same project is refused, also when both start at once
- [x] An answer clicked on one card never reaches the other job
- [x] The number: at the limit, raised, lowered below what is at work, and out of range
- [x] The question's words for one and for two, and its life on the screen
- [x] The full tests and lint pass
- [x] The card looked at by day and by night

### Found while it was tried: the card after a pick-up
The owner went back to their game after Sosia had been quit. After almost four hours the card still said "Starting", with no steps and no tokens.
**Why.** Sosia kept neither when it quit, and plan 87 then told none for the rest of that job, "as any count would be wrong". "Starting" is what a card
says without a step. The rule is gone: a pick-up shows what a first start does.

- [x] The tokens are kept with the job's note, at each step and at its end, and go on from there. Another agent begins its own count. A job from before
  this has no number kept, so its count begins again. Claude Code tells its whole total at the end, which puts that right
- [x] The steps are still not kept, being the agent's words. The agent is asked to list them again. Claude Code keeps its list with the conversation and
  reads all of it back: **tried** with the real program, 2.1.354, and a pretend model. What was done before isn't counted into the new job
- [x] A job that is all done and gets another begins a new list, also when Sosia wasn't quit
- [x] An agent that makes no list says "Working" once it has done something
- [x] Tests: quit and carry on; another day, by the project's name; another agent; the list read back
- [ ] The owner picks up a project after quitting Sosia, and sees steps and tokens

### Tried by the owner
- [x] Claude Code and Codex at work on two projects (29 December)
- [x] Esc twice with a job at work: "Keep working", and "Stop it" (29 December)

## Code review — 28 December 2026, against 59c4d81

### Fixes
- [x] [Correctness] A job going on with what was agreed left the list for a moment, so Stop and its question could miss it — it keeps its place from one run to the next
- [x] [Correctness] "Carry on" and then Esc twice: the job wasn't counted while Sosia looked at its folder, and started after Stop — it takes its place first, and Stop reaches it
- [x] [Correctness] Lowering the number could take the place of work already agreed — the same fix
- [x] [Correctness] A step's own question, on its way when Stop came, could replace the one about the jobs — it is a no by then, and the other stays
- [x] [Correctness] The question kept the keyboard for ever, so a Return much later would have ended the jobs — after a minute it goes, as a "Keep working"
- [x] [Correctness] Without Accessibility, Esc never reached the question — now it does
- [x] [Correctness, Spec] A project's copy on a branch was refused only after the owner's yes, and any project of the same name was taken for it — the copy is told by Git's own note, before the question
- [x] [Correctness] What runs on was read before Sosia had halted — after it now
- [x] [Correctness, Spec] The question still named a job that had finished — it asks afresh about the others
- [x] [Spec] `system.md` says one sentence for each job; the SPEC's tool table, README and plan 87 say what Esc twice does now
- [x] [Standards] "Jobs at once" lives beside the board, and its highest number is the board's; comments that had become untrue
- [x] [Standards] The runner finds a handed-over job in one place

### Not fixing
- `Talk.sleep`, `stopTasks` and `askAboutJobs` have no test of their own — `Talk` needs a microphone, a speaker and a screen. Its parts are tested, and the owner tries the whole
- `SleepReason` could say what it keeps instead of a yes or no — one more place reads it, and it is clear there
- CLAUDE.md's rule for Stop doesn't name this exception yet — it is the owner's file, so they are asked first
