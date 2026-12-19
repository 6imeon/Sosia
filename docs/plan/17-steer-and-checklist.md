# Plan 17: change course mid-task, with a live checklist

**Date:** 2026-12-19
**Status:** planned.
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

## Checklist

- [ ] Live gate: `priority: "next"` on raw stdin measured, research §2.2 updated
- [ ] `TaskPlan` with set, changes, progress, render, limits, and tests
- [ ] `plan` tool: schema, handler, kept across turns, cleared on sleep or completion, tests
- [ ] Acting tool results end with the plan line
- [ ] Island shows the current item and progress; transcript box shows the list
- [ ] `Brain.steer`: Path A frame with uuid, stream kept open across a follow-on turn; Path B text after tool
      results; tests for both
- [ ] `SteerWords` stop phrases and tests
- [ ] `Conversation` steers mid-task, still cuts on stop words; confirm and input-priority rules unchanged; tests
- [ ] Prompt: plan, change course, answer in passing, ignore chatter
- [ ] SPEC §9 or §10: the steering rule
- [ ] By hand: change the subject mid-email; the list changes and the task finishes
- [ ] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [ ] Code review (`sosia-code-review`), fixes, commit, push, roadmap row
