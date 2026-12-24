# Plan 73: without clicking

**Date:** 2026-12-24
**Goal:** "Remind me on Friday." "Add milk to the shopping list." "Find last year's tax return." Done in about a second, with no pointer.
**Based on:** `docs/research/next-level.md` §5.6, its first three parts. Connectors are plan 74.

## Design

| Decision | Choice | Why |
|---|---|---|
| Switches | One each in Settings → Working: reminders and calendar, finding files, scripts, Shortcuts. All off | The owner's decision, 24 December |
| A shut door | Its tool does nothing if called, and every turn's note names those that are on. At first it wasn't in the model's list at all; a hand test showed that a switch turned on in a conversation then did nothing, as the list can't change while one lasts | It can't be talked round, and a switch counts from the next thing said |
| Shortcuts | Run by macOS's `shortcuts` command, only the ones the owner added, by name. Input goes in by a private file | It is Apple's own way in |
| Scripts | AppleScript, up to 1,200 characters, shown whole in the question | More couldn't be read before Return |
| Approval | A Shortcut or a script asks every time. Settings → Approvals can't loosen it | Nobody can say what is inside |
| A script that presses keys, clicks, or uses raw codes («») or broken lines (¬) | Refused | Its events carry no mark of Sosia's, so they could pass for the owner's: typed in a password field, or answering a question |
| A script with a password, a hidden app's name, or hidden characters | Refused | SPEC §11 |
| A script that runs a command | The question says so first | |
| Reminders and events | Added at once when the owner asked. From the screen, they ask. Never changed or deleted | Easily taken away by hand |
| A day's events | Read through EventKit and sent to the model. The Calendar widget still sends only how many | The switch says so |
| Files | Spotlight, by name, then by the words in them. Not the Library or hidden folders | It only looks |
| What comes back | Fenced, and counted as screen text | Data, never an instruction |
| Stop | Ends the command at once. What a Shortcut has already done stays done | |
| Dependencies | None: EventKit and macOS's own commands | |

## Checklist

- [x] The runner, Shortcuts, scripts, files, reminders and calendar
- [x] The four tools, offered only when on
- [x] Settings → Working; the permission texts
- [x] Tests, SPEC, README, prompt
- [x] Review, tests twice

## After the first hand tests, 24 December 2026

| What was seen | What changed |
|---|---|
| "Remind me to…" became a standing order: the switch had just been turned on, and the model couldn't see the tool | The model always has these tools, and a note says which are on. `when` says that it isn't the Reminders app |
| "Find the file called three" didn't find `three.txt`; with ".txt" it did | "Document" left out plain text. A file named just that now comes first |
| A connector added an item, then the model said it was off when asked to read | The note named what is on only once, and the model took the next one's silence for off. Every turn's note names them now |

## Check by hand

1. Turn on "Reminders and calendar". macOS should ask twice. "Remind me to call the bank on Friday at ten."
2. "Add milk to my shopping list." "What's on tomorrow?"
3. Turn on "Find files": "Find the latest invoice and open it."
4. Add three of your Shortcuts and time each from asking to done. Over a second to start, and most of the point is gone.
5. Turn on scripts: "Make a note called Shopping with a script." Is the whole script readable in the question?

## Code review — 2026-12-24, against b3201b8

One reviewer read plan 73 and the fixes from plan 72's review.

### Fixes

- [x] A question of several short lines was cut to one line. All its lines show now. One that can't fit the screen is
  never approved, and a long one is refused before it is asked
- [x] The island's row shows no Return key for a question of several lines: it is read on its own card
- [x] Scripts could click by name, use raw event codes, or break a line to hide one. All refused. `do script` in Terminal
  now has the same warning as a shell command
- [x] A Shortcut's, script's or reminder's question could replace a background task's. They now take the hands first
- [x] A script's error went back unfenced. It is data too
- [x] A reminder with an address or an amount off the screen went in without asking when the model said it was the owner's
- [x] A reminder's question now shows all that goes in: end, repeats, list, place, notes
- [x] Hidden characters in a Shortcut's input are refused
- [x] Words said mid-task could reach the wrong turn, after "this" was looked up
- [x] Plan 72: "this" said mid-task no longer reads a window off the one screen Sosia may use
- [x] Stop ends what a script started, too
- [x] A hidden app named by its path is found

### Not fixing

- A Shortcut runs in macOS's own process, so Stop can't always end what it has begun. The design table says so
- A script can still build a hidden app's name from pieces. The owner reads the whole script before it runs
