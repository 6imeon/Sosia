# Plan 17: change course mid-task, with a live checklist

**Date:** 2026-12-19
**Status:** built, reviewed and fixed; the by-hand check waits for the owner.
**Based on:** `docs/research/steering-checklist-pace.md` §1–§3.2 and §4.

## Goal

A task of several steps has a checklist that the model writes, ticks and changes. When the user speaks mid-task
("actually make it blue", "skip the subject"), the words reach the model **at the next step**, without stopping the
task. The model amends the checklist and carries on. Stop words still stop at once.

**Done means:**

- a `plan` tool: set the list, or change items by number (add, rewrite, done, skip, remove); at most 12 items;
- the list outlives a cut turn, until it is finished or cleared, and the next turn sees it;
- the island shows the current item and "n of m"; the transcript box shows the whole list when it is open;
- every acting tool's result ends with the current item;
- an utterance while the brain is acting is **steered**, not superseding:
  - Path A sends it to the CLI as a `priority: "next"` user message;
  - Path B adds it to the next tool results;
- "stop", "cancel", "never mind", "wait" or "hold on" alone still cut the reply and interrupt;
- the conversation keeps one reply open across a steer that starts the CLI's next turn;
- input priority, confirm-by-key and Stop work exactly as before.

## Left out

- **Pace phrases:** plan 18 adds them to the same matcher.
- **Telling background chatter from instructions.** The prompt says to ignore words not meant for it. Nothing
  more.

## Live gate (first)

On the owner's plan, with their approval as for plan 02, once and with a small prompt:

1. Write a user message with `priority: "next"` and a `uuid` while a turn's MCP tool call is running. Does the
   model read it in the same turn?
2. What does `result.user_message_uuids` hold?
3. What happens when the turn ends before the message is read?

Record it in research §2.2. If the CLI ignores the field, steer by supersede plus the carried-over checklist, and
note that here.

**Result (19 December 2026):** answered by reading the CLI's code rather than by a live run, which spends no
usage and needs no approval (research §2.2):
- the stdin schema takes `priority`, and the queue folds `next` messages in mid-turn;
- `result.user_message_uuids` lists what the turn read.

The design doesn't depend on the answer. A steer the turn doesn't read starts the CLI's next turn, and the brain
keeps the same stream open for it. A CLI that doesn't send `user_message_uuids` is taken to have read the steer,
so the stream never waits for a turn that won't come. The by-hand check in step 9 shows the timing live.

## Dependencies

None added.

## Steps

1. **`TaskPlan`** (pure, in `SosiaApp/Tools`):
   - items, each with text and a state (todo, doing, done, skipped);
   - `apply(set:)` and `apply(changes:)`, all or nothing;
   - `current`, `progress` ("2 of 5"), `render()` for tool results;
   - limits: 12 items, 80 characters each.
2. **The `plan` tool:**
   - schema;
   - the handler in `SosiaToolHost`;
   - not an acting step, so it can run before the turn is confirmed;
   - the list is kept across turns and cleared on sleep or when every item is done or skipped;
   - each acting tool's result ends with `plan: 2/5 "…"`.
3. **Overlay:**
   - the island's step line shows the current item, with the progress tag;
   - `TranscriptView` shows the list when open, ticks dimmed.
4. **`Brain.steer(_:) -> Bool`:** "read this at the next tool boundary".
   - Returns false if no turn is running. The caller then starts a turn as now.
   - **Path A:**
     - write `{"type":"user", "message":…, "priority":"next", "uuid":…}`;
     - on `result`, if a steer's uuid is not in `user_message_uuids`, keep the turn's stream open, and carry the
       events of the CLI's next turn into it;
     - end the stream on a `result` with no steer pending.
   - **Path B:** queue the text. The next request adds it as a `text` block after the `tool_result` blocks. If the
     model has already finished, the steer becomes the next turn's input inside the same stream.
5. **`Conversation`:**
   - when an utterance ends while `replyActive` and the brain is not done, classify it with `SteerWords`: stop
     words → `cutReply(.superseded)` and a new turn, as now; anything else → `steer`;
   - a steer carries the cut-off note, if the user cut in on speech, and the voice note;
   - the transcript gets the user's line;
   - the reply stays open, and the knock rule still looks at the whole reply.
6. **`SteerWords`:** the pure matcher.
   - Normalise: lower case, drop punctuation, "please" and fillers ("um", "uh", "okay so").
   - Exact match on the whole utterance against the stop phrases.
7. **The prompt:**
   - Tasks of three or more steps: write the plan first, tick as you go.
   - A message during a task is the user changing course: change the plan, then carry on.
   - A question mid-task: answer in a few words and carry on.
   - Words not meant for you: ignore them.
8. **Tests:**
   - `TaskPlan` changes and limits;
   - the `plan` tool;
   - the plan line in results;
   - `SteerWords`;
   - Conversation: a steer doesn't cut the brain, a stop word does, speech while a confirm waits is still ignored,
     and a steer while the user is still speaking holds acting tools;
   - Path A with `FakeClaude`: the steer frame is written, and the stream stays open across a follow-on turn;
   - Path B: the steer appears after the tool results.
9. **By hand:** "Write an email to me with subject Test and body Hello", then mid-way "actually make the subject
   Lunch". Watch the island's list change and the task finish.

## What changed from the plan, and why

| Plan | Built | Why |
|---|---|---|
| Item states todo, doing, done, skipped | todo, done, skipped; the current item is the first still to do | One source of truth: the model can't leave two items "doing" |
| An utterance while `replyActive` and the brain is not done steers | It steers only once a tool has run and the turn was confirmed before the user spoke | Before that, new words are early start's second half of a sentence, which must still supersede (SPEC §9 point 1) |
| A steer calls `onTurn` like a turn | It doesn't | `resume()` would lift a takeover's pause by voice mid-turn and fail a step on its way. The next full turn still lifts it (SPEC §11) |
| Barge-in while Sosia speaks cuts the reply | Mid-task, it stops the speech only; the speaker starts a new reply for the same turn | Otherwise talking over a progress line would kill the task |
| The steer carries the voice note | It carries the voice note and a steer note | The model needs to know the words came mid-task: change the plan, answer in passing, or ignore |
| The island shows the item with the progress tag | "2/5 · Write the subject" | The tag goes first, so a long item loses its last words, never the tag |
| The plan line reads `plan: 2/5 "…"` | `plan 2/5, now: "…"` | "now" says which item it is; the model reads it either way |
| The live gate is measured | Read in the CLI's code instead (gate result above) | No Max-plan usage spent; the code is the authority on what the field does |
| Stop phrases: stop, cancel, never mind, wait, hold on | Also "stop it", "cancel that", "hang on", "abort", "forget it", "wait a second" and the like, with a few more fillers | People say these as often; each still has to be the whole utterance |
| The plan is spoken nowhere | VoiceOver reads the island's new label when the list changes | Accessibility only: it is VoiceOver, not Sosia, and only when it is on |
| Acting tools wait while the user speaks (research §3.2) | They do, also once the turn is confirmed, for up to 8 s | The research assumed the gate already did this; it didn't once a turn was confirmed (review) |
| The next turn sees the list | A list from an earlier turn is hidden and kept off results; the new turn's note shows it, and the model takes it up or clears it | Otherwise an old list leaks into an unrelated turn's island and results (review) |

## Checklist

- [x] Live gate: `priority: "next"` on raw stdin read in the CLI's code, research §2.2 updated (timing is checked by hand)
- [x] `TaskPlan` with set, changes, progress, render, limits, and tests
- [x] `plan` tool: schema, handler, kept across turns, cleared on sleep or completion, tests
- [x] Acting tool results end with the plan line
- [x] Island shows the current item and progress; transcript box shows the list
- [x] `Brain.steer`: Path A frame with uuid, stream kept open across a follow-on turn; Path B text after tool
      results; tests for both
- [x] `SteerWords` stop phrases and tests
- [x] `Conversation` steers mid-task, still cuts on stop words; confirm and input-priority rules unchanged; tests
- [x] Prompt: plan, change course, answer in passing, ignore chatter
- [x] SPEC §9 or §10: the steering rule
- [ ] By hand: change the subject mid-email; the list changes and the task finishes
- [x] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit, push, roadmap row

## Code review — 19 December 2026, against df98e59

Three reviewers: standards, spec and correctness. The CLI's code was read again for the Path A fixes:
`interrupt` with `cancel_queued: true` (which Sosia already sends) drops queued messages with the turn, and
`cancel_async_message` drops one queued message by uuid.

### Fixes

- [x] [Correctness] Path A: a steer the CLI never reads kept the turn open for good (`ClaudeCodeBrain.finishTurn`)
      — a steer still unread after the follow-on turn's result ends the turn, and so does 30 s with no word from the
      CLI; either way Sosia asks the CLI to drop it (`cancel_async_message`)
- [x] [Correctness] Path A: a refusal or failure with a steer unread was swallowed — the turn now ends with it, and
      the unread steer is dropped so it can't start a turn no one is listening to
- [x] [Correctness] Path A: a turn cut short (`aborted`) with a steer unread left it queued in the CLI — dropped too
- [x] [Correctness][Spec] Path B: a steer as the model finished at the step limit was dropped unread — it is now
      always the model's next message; only the user's speech adds a round this way. Steers still queued when a
      turn ends on Stop, a refusal, a failure or the limit go with it; the user hears which
- [x] [Correctness] `Conversation.cutSpeech`: the brain finishing while the speaker turned over left the reply open
      — the new reply ends at once if the brain is done
- [x] [Correctness] Answers to a mid-task question were held and dropped by the next tool — `Narration.steered()`
      lets the words after a steer through until the next tool
- [x] [Correctness][Spec] The checklist leaked into the next, unrelated turn (island label, plan lines) — a new
      turn hides a carried list and keeps it off results; its note shows the list so the model takes it up or clears
      it, which also meets "the next turn sees it"
- [x] [Correctness] `plan()` racing `sleep()` could show a stale list — the list is read on the main actor as it is
      shown
- [x] [Correctness][Spec] The progress tag could name the wrong item when items were ticked out of order — it counts
      to the current item, leaving skipped ones out
- [x] [Correctness] An add after an item went after items added at the end in the same call — fixed
- [x] [Correctness] "wait a second", "stop doing that" and similar steered instead of stopping — added
- [x] [Spec] Acting steps landed under the user's words once the turn was confirmed — they wait while the user
      speaks, up to 8 s (`TurnGate.Timing.hold`)
- [x] [Spec] An approved `ask_confirm` step, and a step that fails to build, had no plan line — both have it now
- [x] [Spec] SPEC §9 point 9 read as if a spoken stop never reached the model — reworded
- [x] [Spec] Deviations not recorded (plan line format, extra stop phrases, VoiceOver, live gate wording) — added
      to "What changed"
- [x] [Standards] Comment over 120 columns in `ToolSchemas.swift`; SPEC §7.2 line not rewrapped — rewrapped
- [x] [Standards] Padding defined twice (`TaskListView.height` and `planPadding`) — the height is the rows only;
      the box adds `planPadding`. The redundant empty-list checks went with it
- [x] [Standards] Change kinds as bare strings in the parser, the switch and the schema — `TaskPlan.Change.Kind`
      feeds all three, and `TaskPlan.Change(_:item:text:)` builds a change; the host's parser is private
- [x] [Standards] The wire uuid formatted in two places — `ControlChannel.wireID`
- [x] [Standards] Names: `TaskPlan.line` → `progressLine`, `shown` → `overlayList`, `Screen.plan` → `showPlan`

### Not fixing

- [Standards] `TaskPlan.State`/`Item` beside `TaskList.Mark`/`Item` — two layers on purpose: Overlay can't depend on
  the app target, and the overlay needs the "now" mark the model's list doesn't store.
- [Standards] `TaskList.progress` as a string — a display value made in one place; two ints would only be
  formatted again.
- [Standards] A shared reset for `cutSpeech` and `startTurn` — `cutSpeech` keeps narration, step and timing on
  purpose; one helper would hide what differs.
- [Standards] The `canTakeSteers` property — the step-limit fix left one condition, `!steers.isEmpty`.
- [Correctness] A stale `cutOffNote` after speech that came to nothing — the note is still true: the user did cut
  the speech, and the model should know what they heard.
- [Correctness] The first CLI turn's closing words are dropped when a follow-on turn acts — they were talk about a
  task the steer has changed.
