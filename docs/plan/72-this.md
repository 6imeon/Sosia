# Plan 72: "this"

**Date:** 2026-12-24
**Goal:** hover over a button: "What does this do?" Select a paragraph: "Make this shorter." No saying where things are.
**Based on:** `docs/research/next-level.md` §5.8, step 1.

## Design

| Decision | Choice | Why |
|---|---|---|
| Where it goes | In the turn's note, beside the front window | The model has it in its first round |
| The pointer | The control's id from the look just taken, and the place. A window or a page alone gives only the place | An id can be acted on at once; a canvas has none |
| Over another app, or another window of the same one | Which app, nothing from inside it | The model can look if that is what was meant |
| When | The words point ("this", "here", "it"), or the pointer moved in the last 10 s | A pointer left lying says nothing |
| The selection | Read from the focused field, or the page around it, up to 2,000 characters. Given when it is new, or the words point. The same one isn't sent twice | It costs tokens and is the owner's text |
| An app that doesn't say | Nothing. Sosia never presses ⌘C for it | The clipboard is the owner's |
| Selected rows | Already marked in the front window's look | |
| Trust | Fenced as the screen's text is, and counted as screen text: an address in it still asks | SPEC §11 |
| Never read | Password fields, hidden apps, and windows off the screen Sosia is limited to | As every look |
| Time | At most 250 ms more, only if the app is slow | |
| Where the pointer was *as* "this" was said | Not built: the recogniser's word times would have to be kept, and "from here to here" is the only thing that needs it | Try this part first |

## Checklist

- [x] The pointer's line and the selection in the note
- [x] The prompt
- [x] Tests, SPEC, README
- [x] Review, tests twice

## Check by hand

1. Hover over a toolbar button you don't know: "What does this do?"
2. Select a paragraph in TextEdit, in Safari and in Chrome: "Read this back in French."
3. Select three rows in Numbers: "Add these up."
4. Hover over a window behind the front one: "What app is this?"
5. Is a plain "Open Safari" as quick as before?

## Code review — 2026-12-24, against b3201b8

One reviewer read plan 72 and the fixes from plan 71's review.

### Fixes

- [x] [Correctness] A selection counted as told when its turn was dropped before it was sent — what a note told is settled only once the turn has gone. The same for the front window, guides, notebook and Shortcuts.
- [x] [Correctness] With Sosia limited to one screen, a selection could come from a window whose place couldn't be read — it is read only if the window was.
- [x] [Correctness] Over a second window or a palette of the same app, the wrong control was named — the window under the pointer must be the one that was read.
- [x] [Correctness] "This" said while Sosia works had no note — it has one, with the selection in full.
- [x] [Correctness] A routine stopped by the owner's hand could still say "carry on"; one blocked by a rule did too — only when a step didn't fit.
- [x] [Correctness] Words said during a routine lost the rest of its steps — they are given.
- [x] [Correctness] A changed routine file's words came back in "stopped at step 1 (…)" — only counts are told.
- [x] [Correctness] A second check that failed left the job fit to keep — it doesn't.
- [x] [Correctness] "PIN" pressed, then "4412" typed as its own step, was kept — refused.

### Not fixing

- Nothing left out.
