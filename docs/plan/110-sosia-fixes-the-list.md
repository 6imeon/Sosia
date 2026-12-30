# Plan 110: Sosia puts the list right itself

**Date:** 2026-12-29
**Goal:** With the finished list of a review on the screen, "you do it" works. The list steps aside and Sosia makes the changes on the page.
**Based on:** the owner's try of 0.1.5, and a reading of the code (below). **Needs:** plans 106 and 107.
**State:** Written down only. Not to be built until the owner says so.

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
| While it works | The island shows each step, as ever. Between steps: "Fixing your list · 3 open" |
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

- [ ] A button for it on the list, such as **Fix it here**, or by voice only? Proposed: voice only. There are four buttons already
- [ ] One at a time with a look after each, or all of them and then the looks? Proposed: all, then the looks. "One at a time" when asked

## Checklist

### Before building
- [ ] The two questions above
- [ ] See it fail in a test first: the list up, a click and a key by Sosia, and neither reaches the window below

### Build
- [ ] `ReviewDesk`: a finished review can be aside. It is still the current one, with its app and its numbers. `show` ends it
- [ ] The tool host puts it aside before a step or a mark, and waits until the panel is gone and the page's window has the keyboard
- [ ] The same for a task's step that comes to the front
- [ ] `ReviewSign`: no sheet while it is aside. A title being typed is kept first
- [ ] The island: the review's line must not hide what Sosia is doing. Today it comes before the step (`IslandModel.label`)
- [ ] `ReviewWords.line`: that it is aside, and each open thing with its place
- [ ] `review check` takes what Sosia changed, also when other things of the same review were sent to an agent. Today only those sent count
- [ ] What Sosia did is written down as the outcome, so "Not yet" keeps it as tried
- [ ] The prompt, the tool's words, the Handbook, SPEC §10 and §11

### Test
- [ ] Each row of the second table, with a pretend model
- [ ] A question from Sosia still comes to the front and takes Return, with the list aside
- [ ] The owner's own click pauses Sosia, and the list stays aside
- [ ] Stop, sleep and quitting while it is aside lose nothing
- [ ] A new review started while one is aside
- [ ] The list on another screen than the page

### Finish
- [ ] `sosia-code-review`, and its fixes
- [ ] Tried by the owner: the Keynote test deck, "you fix them"; then a site, where it offers an agent
