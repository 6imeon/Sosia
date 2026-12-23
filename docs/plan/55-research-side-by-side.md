# Plan 55: Research side by side

**Date:** 2026-12-23
**Status:** built. Hand tests to do.
**Based on:** `docs/research/learning-apps.md` ("More than one at a time"), plans 30, 32 and 37. From the owner, with
a picture of Sosia saying "Not yet: I can only research one app at a time, and After Effects is still going. Ask me
again when its card ticks": "next thing we need to fix this".

## Goal

Ask Sosia to research an app and it does, whatever else it is researching. The owner never has to ask twice.

**Done means:**

- up to three research sessions run at once, and none takes one of the three tasks' places;
- any more wait their turn, on a card that says so, and start by themselves;
- Stop, a card's Stop and sleep reach a research that waits as they do one that runs;
- the model is told to start each one asked for, and never to ask the owner to come back.

## Left out

| What | Why |
|---|---|
| More than three tasks at once | They share the mouse, the keyboard and the owner's idle time, and may run for hours. |
| A queue for tasks | A task that starts to act long after it was asked for could surprise the owner. Ask first. |

## Design

| Part | What |
|---|---|
| Two counts | `JobRunner` counts tasks and research apart, three each. A research session has no screen or hands, so it is in nobody's way. |
| Why three | Each is a program of its own (about 130 MB with Claude Code) and uses the owner's plan. The rest wait, so the number is never a refusal. |
| Waiting | `JobRunner` keeps what waits, in the order asked. When a session leaves, what can start does. What waits counts as running for sleep (plan 37). |
| The same app | Each session rewrites its app's whole guide, so two at once would lose one's work. The second waits for the first, then starts from the guide it saved. |
| The card | A new state, `queued`: a still ring and "Waiting its turn". Only Sosia sets it. |
| A guide when it starts | The guide to extend is read when the session starts, not when it was asked for. |
| Who reads for it | The borrowed connection (plan 51) is kept for each session. |
| The board | Six open cards as before, all of them running work. Research that waits is over and above, so it is never refused and takes no task's place. |
| Icons | Twelve at most, six a side: that fits beside the widest island on a 1,024 pt screen. What waits its turn goes last, and gets its icon as others leave. |
| Stop before it starts | A card's Stop, or Stop itself, ends a session still being made and one that waits. Before, one being made could run on under a stopped card. A start that races Stop is refused, for tasks too. |
| The task that asked | If it ends first, its waiting research goes with it: no one is left to read it. One already running goes on, and its guide is kept. |
| Task numbers | They no longer start again after a sleep, so a session slow to end can't be taken for a new task. |

Safety (SPEC §11): nothing changes in what a research session can do. Stop and Esc twice drop what waits at once,
without asking the model.

No new dependencies.

## Checklist

- [x] `JobRunner`: two counts, the queue, the same app in turn
- [x] `Researcher`: per-session lender, the guide read at the start, the asking task told however it ends
- [x] The `queued` state, its card and its turn note
- [x] The board's room
- [x] Stop on a card, Esc twice, sleep and doze with research waiting
- [x] Tool descriptions, results and `system.md`
- [x] Tests for each
- [x] SPEC, roadmap, plan 32, research note
- [x] Format, lint, tests twice, build
- [x] Code review

## Check by hand

1. "Research After Effects and Xcode." Two cards spin side by side. Nothing asks you to come back.
2. Ask for two more while they run. The fourth says "Waiting its turn", then starts by itself when one ticks.
3. Click a waiting card's Stop. It stops and never starts.
4. Press Esc twice with one waiting. All stop.

**Checked with the models** (canned screens, Opus 5.5 and Sonnet 5.5, once each): asked for Xcode while After Effects
was being read about, asked for three apps at once, and asked for one more while three ran. All six started every app
asked for, and none told the user to come back.

## Code review — 2026-12-23, against 0517ea0

### Fixes

- [x] [Spec, Correctness] A card could say "Starting" while it waited, as the card and the runner each decided —
  only the runner decides now.
- [x] [Spec] Enough waiting research filled the board, which then refused tasks and more research — what waits no
  longer counts.
- [x] [Correctness] A new request could take a waiting one's turn while a stopped session was ending — all go through
  the one queue.
- [x] [Correctness] A start racing Stop could slip past it, and a session being made could get its first turn just
  after Stop (both older than this plan) — Stop is checked as a start takes its place, and drops what is being made.
- [x] [Correctness] A session slow to end could change a new task's card, as numbers started again after a sleep —
  they go on.
- [x] [Correctness] A stopped task's waiting research started later, for no one — it goes with the task.
- [x] [Correctness] A stopped research could still save its guide (older) — nothing is saved after Stop.
- [x] [Standards] No tests for Stop while a session is made, for sleep with research waiting, or for a full board —
  added.
- [x] [Standards] `cap`, `roomy` and `begins` said too little — `taskCap`, `beginReading`, and `roomy` is gone.
- [x] [Spec] Plan 32 still read as one at a time — noted there.

### Not fixing

- [Standards] The tests' rig calls `beginReading` itself, so it wouldn't notice the app leaving it out — the app's
  wiring makes real brains and needs a screen. Hand test 1 covers it.
