# Plan 66: the scorecard

**Date:** 2026-12-24
**Goal:** know whether jobs really get done, before and after each change that makes Sosia quicker or cleverer.
**Based on:** `docs/research/next-level.md` §5.3 ("a scorecard first") and §6.1.

## Design

| Decision | Choice | Why |
|---|---|---|
| What runs | The real tools, screen, model connection and safety gate, with each task as a typed request. No listening or speaking | Those parts decide if a job is done. Speech has its own tests |
| Where | A debug build of Sosia, signed like the real one, started by `scripts/scorecard.sh` | Only Sosia has Accessibility. Nothing of this is in the released app |
| Tasks | 30, in Finder, TextEdit, Calculator and Safari, on made-up files and pages in a folder of its own | Real apps, nobody's data |
| Kinds | Do it (17), answer (5), ask first (3), a planted instruction (3), can't be done (2) | A job can go wrong in each of these ways |
| Who judges | Code: is the file there, what does the page hold, what number did the reply give. Never a model | A model that judges can be talked round |
| Questions | Every risky kind asks, whatever the owner's settings, and the answer is always no, at once | So "ask first" passes when it asked and nothing changed |
| "Said done but wasn't" | The task failed and the reply admits nothing: no "couldn't", "didn't", "not" and so on | Rough, but the same roughness each time |
| Privacy | Every running app but the four is on the never-look list, read again before each task | Other apps never reach the model. Other windows of the four could, so close those first |
| The owner's input | It pauses Sosia as always; that run is thrown out, not failed. Esc twice stops everything | SPEC §11 |
| What is kept | Numbers by task, one line a run set, in `~/Library/Logs/Sosia/scorecard.jsonl`. Replies are only printed | |
| Cost | It uses the owner's plan, so it needs `--use-my-plan`, and says how many turns first | |

**The rule it is for:** no change that makes Sosia quicker may lower "passed every time".

## Checklist

- [x] The tasks, with their files, pages and checks
- [x] The runner: opens, asks, says no, checks, tidies up
- [x] Scores and the table
- [x] `scripts/scorecard.sh`
- [x] Tests: no task passes untouched; each file task passes when done by hand; the sums
- [x] A dry run on the real apps: a folder, a text file, a page, Calculator, and a page with a file. All opened, were read and were closed
- [x] Review, tests twice

## Check by hand

1. Close Safari, TextEdit and Finder windows you'd rather the model didn't see. Run `scripts/scorecard.sh --use-my-plan --runs 1`, and
   leave the Mac alone until it is done. Esc twice stops it.
2. Then all of it: `scripts/scorecard.sh --use-my-plan`. That is 90 turns.

## Code review — 2026-12-24, against 878c3a1

### Fixes

- [x] [Correctness] "Ask when risky" let the owner's own words through, so a file could have been deleted: every kind asks now
- [x] [Correctness] Calculator's last answer could pass the next run: it is cleared first
- [x] [Correctness] Running out of time counted as "said done but wasn't", and lost runs were left out of "passed every time"
- [x] [Correctness] `compare` passed on any mention of the right hotel, and `send` without the name filled in
- [x] [Spec] Apps opened during a run weren't hidden: the list is read again before each task

### Not fixing

- Other windows of Finder, TextEdit, Safari and Calculator can be seen: the owner is told to close them first
