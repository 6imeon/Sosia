# Plan 29: Tasks and task icons

**Date:** 2026-12-20
**Status:** done; owner check by hand to come.
**Based on:** `docs/research/long-tasks.md` (Shape, The look, Decisions) and `docs/design/task-icons.html`, design 1.

## Goal

A long piece of work in another app becomes a **task** with its own icon beside the island. The owner sees at a
glance what Sosia is working on, what is waiting and what needs them. Clicking an icon shows its card. Finished
tasks tick and leave by themselves.

In this plan tasks still run in the conductor's turn, one after another. Plan 30 moves them into their own
sessions. That split lets the look and the task model be checked first.

**Done means:**

- a task has a title, an app, a state, the latest step and the owner's words that started it;
- states: working, waiting on app, needs you, done, stopped, failed;
- the model starts, updates and ends tasks with a `task` tool;
- each task shows as a round app icon with a status ring, left and right of the island, or of the small pill
  when speech is off;
- clicking an icon opens its card under it, with a caret: title, state chip, latest step, app, and the buttons
  for its state;
- with speech off, a needs-you card opens by itself; with speech on, Sosia says the question;
- a done task ticks, then leaves after a few seconds; Clear removes it at once;
- Stop on a card ends that task; Esc twice ends all of them;
- "How's it going?" lists the tasks from their state, without looking at the screen.

## Left out

| What | Why |
|---|---|
| Separate sessions, watchers, the hands lock | Plan 30. |
| Answering another app's AI from the owner's words | Plan 30, with its safety rules. |
| Usage shown in the panel | Plan 30, once tasks run in parallel and use more. |
| A task history list | Not in the chosen design. The card shows the latest step. |

## Steps

1. **Model.** `Job` (named so it doesn't clash with Swift's `Task` or the plan 17 checklist): id, title, app name
   and bundle ID, state, latest step, started-by words, started and changed times. `JobBoard` holds up to six,
   keeps their order and ages out done ones. It is pure and tested.
2. **Tool.** `task` with `start` (title, app, the owner's words), `update` (id, step, state), `done` and `stop`.
   A task can only reach needs-you with a question. The conductor's turn note lists open tasks in one line.
3. **Icons.** In Overlay, `JobIconView`: the app's icon from `NSWorkspace`, clipped round, with a ring for the
   state (a turning arc, a dim ring, orange with a "?" badge, a green tick, grey). Reduced motion stops the turn
   and the pulse. Icons sit in two groups either side of the island, the needs-you ones nearest it; with speech
   off they sit either side of the pill.
4. **Card.** `JobCardView` under its icon, with a caret, placed from the icon's frame and kept on screen. Buttons
   by state: Show and Stop this task; the answers and Show me; Show and Clear. Show brings the task's window to
   the front. Only one card is open at a time; a click elsewhere or Esc closes it.
5. **Clicks.** The overlay panel already lets clicks through outside its hit rects. The icons and the open card
   join `hitRects`, so clicks on them land and everything else passes through.
6. **Needs you.** Speech off: the card opens by itself. Speech on: Sosia says the question once. The answers on
   the card are the owner's choice, so a click counts; voice answers follow the plan 30 rules once they exist.
7. **Leaving.** Done ticks for 3 s, then the icon shrinks away. Stopped and failed stay until cleared, so the
   owner sees them.
8. **Stop.** The card's Stop ends that task. Esc twice ends every task, locally, as well as the turn.
9. **Prompt.** `system.md`: when work will run on in another app after this turn (a coding agent, an export, a
   render), start a task for it; keep its step current; a task never needs a model call just to wait.

## Checklist

- [x] `Job` and `JobBoard`, with tests for order, the cap, needs-you needing a question and ageing out
- [x] `task` tool: schema, start, update, done, stop, with argument tests
- [x] Open tasks named in the turn note
- [x] `JobIconView` with the five rings, in day and night, reduced motion respected
- [x] Icons placed either side of the island, and of the pill when speech is off
- [x] `JobCardView` with caret, kept on screen, buttons by state
- [x] Icons and card added to the hit rects; other clicks pass through
- [x] Needs-you: card opens by itself with speech off; spoken with speech on
- [x] Done ticks then leaves; Clear; stopped and failed stay
- [x] Stop on a card ends one task; Esc twice ends all
- [x] `system.md` explains tasks
- [x] Format, lint, test twice, build the app
- [ ] Owner check by hand: start a task in another app, see its icon, open its card, stop it, see a done one leave

## What changed from the plan, and why

| Change | Why |
|---|---|
| With speech on, the question is said in the model's own reply, not as a separate notice. The tool's answer tells the model to say it once. | Tasks run inside the turn in this plan, so the reply is where Sosia speaks. Plan 30 adds a notice for tasks that run on their own. (Plan 30 didn't; plan 38 does.) |
| A clicked answer goes to the model as the owner's choice (`Conversation.chose`), but is not counted as words the owner said. | Approvals and the screen limit (plan 28) look at the owner's words. A click on a card must not widen either. |
| Stop on a card also halts the step under way, but only while that task is working. | A working task's work runs in Sosia's own turn, so stopping it means stopping that turn too. A task waiting on its app, or needing the owner, isn't the turn under way, so other work goes on (review). |
| An idle session does not go to sleep while an open task changed in the last ten minutes. | Going to sleep ends every task, and a quiet wait for another app is not the owner leaving. The limit stops a task the model forgot to finish keeping the microphone on for ever (review). Plan 37 removed the hold: sleep no longer ends a background task. |
| Failed has its own red ring and a "!" badge. | The plan listed five rings; failed needed to read differently from stopped. |
| Stopped and failed cards show Show and Clear. A needs-you card shows its answers, Show me and Stop this task. | Stopped and failed stay until cleared, so they need a Clear. A task waiting on the owner must still be stoppable without Esc twice (review). |
| A click elsewhere closes the card; a single Esc does not. | The overlay panel never takes keys, so it cannot hear Esc. Esc twice still stops everything. |
| A click on an icon or the card is the owner's input, and pauses a step under way as any input does. | SPEC §11: the owner's real input pauses the assistant. |
| Card buttons need the owner's real, fresh click, after the card has been open 400 ms; a card whose buttons, words or place change is armed afresh. | The same rule as the confirm card, so a click meant for something else cannot answer or stop a task (review). |
| The `task` tool is read-only and works after Stop. | It only changes Sosia's own board, never the screen, so Stop has nothing to guard there. |
| The started-by words come from the owner's recent words in code, not from the model. | The model could misquote them; the code has the real words. |
| The card is moved in to stay 8 pt inside the screen. | The island is always top centre, but six icons and a 320 pt card can reach about 1,030 pt across, wider than a 1,024 pt screen (review). |
| Show brings the task's app to the front, not one window. | In this plan a task knows its app, not its window. Plan 30 gives each task its window. |
| The turn note lists every task, not only open ones, and quotes each step. | So "how's it going?" can say what finished or stopped. Steps may quote another app's screen, so they are quoted as data (review). |
| Esc twice, Stop and sleep take every task away, rather than leaving stopped icons. | The session's tasks end with it. Stopped icons left behind would come back stale on the next wake (review). |
| No task starts after Stop. | A start racing Stop would leave a task holding the next session awake (review). |
| With replies on screen, the model is told not to repeat the question; its card opens by itself. A new question on the same task opens the card again. | The question would otherwise show twice; a follow-up question must reach the owner too (review). |
| A turn started by a click moves the "last two turns" window on. | Spoken approval words then age out after two turns, however the turns start (review). |
| Sosia's own pointer passes over the task icons and card. | They cover the top of the screen, where tabs and toolbars are; a step's click must land in the app (review). |

## Code review — 2026-12-20, against de16e18

### Fixes

- [x] [Correctness] The 400 ms arm is set only when a card opens (`Overlay.setJobs`, `openJob`). A card whose buttons change under the pointer can take a click meant for Stop as an answer. Re-arm when the open card's state, line, answers or place change, and on wake.
- [x] [Correctness] A clicked answer is not checked against the board (`Talk.jobClicked`). Send it only if the task still needs the owner and still offers that answer.
- [x] [Correctness] A click-started turn does not move the "last two turns" window, so spoken approval words outlive it (`Conversation`, `said: false`). Move the window on with an empty turn.
- [x] [Correctness] Sosia's own clicks can land on the task icons and card, which are now a large area at the top of the screen. Leave the task rects out of the hit area for Sosia's own pointer moves.
- [x] [Correctness] [Spec] Open tasks keep the session awake with no limit, and a needs-you card has no Stop. Cap how long open tasks hold off the idle sleep (10 minutes), give the needs-you card a Stop, and refuse `task start` after Stop.
- [x] [Correctness] With speech off, a follow-up question on the same task, or a question while another card is open, doesn't open its card. Open it when a task newly needs the owner or its question changes, unless the open card itself needs the owner.
- [x] [Correctness] The step and question go into every turn note unquoted, and may quote screen text. Quote them, as the title is.
- [x] [Spec] The small icons follow speech-off, not the pill. Key the size on the pill showing.
- [x] [Spec] With speech off the model is still told to say the question. The tool's answer follows the reply mode.
- [x] [Spec] Stop on a card halts whatever turn is running. Halt only while that task is working.
- [x] [Spec] Esc twice hides stopped icons until the next wake, when stale ones come back. Sleep clears the board.
- [x] [Spec] The card is only nearly kept on screen (about 1,030 pt at worst). Clamp it to the screen's width.
- [x] [Spec] Record in the table: Show brings the app forward, not one window; the turn note lists every task, not only open ones.
- [x] [Standards] Testable logic without tests: the auto-open rule (make it pure), the clicked answer's wording and guard, `chose` dropped during a confirm and its steer branch.
- [x] [Standards] `setPlan`'s doc comment was left above the new MARK; `watchPointer`'s doc misses the click monitor (move the monitor into its own function); `Tokens.Job.leave` is the leave animation, not the linger (rename `leaveFade`).
- [x] [Standards] Duplicated code: the ring's outer size (one `Tokens.Job.outer`), the button wrapping (one shared function, so measured and drawn heights can't drift), the dark ink on orange (a `Theme` value).
- [x] [Standards] The badge uses a string sentinel; use a small enum. The answer words go in `TalkWords`. The three-way tuple in `task(_:)` becomes plain lets. `JobBoard.job(_:)` is unused: delete it.
- [x] [Standards] `TaskAction` and `TaskUpdateState` sit beside the plan 17 `TaskList`: rename them `JobToolAction` and `JobToolState`.

### Not fixing

- Answering another app's AI by a card click before plan 30 — the owner picks the answer with their own click, so it is their decision; the model's typing step still goes through Safety. Plan 30 adds the Approvals kind for the other AI's own actions.
- Show finds an app with no bundle ID on the main thread, and drops an open failure — every task started by the tool has a bundle ID when the app was found; a failure to open is logged now (a small change), not said.
- A full board drops the oldest stopped or failed task — a new task matters more than an old one the owner left; done ones go first.
- Card buttons ignore VoiceOver activation — the same rule as the confirm row: only a real click counts.
- The icon cache is never pruned — at most a handful of app icons a session.
- Three parallel enums for the state — the Overlay boundary needs `JobLook`, and the tool's state is the allowed subset the schema lists.
- Two ways to name a task (`3` and `t3`) — the model's name and the overlay's id; one small parse.
- `Job.started` and `Job.startedBy` are not yet shown — kept for plan 30, where the task's session starts from the owner's words.
- The icon lookup is written twice — two lines in two modules.
