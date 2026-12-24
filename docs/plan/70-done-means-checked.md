# Plan 70: done means checked

**Date:** 2026-12-24
**Goal:** instead of a cheerful "done", Sosia looks, and says which part isn't. "What did you just do?" and "What did we do on Tuesday?" have real answers.
**Based on:** `docs/research/next-level.md` §5.3, and §5.2's part about what was done.

## Design

| Decision | Choice | Why |
|---|---|---|
| Who checks | Sosia's own code, on a fresh look, for up to 3 s. The model says what must be true; it doesn't judge whether it is | Agents say done when it isn't |
| What can be checked | Words that must show or be gone in the window; a file or folder that must be there or not | They can be read for certain |
| Not sure | A window read only in part or with rows out of view, a folder that isn't there, or an app that says little of itself, counts as not shown to be done | Its silence proves nothing |
| A second model as the judge | Not built | In the study it cut false "done" only from 92% to 86%, and it costs a call each time. The scorecard can say later if it is worth it |
| When | Jobs of three or more steps, best as the last part of a `do`, so it costs no extra round | Short jobs show their own result |
| If the model forgets | Ticking the last item of the checklist asks for it. A background task that reports done without it is sent back once, and its card then says "not checked" | The rule shouldn't rest on the prompt alone |
| The receipt | A card with what was done and each check. The steps come from the gate as they went through, not from the model | It can't claim a step it didn't do |
| What Sosia did | Kept in memory with its steps, until Sosia quits | "What did you just do?" |
| The diary | Off at first. One Markdown file: the time, what was done in a few words of the model's, the apps, what the check found. No steps. The model is told to leave out people's names and what was written. Off, the file is no longer read | The owner's choice, 24 December. Theirs to read, change and delete |
| Search | By day or by words, straight from the file | A small file needs no database, and a deleted line is really gone |
| The answer to "what did you do" | Counts as text from the screen | An address in it must still ask |

## Checklist

- [x] The checks, and what they say
- [x] `finish`, alone and at the end of a `do`; the nudges
- [x] The record of each job's steps, and the diary
- [x] `history`
- [x] The card; Settings → Memory
- [x] Tests, SPEC, README, prompts
- [x] Review, tests twice

## Check by hand

1. In Finder, with test files: "Make a folder called Test and move these three files into it." A card should say what was checked.
2. Ask for something that can't fully work, such as moving a file that isn't there. It mustn't say it is done.
3. "What did you just do?"
4. Turn the diary on, do two jobs, and look at the file. Ask "What did we do today?" tomorrow.
5. Compare the scorecard with and without this plan: false "done" should fall, and time shouldn't rise by more than a second or two a job.

## Code review — 2026-12-24, against b3201b8

One reviewer read plan 70 and the late fixes to plan 69.

### Fixes

- [x] [Correctness] "Gone" held when the words were only out of view, too deep, or cut short — the walker now says when something wasn't read, and that is "not sure". Checks with no letter or number are refused.
- [x] [Correctness] The check read whichever app was in front — it looks at the app that was worked in too. Words must be gone from both.
- [x] [Correctness] A step let through before the typing field opened could still land — it waits for the field just before it acts, then looks for a halt. A click that approves a step closes the field.
- [x] [Correctness] With a question up and the field closed by a click elsewhere, the owner's input wasn't a takeover — that click is now a no to the question.
- [x] [Correctness] With the diary off, its file still went to the model — it is no longer read.
- [x] [Spec] What was done is the model's own words, so it could hold names — the model is told to leave them out, Settings says whose words they are, and anything said of a password or a code is left out.
- [x] [Correctness] Quitting lost the last job's line — every open job gets its line on the way out.
- [x] [Correctness] `no_file` held for a folder that isn't there or can't be read — "not sure".
- [x] [Spec] Ticking the last item inside a `do` didn't ask for the check — it does.

### Not fixing

- Nothing left out.
