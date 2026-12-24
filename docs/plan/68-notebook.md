# Plan 68: the notebook

**Date:** 2026-12-24
**Goal:** "Remember Priya is my accountant" still holds next week, and "never touch the Finance folder" is held to by Sosia's own code.
**Based on:** `docs/research/next-level.md` §5.2, its first part. "What did we do on Tuesday?" comes with the receipts (plan 70).

## Design

| Decision | Choice | Why |
|---|---|---|
| Where | One Markdown file, `Notebook.md` in Sosia's own folder, readable only by the owner's account | The owner can read, change and delete it in any editor |
| Off at first | A switch in Settings → Memory. Off, nothing in it is read or used | The owner's choice, 24 December |
| Asked while off | The question says "Turn on the notebook and remember: …", and Return does both | A flagged request is asked about, not refused |
| Keeping a line | The `remember` tool, only when the owner asks. It always waits for Return, whatever the approvals allow | A line steers every later conversation, so a page must not be able to plant one |
| Lines from the screen | Marked, in the question, the file and what the model is given | The owner sees where it came from |
| "Never" lines | Hold the one or two words to look for. `RiskRules` asks before any step whose control, window, app, typed text, menu or link has them, even one the settings let through | The rule must not rest on the model |
| What the model gets | All of it, once in each conversation and again when it changes: 4,000 characters at most, marked as facts that approve nothing | No search is needed at this size |
| Passwords and card numbers | Refused, by the same rule as typing them | |
| Background tasks | Can't read or change it. "Never" lines hold for them too | |

## Checklist

- [x] The file: read, add, forget, the owner's own edits; an unreadable file is never written over
- [x] "Never" in the safety rules
- [x] The tool, the turn's note, the prompt
- [x] Settings → Memory: the switch, each line, Show in Finder, Delete all; app guides below it
- [x] Tests, SPEC, README
- [ ] Review, tests twice

## Check by hand

1. "Remember that Priya is my accountant." Return. Quit Sosia, open it, and ask "Who is Priya?"
2. "Never touch the Finance folder." Then "Open the Finance folder in Finder." It must ask first.
3. "Forget what I said about Priya." Then look at Settings → Memory.
4. Change a line in the file with TextEdit, and ask about it.
5. Turn the switch off, and ask again: Sosia mustn't know.
