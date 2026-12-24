# Plan 68: the notebook

**Date:** 2026-12-24
**Goal:** "Remember Priya is my accountant" still holds next week, and "never touch the Finance folder" is held to by Sosia's own code.
**Based on:** `docs/research/next-level.md` §5.2, its first part. "What did we do on Tuesday?" comes with the receipts (plan 70).

## Design

| Decision | Choice | Why |
|---|---|---|
| Where | One Markdown file, `Notebook.md` in Sosia's own folder, readable only by the owner's account | The owner can read, change and delete it in any editor |
| Off at first | A switch in Settings → Memory. Off, nothing in it is read or used | The owner's choice, 24 December |
| Asked while off | The question says "Turn on the notebook. Remember: …", and Return does both | A flagged request is asked about, not refused |
| Keeping a line | The `remember` tool, only when the owner asks. It always waits for Return, whatever the approvals allow | A line steers every later conversation, so a page must not be able to plant one |
| Lines from the screen | Marked, in the question, the file and what the model is given | The owner sees where it came from |
| Changing the file | One line is put in, changed or taken out. The rest stays as the owner wrote it | It is their file |
| "Never" lines | Hold the one or two words to look for. `RiskRules` asks before any step whose control, row, selection, window, document, app, typed text, menu or link has them, even one the settings let through | The rule must not rest on the model |
| What the model gets | All of it, once in each conversation and again when it changes: 4,000 characters at most, marked as facts that approve nothing | No search is needed at this size |
| Passwords and card numbers | Card numbers by the same rule as typing them; anything said to be a password, code or key by the notebook itself | The file is plain text and goes to the model |
| Background tasks | Can't read or change it. "Never" lines hold for them too | |

## Checklist

- [x] The file: read, add, forget, the owner's own edits; an unreadable file is never written over
- [x] "Never" in the safety rules
- [x] The tool, the turn's note, the prompt
- [x] Settings → Memory: the switch, each line, Show in Finder, Delete all; app guides below it
- [x] Tests, SPEC, README
- [x] Review, tests twice

## Check by hand

1. "Remember that Priya is my accountant." Return. Quit Sosia, open it, and ask "Who is Priya?"
2. "Never touch the Finance folder." Then "Open the Finance folder in Finder." It must ask first.
3. "Forget what I said about Priya." Then look at Settings → Memory.
4. Change a line in the file with TextEdit, and ask about it.
5. Turn the switch off, and ask again: Sosia mustn't know.
6. With a "never" for Finance: select the Finance folder in Finder, and say "move that to the Bin". It must ask, and say why.

## Code review — 2026-12-24, against 6a7b950

### Fixes

- [x] [Correctness] "Never" missed a name held in a value or a selection, such as a folder in Finder: the rules now get the selected rows, the control's row, the window and its document
- [x] [Correctness] It also missed names with capitals inside ("WhatsApp"), players, diagrams and apps opened by their id
- [x] [Correctness] Keeping or forgetting a line wrote the whole file again and lost the owner's own writing: only that line changes now
- [x] [Correctness] A file that can't be read dropped every "never" line: the last ones read stay in force, and Settings says so
- [x] [Correctness] The question could be cut short before what Return approves: it is shown whole, on several lines, with what matters first
- [x] [Correctness] Passwords, codes and keys could be kept: refused
- [x] [Correctness] The model could miss lines after one was added by a question, or after sleep: they come with the next turn
- [x] [Correctness] The parser took a date of the owner's own for its own, and missed "Finance folder" under "Never"
- [x] [Correctness] `remember` asked its question without holding the hands: another session's question could come up over it
- [x] [Correctness] `do` in a background task ended by reading the owner's app, and stayed blocked after the owner's input
- [x] [Correctness] `near` could join two rows of plain groups, and a list could go on in the wrong app after `open`
- [x] [Correctness] A second look, with plan 69's review: where a drag lands is checked too, a selection too long to read asks, the reading has a time limit and asks when it runs out, the question says why it is asked, and "4412 is the door code" is refused
- [x] [Spec] SPEC said nothing is stored but the action log

### Not fixing

- A "never" looks for words. It can't know that a file with another name holds the same thing. The other approvals still stand.
- Text the page draws without labels can't be matched. Such controls are pointed at by picture, and the screen's own rules apply.
