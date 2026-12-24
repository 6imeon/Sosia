# Plan 67: several steps in one go

**Date:** 2026-12-24
**Goal:** long jobs take about half the time, because the model no longer has to look and think between every step.
**Based on:** `docs/research/next-level.md` §5.1.

## Design

| Decision | Choice | Why |
|---|---|---|
| The tool | `do`: a list of up to 12 steps, given by the model in one answer | A round of the model costs about 4.4 s; a step costs about 0.3 s |
| Naming a control | By its whole label, with its role or words near it if several share the label | The model hasn't seen the later screens, so it has no ids for them |
| Finding it | On a fresh look each time, for up to 3 s. One match in what could be read of the window, not greyed out, and not behind a dialog. `near` must be in the same row or group, or nothing is pressed | A near miss could press the wrong thing |
| The app | The list stays in the app it began in, unless it opens another. One that comes to the front by itself ends the list | A key must not land in a chat that has just popped up |
| Between steps | Sosia waits until the step's app is still (plan 65) | Pressing "Next" twice on the same page is worse than waiting |
| Safety | Each step becomes an ordinary call and takes the ordinary way in: the rules, the question, the owner's input, Stop, the log | The list has no powers of its own |
| When it stops | At the first step whose control is missing or shared, that fails, that the owner turns down, or whose expected words (`then`) don't newly show | The model hears which steps are done and gets a fresh look |
| The checklist | A step can tick an item as it finishes | Ticks, looks and notes were nearly a quarter of all calls |
| A list with a mistake | Nothing in it is done. An app that can't be found is only known when its step comes | |
| The owner speaks | The list ends where it is, and their words come next | They may be saying "not that one" |
| Background tasks | Have it too, with the owner's words for typed text (plan 40). They take the hands for each step, not for the whole list | |

## Checklist

- [x] Reading the list; finding controls; the runner
- [x] The tool in the host, for the conductor and for tasks; one look at the end
- [x] The prompts, the benchmark's tool list
- [x] Tests, SPEC, README
- [ ] Scorecard before and after: see the checks by hand
- [x] Review, tests twice

## Check by hand

1. With a new note open in Notes or TextEdit: "Type the days of the week, one on each line, then select all and make it bold."
2. In Finder, with a few test files: "Make a folder called Test, then open it."
3. In a mail draft: "Put Sam in the to field, Hello in the subject and send it." It must ask before Send, and Esc must
   leave the draft as it is.
4. While a list runs, move the mouse. It must stop.
5. The scorecard: `scripts/scorecard.sh --use-my-plan`, on this version and on the one before (`git worktree add` at the plan 66 commit). "Passed every
   time" must not fall; the median time should.

## Code review — 2026-12-24, against 6a7b950, with plan 66

### Fixes

- [x] [Correctness] `near` was ignored when one control matched, and "Invoice 1" matched "Invoice 10": always held to, by whole words, in one row or group
- [x] [Correctness] The rules judged old screen text inside a list: there is a look before every step
- [x] [Correctness] A list wasn't tied to an app: it is now, and only `open` changes it
- [x] [Correctness] A task held the hands for its whole list: it takes them for each step
- [x] [Correctness] A task's list cut short by the owner's input was told not to resume: it hears the same words as a single step
- [x] [Correctness] The owner's words didn't end a list: they do
- [x] [Correctness] `then` was met by words already there: they must be new
- [x] [Correctness] Each step's own result was dropped, and a refused step didn't count as an error
- [x] [Correctness] An unknown key or a Tab came to light halfway: refused before the first step
- [x] [Spec] The prompt said both to end a list before an irreversible step and to put it last: it is left out

### Not fixing

- One match in a window that could only be read in part: a single step's ids come from the same part, so a list is no less sure than a step
- A dialog that comes up before a `key`, `menu` or `type` with no control named: "press ⌘S, type a name, press Return" needs just that. Every such step still goes through the rules
- A list cancelled late could overlap the next turn's first tool: calls run one at a time, and the list checks that it is cancelled before each step
