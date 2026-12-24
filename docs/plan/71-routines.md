# Plan 71: routines

**Date:** 2026-12-24
**Goal:** "Save that as month-end receipts." Next month: "Do month-end receipts for November", in seconds.
**Based on:** `docs/research/next-level.md` §5.4, its first three parts.

## Design

| Decision | Choice | Why |
|---|---|---|
| What is kept | A name, when to use it, inputs, the steps as `do` takes them, and the checks | Plan 67's runner does them as they are |
| Where | One JSON file each in Sosia's own folder | The owner can read, change and delete it |
| Off at first | A switch in Settings → Memory. Keeping one while off asks "Turn on routines. Keep …?" | The owner's choice, 24 December |
| When one can be kept | Only when `finish` (plan 70) has just shown the job done, and the owner presses Return | A routine made from a job that went wrong goes wrong each time |
| Inputs | `{month}` in a step's words. A run without one asks for it | |
| Doing it | The model picks it from the turn's note. The steps then run with no model between them | That is where the time goes today |
| When the app has changed | It stops at the first step that doesn't fit, and the model gets the rest and carries on | A near miss could press the wrong thing |
| Approvals | None are kept. Every step takes the ordinary way. What the routine holds counts as text from the screen, so an address or amount in it asks unless the owner has just said it | SPEC §11 |
| A file changed outside Sosia | Each kept file's hash is in Settings. If it differs, each step counts as from the screen and asks, and neither its description nor its steps are given to the model | It may be somebody else's words |
| Passwords, codes, cards | Refused when it is kept | |
| "Watch me do this once" | Not in this plan | The research says to count first how often jobs repeat. The diary (plan 70) now makes that possible |

## Checklist

- [x] The file, its checks and its hash
- [x] `routine`: save, run, forget; the turn's note; the prompt
- [x] Settings → Memory
- [x] Tests, SPEC, README
- [x] Review, tests twice

## Check by hand

1. "Make a folder called Receipts October in Documents." Then "save that as month folder". Return.
2. "Do month folder for November." Time it against the first.
3. Rename a button's app language, or close the window it starts from, and run it again: it should carry on by itself.
4. Change the file with TextEdit and run it: each step must ask.
5. Keep one that ends in sending a message: the send must still ask, each time.
6. After two weeks with the diary on, count how many jobs repeat. Under one in ten: leave "watch me" out.

## Code review — 2026-12-24, against b3201b8

One reviewer read plan 71 and the fixes from plan 70's review.

### Fixes

- [x] [Correctness] A changed file's steps reached the model as if they were the owner's when a run stopped part way — they aren't given; it is told the file was changed.
- [x] [Correctness] A step held while the owner typed could still go when their message ended the turn — it gives up if its turn was cancelled or anything was written meanwhile.
- [x] [Correctness] What a routine holds could fall out of the address and amount rule after many looks — it is kept apart from the screen's text.
- [x] [Correctness] An address made by filling in an input wasn't known as the routine's — the filled words count too.
- [x] [Correctness] The question for keeping one didn't say where it came from — it says "From the screen, not from you", and shows when it is for.
- [x] [Correctness] "PIN", then "4412", was kept — a field's name is read with what is typed in it.
- [x] [Correctness] Keeping one could write over a file that couldn't be read; names in other alphabets shared a file — the first is refused, the second have files of their own.
- [x] [Correctness] A background task's job could stand for the owner's as "just checked" — each session knows its own.
- [x] [Correctness] A kept `tick` marked another day's checklist — ticks are left out.
- [x] [Correctness] After a no or Stop the model was still told to carry on — only when a step didn't fit.

### Not fixing

- A test that runs a changed file against a real app and sees each step ask: the tests have no hands. That a step from the screen asks is tested in `RiskRulesTests`; the rest is hand test 4.
