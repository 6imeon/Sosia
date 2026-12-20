# Tasks through sleep, and always on

The owner's report, after plan 36: "if I get it to do a task in the background and I don't speak, then it goes to
sleep and that task stops?" Then: "can we also add an always on option in Settings where Sosia doesn't go to sleep".

## What happens now (at bd2b428)

| Event | What it does to a background task (plan 30) |
|---|---|
| 30 s with nobody speaking | Held off while an open task changed in the last 10 minutes (plan 29). A busy app counts as a change. After that, Sosia sleeps. |
| Shortcut or menu (sleep) | Every task session ends. Its card stays, marked stopped (plan 36). |
| Esc twice or Stop | Every task session ends, then Sosia sleeps. |
| No screen for the island | As Stop. |

So a task ends when it goes quiet for 10 minutes (a long render, a question nobody answered) or when the owner
hides Sosia. Work Sosia does in its own turn, without a card, ends after 30 quiet seconds between turns.

The 10-minute limit came from plan 29's review: staying awake keeps the microphone on, and a task the model forgot
to finish must not keep it on for ever. It only exists because sleeping ends tasks.

## Skydive

From plan 36's research (docs/research/remember-across-sleep.md):

- The shortcut only hides Skydive.
- "Select Stop to end the current task without closing Skydive."

Hiding and stopping are different things there. Sosia's sleep does both.

## What must still hold while a task runs with Sosia asleep

| Rule (SPEC §11) | How it holds today, awake | Asleep, if nothing changes |
|---|---|---|
| Stop acts locally, at once | Esc twice and the island's Stop | Stop keys are disarmed and the island is gone: **broken** |
| The owner's input pauses Sosia | The input tap flips every task's stop controller | The tap stops at sleep: **broken**. A task's host also refuses to act without it. |
| Irreversible steps wait for Return or a click | The shared confirm row, in the island | The island is gone: the question can't show |
| A task acts only while the owner is idle | `HandsSharing` waits for the idle clock | Fed by the input tap: needs the tap |

SPEC §10 adds: Sosia does not stay awake without a visible Stop. So a task can't run on with nothing on screen.

## Options

| | What the owner sees asleep | Verdict |
|---|---|---|
| A. Hide everything, tasks run on | Nothing | Breaks Stop, pauses and confirms. No. |
| B. A dozing island: the microphone is off, and the island stays small with the task icons and Stop | The orb at rest, "Asleep", the icons, Stop | **Chosen** |
| C. Stay awake while any task is open, with no limit | The full island, microphone on | Offered; the owner chose B |

With B, the island keeps its panel and frame clock (at 30 fps, as while waiting), so the ghost pointer, the confirm
row and notices still work for a task. The input tap and the stop keys stay on. The edge light, the transcript box
and Mute go, as there is nothing to hear.

## What the owner chose (2026-12-20)

| Question | Answer |
|---|---|
| A quiet spell or the shortcut, with a background task running | The task keeps running. Its icon and Stop stay on screen. Only Stop or Esc twice ends it. |
| A task finishes or needs the owner while Sosia is asleep | Its icon changes and its card opens beside it. The microphone stays off until the owner wakes Sosia. |
| Always on | A setting where Sosia doesn't go to sleep by itself |

## Always on

The quiet spell is a fixed 30 s (`Conversation.Timing.idleAfter`). A setting replaces it:

| Choice | Effect |
|---|---|
| After 30 seconds (default) | As now |
| After 2 minutes | |
| After 10 minutes | |
| Never (always on) | Sosia sleeps only when the owner presses the shortcut, the menu or Stop |

Always on keeps the microphone on, with the orange dot. Speech stays on the Mac (SPEC §3), so nothing leaves it. The
listener runs the whole time, so it uses more power; the footnote says so.

## Details

- A task's own steps go on in its own session (plan 30). Work Sosia does in its own turn is the conductor's, and
  sleep still stops it. Its card (if it has one) is stopped, as in plan 36.
- A done card normally leaves after 3 s (`JobDesk.linger`). Asleep, the owner would never see it, so done cards
  stay while Sosia dozes, and leave 3 s after the next wake. The wake note tells the model where each task is now
  (its state and latest step), since the card may be gone by its first turn.
- The dozing island goes once no task session runs and no card that ended asleep is left (the owner cleared it),
  or when Sosia wakes.
- Plan 36's forget timer must not clear the board while tasks run on it. It waits until the last one ends.
- "Remember after sleep: Off" forgets the conversation, not the work: running tasks keep their cards.
- Stop keys use a global key monitor while Sosia has Accessibility, which tasks need anyway. The fallback (an Esc hot
  key) would take Esc from every app; it is only used without Accessibility, when no task can act.

## Sources

- docs/research/remember-across-sleep.md (Skydive's Stop and shortcut)
- docs/plan/29-task-icons.md (the 10-minute hold and why)
- docs/plan/30-background-tasks.md (sessions, pauses, idle sharing)
- SPEC §10 and §11
