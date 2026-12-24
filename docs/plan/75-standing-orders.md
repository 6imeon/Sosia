# Plan 75: standing orders

**Date:** 2026-12-24
**Goal:** "When the export finishes, tell me." "Every weekday at nine, tell me to stretch."
**Based on:** `docs/research/next-level.md`, idea 9.

## Design

| Decision | Choice | Why |
|---|---|---|
| What sets one off | A time (once, daily, weekdays, weekly), or a new file in a folder, with words in its name if wanted | The two that need no app's help |
| What it does | Tells: a card on the screen, awake or asleep. Awake, Sosia says it at the next quiet moment, and the model knows. Asleep, a bell rings | Nothing acts with nobody watching |
| Making one | The `when` tool. The question shows its words and when. Return keeps it, whatever Settings → Approvals says | It lasts |
| Words from the screen | The question says so | The owner decides |
| Where they are | One JSON file, `Application Support/Sosia/Standing orders.json`. Off until the owner's first yes. Settings → Memory lists them, with Pause and Delete | The owner's decision of 24 December |
| A file Sosia can't read | Left alone, and nothing is told | It may be the owner's own slip |
| When a file counts | Added or changed since the order was made, the same size at two looks five seconds apart, and not a browser's part-file. Each is told once, however many land together | An export is written slowly |
| Which folders | Any but the Library and hidden ones. It is read once when the order is made, so that macOS asks for its permission then | |
| The file's name | Shown on the card and given to the model as data. Never said aloud | Somebody else may have named it |
| The Mac was asleep or off | A single one is told late, and says when it was due. One that repeats is skipped if it is over an hour late | |
| Nine o'clock | Goes by the clock on the wall, also after a change of time zone or summer time | |
| The list can't be read | Sosia looks again every 30 seconds | |
| Cost | No model. A look every five seconds while a folder is watched; otherwise it waits for the time | |
| At most | 20 | |
| Not built | An app going quiet, a calendar event coming up, a routine that waits ready, anything found on the web | See how these two do first |

## Checklist

- [x] The book, the times and the folder watch
- [x] The `when` tool and its question
- [x] The card, the bell, and the news while awake
- [x] Settings → Memory
- [x] Tests, SPEC, README, prompt
- [x] Review, tests twice

## Check by hand

1. "In two minutes, tell me to check the oven." Let Sosia sleep. Is there a card and a bell?
2. "When a new file with 'export' in its name is in Movies, tell me." Export something large. Does it wait for the end?
3. Do the same while talking to Sosia. Does it wait for a quiet moment?
4. Pause one in Settings → Memory, then carry on.

## Code review — 2026-12-24, against b3201b8

One reviewer read this plan and plan 76.

### Fixes

- [x] While Sosia slept, an order showed nothing at all. Its card is now Sosia's own: it stays, and the bell rings
- [x] Awake, an order the conversation couldn't take was lost. Now the bell rings instead
- [x] When several files landed together, only one was told
- [x] A repeated time drifted by an hour at a change of the clocks
- [x] A list that couldn't be read was looked at without a pause. Now every 30 seconds
- [x] A weekday order made at a weekend had a first date at the weekend
- [x] A file's name and the order's words reach the model cleaned, and named as data

### Not fixing

- Nothing left over
