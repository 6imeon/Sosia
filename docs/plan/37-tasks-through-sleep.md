# Plan 37: Tasks through sleep, and always on

**Date:** 2026-12-20
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/tasks-through-sleep.md`. From the owner: "if I get it to do a task in the background
and I don't speak, then it goes to sleep and that task stops?" and "can we also add an always on option in Settings
where Sosia doesn't go to sleep".

## Goal

Going quiet turns the microphone off, not the work. A background task keeps running while Sosia sleeps, with its
icon and Stop on screen, until it ends or the owner stops it. A setting lets Sosia stay awake for good.

**Done means:**

- A quiet spell or the shortcut (or the menu) puts Sosia to sleep, but background task sessions (plan 30) keep
  running. Sosia's own turn still stops, and a card without a session is stopped (plan 36).
- Esc twice and Stop still end everything at once, locally (SPEC §11), awake or asleep. So does a sleep with no
  screen for the island.
- While a task session runs asleep, Sosia **dozes**: the island stays, small, with the orb at rest, "Asleep", the
  task icons and Stop. No transcript box or Mute. The edge light is off, except dimly while a task's step waits for
  Return: that is the cue to look. The microphone is off (or listens for the name, plan 35).
- While dozing, clicking the orb wakes Sosia, as the shortcut does (the owner asked for it while this was built).
- While dozing, the stop keys and the input tap stay on, so the owner's input pauses a task and Esc twice stops it.
  A task's confirm row and ghost pointer still show.
- A task that comes to need the owner, finishes or fails while Sosia dozes opens its card by itself. Done cards stay
  while dozing and leave 3 s after the next wake.
- The first turn after the wake tells the model which tasks ran on and where each is now: its state and latest
  step, as the board line says it.
- Dozing ends when Sosia wakes, or when no session runs and no card that ended asleep is left.
- Open tasks no longer hold off the quiet spell (plan 29's 10-minute hold goes), since sleeping no longer ends them.
- Settings → Conversation → "Sleep when quiet": after 30 seconds (default), 2 minutes, 10 minutes, or Never (always
  on). It applies at once, awake or not.
- Plan 36 still holds: the forget timer waits while task sessions run, and "Remember after sleep: Off" forgets the
  conversation but keeps running tasks' cards.

## Left out

| What | Why |
|---|---|
| Waking by itself when a task needs the owner | The owner chose a notice and staying asleep. |
| Speaking a task's news while asleep | The microphone and voice are off; the card says it. |
| Dozing with no screen | No visible Stop (SPEC §10): tasks end, as now. |
| A menu-bar badge for tasks | The island already shows them. |

## Design

### Sleep reasons

`SleepReason` (plan 36) decides whether tasks run on: `.shortcut` and `.idle` keep them; `.stop` and `.other` end
them, as now. `Talk.sleep()` returns whether Sosia dozes.

### Talk

- At sleep, with tasks kept: the runner isn't halted or ended. The board stops open cards **except** those of
  running sessions (`stopForSleep(sparing:)`), or with Remember Off, clears all but them (`clear(sparing:)`). The
  input tap stays on.
- `dozing` is true while asleep and a session runs, or a card that ended asleep is still on the board. The runner
  tells Talk when a session leaves (a stream, as call by name does); Talk then checks the doze, and the forget timer.
- A session that ends by itself while dozing is noted (`endedAsleep`), so its done card keeps the island up until the
  owner clears it or wakes Sosia.
- `stopTasks()`: Stop while dozing. Each task's step halts and its confirm is cancelled at once, the open cards are
  stopped, the sessions end, and dozing ends.
- Wake: dozing ends; the done cards are released (they leave after 3 s); the note lists what the tasks did.
- `forgetNow` waits while a session runs; the session's leaving calls it again. `dropKept` keeps running cards.
- The quiet spell comes from the setting: `Conversation.sleepWhenQuiet(after:)`, nil for never.

### App delegate

- Asleep with dozing: `overlay.doze()` in place of `overlay.sleep()`, and the stop keys stay armed.
- Stop keys and the island's Stop: awake, `sleep(.stop)`; dozing, `talk.stopTasks()`.
- Talk's `dozeEnded` callback: `overlay.sleep()` and the stop keys disarm.
- The overlay's `onWake` wakes the session.
- `.idle` always sleeps.

### Overlay

- `doze()`: the island goes to its small form (the quiet pill, `compact`), says "Asleep", shows no Mute; the edge
  light, marks, transcript and caption go; the frame clock runs at 30 fps; the panels and pointer watchers stay.
- While dozing, a click on the orb calls `onWake` (only the owner's own fresh click).
- `wake()` from dozing returns to the full island. `sleep()` from dozing hides it, as now.
- While dozing, a task that needs the owner, finishes or fails opens its card by itself
  (`JobLayout.opensByItself(…, ended:)`).

### Jobs

- `JobBoard.stopForSleep(sparing:)`, `clear(sparing:)` and `stopAll()`; `keptAtForget(running:endedAsleep:)` and
  `holdsDoze(endedAsleep:)` (added in review).
- `JobDesk.hold()` and `release()`: done cards don't age out while held; released, they leave after `linger`.
- `SleepReason.keepsTasks`: true for a quiet spell and the shortcut (added in review).
- `JobRunner` tells when a session leaves, with whether it ended by itself; `ids` gives sessions and starts.
- Gone: `holdsAwake`, `awakeHold`, `touch`, `JobSession.appBusy`, `JobWatcher`'s busy callback and
  `Conversation.tasksSettled`.

### Settings

`QuietSleep`: `thirtySeconds` (default), `twoMinutes`, `tenMinutes`, `never`. Saved as `quietSleep`, decoded with a
fallback to the default. In the Conversation section, with a footnote: "Never keeps the microphone on until you
press the shortcut or Stop. It uses more power. What you say stays on this Mac. Background tasks keep going while
Sosia sleeps."

## Checklist

- [x] `QuietSleep` and the setting, saved and decoded with a fallback; the picker and footnote in Settings
- [x] `Conversation.sleepWhenQuiet(after:)`; Talk sets it at wake and when the setting changes
- [x] Idle always sleeps; remove the hold (`holdsAwake`, `awakeHold`, `touch`, `appBusy`, the watcher's busy
      callback, `tasksSettled`, `idleAgain`, `settleIfIdle`) and their tests
- [x] `JobBoard.stopForSleep(sparing:)`, `clear(sparing:)`, `stopAll()`
- [x] `JobDesk.hold()` and `release()`
- [x] `JobRunner`: `ids`, and the leaving callback
- [x] `Talk.sleep()` keeps tasks for `.shortcut` and `.idle`, returns dozing; the input tap stays on while dozing
- [x] `Talk`: `dozing`, `endedAsleep`, `stopTasks()`, `dozeEnded`; checks on leaving and on Clear
- [x] Wake ends dozing and releases done cards; the wake note says where each task that ran on is now
- [x] Plan 36: the forget timer waits for sessions; `dropKept` and Remember Off keep running cards
- [x] `Overlay.doze()`, `IslandModel.dozing`/`compact`, no Mute while dozing; wake and sleep from dozing
- [x] `opensByItself(…, ended:)` while dozing
- [x] A click on the orb while dozing wakes Sosia
- [x] App delegate: doze or sleep, stop keys, Stop while dozing, `dozeEnded`
- [x] SPEC §7.2, §10 and §11 notes; plan 29's and 36's notes where they changed
- [x] Tests: setting round trip; board sparing and stop-all; desk hold; runner leaving; `opensByItself` ended;
      wake note with tasks; quiet sleep never and changed while awake
- [x] Code review, fixes, checks, commit and push

## What changed from the plan, and why

| Change | Why |
|---|---|
| No island lines (such as "You took over") while dozing | They come through the conversation, which is asleep. The task's card and its paused step show what happened. |
| The forget timer waits for the doze to end, not only for the sessions | Otherwise a task finishing after the time ran out would take its own done card away before the owner saw it. |
| One plan 36 test waits for the quiet spell before it sleeps | The island can say Listening a moment before the reply is over, so the test sometimes saw a turn under way. |
| A quiet spell doesn't count while a step waits for Return (review) | Sleeping then would cancel a task's question the owner had not yet answered. |
| Dozing with no screen left ends the tasks (review) | The island and its Stop can't be seen (SPEC §10). |
| `Talk`'s doze paths have no unit test | As in plan 36, `Talk` needs the microphone, overlay and tools. The board, desk, runner, words, island and quiet spell it uses are tested; the rest is in the hand tests. |

## Hand tests (at the end)

1. Start a background task, stay quiet. Sosia sleeps after 30 s; the small island stays with the task icon and Stop;
   the task carries on.
2. Same, but press the shortcut. As 1.
3. While dozing, move the mouse: the task's step pauses, and goes on once you're idle.
4. While dozing, press Esc twice: the task stops and the island goes.
5. While dozing, click the island's Stop: as 4.
6. Let the task finish while dozing: its card opens with the tick and stays. Wake: "what happened?" gets the answer.
   The card leaves 3 s after the wake.
7. While dozing, click the orb: Sosia wakes, as with the shortcut.
8. Let the task ask a question while dozing: its card opens with the answers; clicking one goes to the task.
9. Settings → Sleep when quiet → Never: Sosia stays awake until the shortcut.
10. Change it to 2 minutes while awake: the next quiet spell lasts 2 minutes.
11. Remember after sleep → Off, with a task running asleep: the task carries on; the next wake is a new conversation
    that still knows the task from the turn note.

## Code review — 2026-12-20, against bd2b428

### Fixes

- [x] [Correctness] [Spec] A wake after the kept time ran out while dozing ran `dropKept` before `wanted`, so
      `endDoze` hid the island and disarmed Stop while awake, and the done cards went before the wake note read
      them (`Talk.wake`). Read the note and set `wanted` first; `dropKept` spares the cards that ended asleep.
- [x] [Correctness] A click on the orb while dozing passed through: the pill's hit rect leaves the orb out
      (`IslandModel.hitRects`). Dozing, the orb takes clicks.
- [x] [Correctness] A quiet spell while a task's step waited for Return put Sosia to sleep, and the conductor's halt
      cancelled the task's question. The quiet spell waits while a question waits, and starts again after it.
- [x] [Correctness] A wake that failed with no screen while dozing ended the tasks but left their cards working and
      `ranOn` set (`Talk.sleep`). Stop the cards and forget `ranOn` there.
- [x] [Correctness] A task whose session failed to start never said it left, so a doze could hang
      (`JobRunner.start`). Say it left.
- [x] [Correctness] A setting change while dozing dropped the held done cards (`settingsChanged` → `dropKept`).
      Covered by `dropKept` sparing them.
- [x] [Correctness] A wake applied the quiet spell it read when called, which could overwrite a newer one. Read it
      in the queue.
- [x] [Correctness] Stop while dozing, then a forget, kept the just-stopped cards: the runner hadn't emptied yet.
      `dropKept` spares only open cards of running sessions.
- [x] [Correctness] [Spec] A screen change while dozing brought the transcript box back (`Overlay.screensChanged`).
- [x] [Correctness] Losing every screen while dozing left tasks running with no visible Stop. End them.
- [x] [Spec] The wake note says where each task is now, not a history: reword the plan.
- [x] [Spec] [Standards] The plan's footnote and the research's power note disagree with the code. Say "more power"
      in the footnote and quote it as it is.
- [x] [Spec] Plan 30 still says sleep ends every session: add a note.
- [x] [Spec] The edge light comes on dimly for a task's question while dozing: keep it as the cue, and say so in the
      plan and SPEC.
- [x] [Standards] A stale comment from `tasksSettled` above `sleepWhenQuiet`.
- [x] [Standards] The run-on rule and the doze's end are untested logic: `SleepReason.keepsTasks` and
      `JobBoard.holdsDoze(endedAsleep:)`, tested.
- [x] [Standards] Duplicated code: `hideIsland()` in the app delegate, `endTasks()` in Talk, `Rig.idleAfter(reply:)`
      in the tests; the redundant `clock.slow` in `doze()`.
- [x] [Standards] Names: `hold()`/`release()`, `pillWidth(_:withMute:)`, `IslandModel.asleepLabel`,
      `ranOnAtSleep`, the settings callback `conversationChanged`; the plain lock in `release`.

### Not fixing

- The shortcut while a task's question waits still cancels it: the owner put Sosia to sleep, it fails safe, and the
  task can ask again.
- `(id, byItself)` as a type: two values on one internal path.
- `stopAll` and `stopForSleep` share a loop: they differ in the step and the filter, and stay readable.
- `JobRunner.ids` next to `running`: the comment says the difference.
- `opensByItself(…, ended:)`: it says which states open a card.
- A three-state island mode in place of `isAwake` plus `dozing`: a wider change to the overlay than this plan needs.
  The few places that differ check `dozing`.
- The orb's tap handler is always attached: it acts only while dozing, and awake the orb already sits inside the
  island's hit rect or, with the pill, passes clicks through.
- Unplugging the screen Sosia is limited to while dozing doesn't stop the tasks: awake, it never stopped them
  either, and they keep to the limit themselves.
