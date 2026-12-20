# Plan 36: Remember across sleep

**Date:** 2026-12-20
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/remember-across-sleep.md`. From the owner: "when it's doing a task and it goes to
sleep and then I press the hotkey for it to come back, it's forgotten what it was doing."

## Goal

Waking Sosia again soon after it slept carries on the same conversation. What sleep stopped is remembered, and goes
on when the owner asks.

**Done means:**

- Sleep (shortcut, menu, Esc twice, Stop, idle) still halts everything at once, locally (SPEC §11), and ends the
  background sessions.
- The same Claude carries on after the wake, if it is within the time set in Settings ("Remember after sleep": Off,
  10 minutes, 1 hour, 8 hours; default 1 hour). Off is today's behaviour.
- The first turn after such a wake tells the model how long it slept, how it went to sleep, and what was stopped,
  and that stopped work goes on only if the owner asks.
- If the brain was replaced meanwhile (a setting changed, the CLI died), that turn carries the recap.
- The island says "I remember where we were. Say “carry on” to pick up." on a wake when sleep stopped something.
- Open tasks are marked stopped at sleep, not cleared; their cards come back on the wake. Ids go on counting.
- When the time runs out asleep, Sosia forgets: the board and recap go and the brain starts over, warm.

## Left out

| What | Why |
|---|---|
| Acting while asleep | No visible Stop (SPEC §10, §11). |
| `--resume` from disk | Writes transcripts with screen text to disk (research §3, option C). |
| Picking up stopped work by itself on wake | Skydive waits for Continue; so does Sosia. The owner says "carry on". |
| A voice command to forget | Settings has Off. Add if the owner asks. |

## Design

### Settings

`SosiaSettings.remember: RememberAfterSleep` (`off`, `tenMinutes`, `hour`, `eightHours`), default `hour`, decoded
like the pace (an unknown value falls back to the default). Settings → "Conversation" section, a picker "Remember
after sleep", with a footnote.

### Why Sosia slept

`SleepReason`: `stop` (Esc twice, Stop control), `shortcut` (shortcut or menu), `idle`, `other`. `AppDelegate`
puts Sosia to sleep through one helper that records the reason on `Talk` before `session.sleep()`.

### Sleep (`Talk.sleep`)

Unchanged first: halt, cancel the confirm, end the sessions, reset pace and fence, stop the watcher and warmer,
sleep the host. Then:

- Remembering: open tasks become stopped (`JobBoard.sleptOn`), their names kept for the note. The conversation is
  told to sleep and remember (`Conversation.sleep(remember:why:stoppedTasks:)`). The brain is kept, unless it is
  stale (a setting changed while awake): then it starts over and the conversation owes the recap. A forget is
  scheduled for when the time runs out.
- Not remembering: as now. Board cleared, conversation forgotten, brain started over if it talked or is stale.

### Wake (`Talk.wake`)

The forget timer is cancelled. If the gap is already past the time (a timer that didn't get to run), forget first.
`Conversation.wake()` turns the kept sleep record into a note for the next turn, and shows the island line when
something was stopped.

### Conversation

- `sleep(remember:why:stoppedTasks:) -> Bool`: remembering saves a `SleepRecord` (when, why, whether a reply or
  step was under way, the tasks) before the first wait, keeps the transcript and clears the cut-off note; otherwise
  as now.
- `forget() -> Bool`: drops the transcript, the record and the notes; returns whether there was anything to forget,
  so the caller restarts the brain.
- `owesRecap()`: the next turn starts with the recap (the brain was replaced).
- `startTurn` adds the wake note and the recap to the turn note. They stay until the brain answers a turn that
  carried them.

### Tool host

`SosiaToolHost.sleep(keeping:)` keeps what the kept conversation refers to: the checklist (hidden until the model
takes it up), the mark count, the whiteboard diagram and the screen text for the provenance rule. `forget()` drops
them.

### Settings changed while asleep

Remembering, the brain starts over now (as today) and the conversation owes the recap, so it isn't lost.

### SPEC

§7.2: the conversation lasts across sleep for the time set; the brain is replaced when a setting changed or the
time ran out, with the recap. §11 is unchanged.

## Checklist

- [x] Research written (`docs/research/remember-across-sleep.md`)
- [x] `RememberAfterSleep` and `SosiaSettings.remember`, decoding with fallback
- [x] Settings window: the picker and footnote
- [x] `SleepReason`; `AppDelegate` records it at every sleep
- [x] `JobBoard.sleptOn` marks open tasks stopped and returns their names
- [x] `Talk.sleep` keeps or forgets; forget timer; stale brain owes the recap
- [x] `Talk.wake` cancels the timer; forgets first if the gap ran out
- [x] `Talk.settingsChanged` asleep and remembering owes the recap
- [x] `Conversation.sleep(remember:why:stoppedTasks:)`, `forget()`, `owesRecap()`
- [x] The wake note and recap on the first turn after a wake; the island line
- [x] `TalkWords`: the wake note, the island line, the recap words
- [x] SPEC §7.2 updated
- [x] Tests: settings decoding; `stopForSleep`; the wake note words; conversation remembers across sleep
      (transcript and note on the next turn); a short note and no island line when nothing was stopped; not
      remembering forgets; forget clears; recap owed; the tool host keeps and forgets
- [x] Code review, fixes, checks, commit and push

## Hand tests (at the end)

1. Ask for something long in Blender, press the shortcut mid-way, wake again: Sosia says it remembers, and "carry
   on" picks it up.
2. Same with Esc twice and with the Stop control.
3. Let it fall asleep idle after a question, wake, answer: it knows what the answer is for.
4. Start a background task, sleep, wake: its card shows stopped, with its last step; "carry on with t1" starts a
   new task for the same work.
5. Set Off: wake after a sleep is a new conversation.
6. Set 10 minutes, sleep 11 minutes, wake: new conversation, and the first reply is quick (the brain was warm).
7. Change the model in Settings while asleep, wake within the hour: Sosia still knows the conversation (recap).
8. Close the lid for over an hour asleep, open, wake: new conversation.

## What changed from the plan, and why

| Change | Why |
|---|---|
| The forget timer reads the setting again when it fires, and the wake checks the gap against the setting as it is then | The owner may change the length while Sosia sleeps; changing it doesn't restart the brain, so nothing else would notice. |
| `Talk`'s timer and settings paths have no unit test | `Talk` needs the microphone, overlay and tools. The rules it calls (`Conversation.sleep/forget/owesRecap`, `JobBoard.sleptOn`, the words) are tested; the timer is in the hand tests (6, 8). |
| `heard` (the owner's words for approvals) is still cleared at sleep | Words said before a sleep shouldn't approve a step after it (SPEC §11). |
| No "cancelled the step waiting for Return" in the note | The halt clears the confirm before the conversation sleeps, so it was rarely seen. A confirm is inside a turn, so "stopped what you were doing" covers it (review). |
| The cut-off note is cleared at a kept sleep | It said "The user cut in", which was wrong after a sleep (review). |
| The tool host keeps the checklist, marks, whiteboard and screen text | The kept model refers to them; the screen text keeps the provenance rule safe across the sleep (review). |
| Path B starts over at every sleep, with the recap | Its history isn't trimmed and holds screenshots (review). |
| Task cards keep their last step | It is how far the task got; "Stopped when Sosia slept" only when there was none (review). |
| Settings tells `Talk` when the length changes | A shorter time or Off applies at once while asleep (review). |
| A wake with no screen leaves what is kept alone | It used to restart the time (review). |
| Brain restarts while asleep go through the serial queue | So the next wake's first turn always reaches the new brain (review). |
| Later, plan 37: background task sessions run on after a quiet spell or the shortcut | The owner's report: a task stopped when Sosia went to sleep by itself. Only Stop and Esc twice end them now. |

## Code review — 2026-12-20, against 97f2b9f

### Fixes

- [x] [Correctness] A wake with no screen runs `Talk.sleep` without a wake, which restarts the keep timer
      (`Talk.sleep`) — skip the keep, board and conversation work when Sosia wasn't awake.
- [x] [Correctness] An expired wake followed by a quick sleep skips the forget (`Talk.wake`, the forget after
      `guard wanted`) — forget before the guard.
- [x] [Correctness] The wake note and recap are cleared before the brain has the turn; an early-start turn that
      is replaced loses them (`Conversation.startTurn`) — keep them until the brain answers that turn.
- [x] [Correctness] Path B's history would grow for up to 8 hours with screenshots (`History.swift`) — path B
      starts over at every sleep and the kept conversation reaches it through the recap.
- [x] [Correctness] A quick wake can land while `Conversation.sleep` waits on the speaker, and miss the record; a
      stale brain's `startOver` can land after the next wake's first turn — record the sleep before the first
      wait, and queue the stale start-over on the serial queue.
- [x] [Correctness] [Spec] The kept cut-off note tells the model "The user cut in" after a sleep — clear it at
      sleep; the wake note says what was stopped.
- [x] [Correctness] `cancelledStep` is usually false: the halt clears the confirm first — drop it; a confirm is
      inside a turn, so "stopped what you were doing" covers it, and the tool result says it was cancelled.
- [x] [Correctness] Turning "Remember after sleep" down or off while asleep keeps the conversation until the old
      timer fires — Settings tells `Talk`, which forgets or reschedules at once.
- [x] [Spec] The tool host still wipes the checklist, the mark count, the whiteboard and the provenance screen
      text at sleep (`SosiaToolHost.sleep`) — keep them while the conversation is kept (the checklist hidden
      until the model takes it up, as after a cut turn), and drop them when it is forgotten. Keeping the screen
      text matters for safety: an address seen before the sleep still counts as from the screen after it.
- [x] [Spec] `sleptOn` overwrites each card's last real step — keep it; "Stopped when Sosia slept" only when there
      was none. Hand test 4 reworded: "carry on with t1" starts a new task for the same work.
- [x] [Spec] SPEC doesn't say task cards stay on the board — add it to §7.2, as sub-bullets, wrapped.
- [x] [Spec] The checklist's "no note when nothing was stopped" is wrong: a short note is always sent — reword.
- [x] [Standards] The "still in time?" check is written three ways in `Talk` — one helper.
- [x] [Standards] `afterSleep` takes `Slept`'s fields one by one — pass one `SleepRecord`.
- [x] [Standards] Names: `owesRecap` → `oweRecap`, `Talk.forgetConversation` → `forgetAndStartOver`, `sleptOn` →
      `stopForSleep`.
- [x] [Standards] `RememberAfterSleep.swift` holds unrelated types — `SleepReason` and `SleepRecord` get their
      own file; tests get `@Suite` throughout; the Settings footnote uses curly quotes; doc comments reworded.

### Not fixing

- `Talk.sleepReason` is set just before `session.sleep()` rather than passed through `Session` — every sleep goes
  through `AppDelegate.sleep(_:)`, and `Session` stays a plain awake/asleep switch. Judgement call.
- The island line can be covered by "Getting ready to listen…" on a wake before the speech models load — only
  right after launch, when nothing is kept.
- `settingsChanged` forgets a conversation already past its time — harmless, and it frees the memory sooner.
- Sleep still runs `Conversation.sleep` outside the serial queue — sleep must not wait for a wake asking for the
  microphone (SPEC §11). The record now lands before the first wait, which covers the new state.
- Some talk tests that read the update stream fail now and then in a full `swift test` run, and pass alone. It is
  older than this plan: `whileAStepWaitsForReturnSpeechNeitherApprovesNorStartsATurn` failed once in three runs
  at 97f2b9f. This plan's host tests first made it much worse: `host.wake()` started a real screen capture on a Mac
  that allows it, and nothing stopped it. They now resume the stop controller instead. Two talk tests were also made
  to wait for the update rather than read it at once. A wider fix (rigs that don't share the main actor) is its own
  piece of work.
