# Plan 77: take it back

**Date:** 2026-12-24
**Goal:** "Undo that." Sosia shows what it can put back and what it can't, and does it on Return.
**Based on:** `docs/research/next-level.md`, idea 7, step 1.

## Design

| Decision | Choice | Why |
|---|---|---|
| What can be put back | Fields, tick boxes and switches Sosia set, and text it typed | Each can be read before and after, so "as it was" can be checked |
| How | A field gets its old value. A switch is pressed. In a page of text, only the part that differs is changed back, in one go | The rest keeps its fonts, and it can't stop half way |
| The app's own ⌘Z | Never pressed. An app that won't have its text changed this way keeps it, and Sosia says so | It could take back the owner's own work, or land in another window |
| If it changed since | Left alone, and said | What the owner wrote is theirs |
| Everything else | Listed as "can't be put back": presses, clicks, keys, menus, and text typed with a Return, which may have been sent | Nobody can say what a press did |
| Which job | The last one that changed something. It is still known after a sleep, for as long as the conversation is | |
| Approval | Always Return, with the list and the start of each old value | It changes things |
| Kept where | In memory only, never in a file or a log. Password fields are never read | They are the owner's words |
| A long list | The latest 25 at a time | The question must show all of it |
| Cost | One read before a step that sets or types, and one after | |
| Files | Not built: a copy of a folder before a job needs the folder's permission, and Sosia has no job that works on files directly | |
| Background tasks | Not built: their changes aren't in the conductor's list | |

## Checklist

- [x] Holding a control and putting it back
- [x] The record of what changed; the `undo` tool and its question
- [x] Tests, SPEC, README
- [x] Review, tests twice

## Check by hand

1. "Put my name in this form", then "undo that". Try it in an app of Apple's, in Safari and in Chrome.
2. Have it write a paragraph into a TextEdit page that already has bold words in it. "Undo that." Are the bold words still bold?
3. Turn a switch in an app's settings, then undo.
4. Change the field yourself before "undo that". Is yours left alone?
5. Send yourself a message, then "undo that". Does it say it can't?

## Code review — 2026-12-24, against 5e315e6

### Fixes

- [x] The app's own ⌘Z could land in another window, take back the owner's work, or stop half way. It is no longer used:
  only the part of the text that differs is changed back, in one go
- [x] A message that was sent wasn't listed as one that can't be put back
- [x] Two controls with the same name, or none, were taken for one. They are now told apart by the control itself
- [x] A step that failed or was stopped half way was forgotten, and its control kept until Sosia quit
- [x] Undo went round the limit to one screen, and didn't wait for the owner's typing to end
- [x] Lines that read the same hid each other in the question. They are counted
- [x] A long list couldn't be asked about at all. It goes 25 at a time, and the rest is kept for the next time
- [x] The next step could change a control before the last one's value was read
- [x] Old values went to the model. It gets names only

### Not fixing

- A long text shows only its first 60 letters in the question. All of it wouldn't fit
