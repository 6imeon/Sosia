# Plan 110: Sosia puts the list right itself

**Date:** 2026-12-29
**Goal:** With the finished list of a review on the screen, "you do it" works. The list steps aside and Sosia makes the changes on the page.
**Based on:** the owner's try of 0.1.5, and a reading of the code (below). **Needs:** plans 106 and 107.
**State:** Built on 30 December, for 0.1.6. Tried by the owner: "all works".

## The fault

The owner finished a review and, instead of sending it to an agent, asked Sosia to make the change. It couldn't: the list was still on top.

| What stands in the way | Where |
|---|---|
| The list covers its whole screen, above the page | `ReviewPanel` |
| It has the keyboard, so keys go to it and not to the page | `ReviewPanel.canBecomeKey`, `OverlayReview.showReviewSheet` |
| It drops every click and key that is Sosia's own. That is right: Sosia must never press the owner's buttons | `ReviewPanel.sendEvent` |
| Nothing takes it away when Sosia starts on a step. Only `review check`, a send, **Done** or Stop does | `ReviewSign.sheet` |
| The model is told that the list is on the screen, but not that it is in the way | `ReviewWords.line` |

Until this is built: **Done**, then ask Sosia. "Show the last review" brings the list back.

## What it will do

| The owner says or does | What happens |
|---|---|
| "You fix it", "fix number 2 yourself", with the list on the screen | The list goes, the page is in front, and Sosia starts. Its usual questions still come |
| While it works | The island shows each step, as ever. When it waits: "Your list · 3 to go" |
| "Show the list" | It is back, as it was |
| Sosia has done one | It says so, and shows before and after with **Good** and **Not yet**, as after an agent |
| "Not yet, still too close" | Kept as open, with what was tried |
| All are good | The review is over, and stays on disk |
| "What does number 2 mean?" | The list stays: Sosia only answers |
| "Send the rest to Claude Code" | As in plan 107, with what is still open |
| Esc twice | Everything stops and the list goes, as now. It stays on disk |

## Decisions

| Question | Proposed | Why |
|---|---|---|
| Who takes the list away? | Sosia's own code, before the first step that touches an app or draws on the screen. Not the model | The model could forget, and then nothing works again |
| Does a look take it away? | No | Sosia's captures leave out its own windows, so it can look with the list up |
| Why not let clicks through the list? | It would still hide the page | The owner wants to watch |
| Why not make it small? | The island says enough | One more thing on the page would be in the way too |
| When does it come back? | When asked, or as before and after. Not by itself after each step | It would cover the change just made |
| Steps by a background task | The same, when its step comes to the front. A step done behind leaves the list | It meets the same panel |
| Does "you fix it" approve anything? | No. Each step has its usual rules | SPEC §11 |
| What can Sosia change itself? | What it can reach by hand: slides, a page in a site builder, a document. A site made of code has no handle in the browser: it says so, and offers an agent | It mustn't seem to have changed a page that is only showing a file |

## To settle with the owner

The owner said to build it, without a word on these two: so as proposed. Either can still change after their try.

- [x] A button for it on the list, such as **Fix it here**, or by voice only? Proposed: voice only. There are four buttons already
- [x] One at a time with a look after each, or all of them and then the looks? Proposed: all, then the looks. "One at a time" when asked

## Checklist

### Before building
- [x] The two questions above
- [x] See it fail first. The owner's try did: a test that clicks and types for real would take their screen and pointer

### Build
- [x] `ReviewDesk`: a finished review can be aside. It is still the current one, with its app and its numbers. `show` ends it
- [x] The tool host puts it aside before a step or a mark, and waits until the panel is gone and the page's window has the keyboard
- [x] The same for a task's step that comes to the front
- [x] `ReviewSign`: no sheet while it is aside. A title being typed is kept first
- [x] The island: the review's line must not hide what Sosia is doing. Today it comes before the step (`IslandModel.label`)
- [x] `ReviewWords.line`: that it is aside, and each open thing with its place
- [x] `review check` takes what Sosia changed, also when other things of the same review were sent to an agent. Today only those sent count
- [x] What Sosia did is written down as the outcome, so "Not yet" keeps it as tried
- [x] The prompt, the tool's words, the Handbook, SPEC §10 and §11

### Test
- [x] Each row of the second table, at the tool, without a model
- [ ] A question from Sosia still comes to the front and takes Return, with the list aside (with the owner)
- [ ] The owner's own click pauses Sosia, and the list stays aside (with the owner)
- [x] Stop, sleep and quitting while it is aside lose nothing
- [x] A new review started while one is aside
- [ ] The list on another screen than the page (with the owner)

### Different from what was written

- The island says "Your list", not "Fixing your list": the list also goes aside for a step that has nothing to do with it.
- Music that is started or stopped, looks and answers leave the list where it is.
- What Sosia changed is written down by the model with `review fixed`. "Send the rest" leaves those out until somebody has looked.
- "Shall we look?" is first about a review with something Sosia changed. What an agent is still at waits for its own look.
- On sleep, a list that is aside is closed. It is on disk, and "show the review" brings it back.

### Finish
- [x] `sosia-code-review`, and its fixes (below)
- [x] Tried by the owner, 30 December ("all works"): the Keynote test deck, "you fix them"; then a site, where it offers an agent

## Code review — 30 December 2026, against bd2e23f

One reader for all three parts, together with the fixes to plans 111 to 113.

### Fixes

- [x] [Spec] A task's typing took the list away even when it is done behind. Now only its steps in front do
- [x] [Correctness] An agent's older "not fixed" could take the place of what Sosia did after it
