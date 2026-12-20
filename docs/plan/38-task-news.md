# Plan 38: task news

**Status:** done; review fixed. Owner check by hand at the end.

Research: `docs/research/task-news.md`. Builds on plans 29, 30 and 37.

**Done means:** when a background task finishes, fails or needs the owner while Sosia is awake, Sosia says so at
the next quiet moment (or shows it, with replies on screen), and the model hears it in the next turn's note. A
render in an app watched by pictures wakes its task once, when it ends.

## Design

### News

- `JobNews` (pure): a task's id, name, title, app, kind (done, failed, needs you), step and question.
  `JobNews.between(before:after:)` finds them: a card that became done or failed, or that needs the owner with a
  new question.
- `JobDesk.change(telling:)`: with `telling`, the change's news goes to the desk's `news` callback. The task's own
  `report` tool and `JobSession`'s own changes tell; the conductor's `task` tool doesn't.
- `ToolKit` passes `taskNews` to the desk; `Talk` streams it to the conversation while awake.

### Conversation

- `taskNews(_:)`: keeps the news to say; `TalkWords` makes the words when it is said.
- `tellNews()` says the words when Sosia is awake, no reply is under way or on its way, the owner isn't speaking, no
  step waits for Return and no news line is still playing. Spoken with replies spoken, on a speaker reply of its
  own; shown on the island either way, for its reading time; kept in the transcript. Tried again whenever Sosia
  comes to rest (where the quiet spell starts), and once a news line has played.
- The model is told the news was said only once the line has been heard to the end. Talking over it, a new turn, a
  pace knock or sleep stops it at once; what wasn't heard waits to be said again.
- A turn that starts first carries what wasn't said: "tell them briefly, first". Every news line goes in the turn
  notes until the model answers a turn that carried it.
- `Talk` passes news on in one loop, so it keeps its order.
- `TalkWords.taskNews(_:)` and `taskNewsNote(_:told:)`.

### Watching

- `ChangeSettler.changed(at:wait:)`: each change sets its own wait; the latest end wins.
- `JobWatcher`: a picture change waits `pictureEvery × 2`; an accessibility change waits 2 s.

### The model

- The `task` tool: the turn note lists the tasks, and Sosia tells the user when one finishes, fails or needs them,
  and passes that news in the next turn's note.

## Checklist

- [x] `JobNews` and `between(before:after:)`, tested
- [x] `JobDesk.change(telling:)` and the news callback; the report tool and `JobSession` tell, the conductor's
      `task` tool doesn't, tested
- [x] `ToolKit` and `Talk` wiring; only while awake
- [x] `Conversation.taskNews`, `tellNews`, the note until answered; `TalkWords` words, tested
- [x] `ChangeSettler.changed(at:wait:)` and the watcher's picture wait, tested
- [x] The `task` tool's words
- [x] SPEC and plan 29/30 notes
- [x] Code review, fixes, checks, commit and push

## Hand tests (at the end)

1. Start a short render in Blender as a task. When it ends, Sosia says "… in Blender is done." Ask "is it done?"
   and Sosia answers from the note.
2. A task that needs you: Sosia says the question once; the card shows it.
3. With replies on screen: the news shows on the island, nothing is said.
4. Talk to Sosia while a task finishes: the news comes after the reply, not over it.
5. A long render: the task isn't woken during it (no new steps on its card until it ends).

## What changed from the plan, and why

| Change | Why |
|---|---|
| `taskNews(_:)` takes the news, not words and a note | The words and the note are made when the news is said, so a line that is cut can go to the model as not yet heard. |
| The news clears from the island after its reading time, and VoiceOver hears it with replies on screen | A notice with no reply under it stayed up until something replaced it. |
| News not said by the time Sosia sleeps is dropped | It would be stale at the next wake; the plan 37 wake note says where each task is. |
| The news line is tracked as its own speaker reply (review) | Spoken outside the reply's bookkeeping, a second line cut the first, the owner couldn't talk over it, and a turn could start over it while the model was told it had been heard. |

## Code review — 2026-12-20, against 4d54d23

### Fixes

- [x] [Correctness] [Spec] A second news line cut off the first (`SpeakQueue.beginReply` interrupts playback). One
      line at a time: the next waits until the last has played.
- [x] [Correctness] [Spec] The owner couldn't talk over a news line, and sleep didn't stop it at once (`cutReply`
      guards `replyActive`). `stopNews()` from `cutIn`, `startTurn`, the pace knock and `sleep`.
- [x] [Correctness] [Spec] News that landed while a turn was getting ready was marked told, then cut by the reply;
      in a narrow case the turn's reply was left on a stale speaker id and Sosia stayed on "working". No news starts
      while a turn is on its way (`startingTurns`), and it is marked told only once heard to the end.
- [x] [Correctness] News batches could arrive out of order (a `Task` each). One loop in `Talk`, each awaited.
- [x] [Standards] The island's clearing timer had no handle: kept as `newsShown`, cancelled by new news and sleep.
- [x] [Standards] [Spec] The plan's names and wording differed from the code (`taskNews`, `changed(at:wait:)`, the
      note): updated.
- [x] [Standards] [Spec] "The report tool and `JobSession` tell, tested" was tested at the desk only: tests for the
      report tool, a failing session and the conductor's `task` tool.
- [x] [Spec] Plan 30 still said a task wakes after 2 s of quiet: note added.
- [x] [Standards] `Talk.heard(_:)` was vague: `taskNewsArrived(_:)`.

### Not fixing

- A `CarriedNote` type for the wake note and the news notes: two uses, each a few lines; worth it at a third.
- A shared "say one fixed line" helper: the knock plays a sound, the news speaks and tracks its reply; they differ
  more than they share.
- One map for the news kinds' wording: the spoken words and the note's words are different sentences; three short
  switches read more plainly.
- `JobNews` holding a `Job`: a snapshot of the fields said is clearer than carrying the whole card.
- The `telling:` and `told:` flags: one call site each passes `true`, and the label says what it means.
- The news words in the transcript recap are not quoted: the recap is Sosia's own record of what it said, as its
  replies are, and goes to the model framed as a record. The turn note quotes the same text as data.
- SPEC §7's `task` row: the new §10 bullet says it, once.
