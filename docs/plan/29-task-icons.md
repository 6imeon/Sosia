# Plan 29: Tasks and task icons

**Date:** 2026-12-20
**Status:** planned.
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

- [ ] `Job` and `JobBoard`, with tests for order, the cap, needs-you needing a question and ageing out
- [ ] `task` tool: schema, start, update, done, stop, with argument tests
- [ ] Open tasks named in the turn note
- [ ] `JobIconView` with the five rings, in day and night, reduced motion respected
- [ ] Icons placed either side of the island, and of the pill when speech is off
- [ ] `JobCardView` with caret, kept on screen, buttons by state
- [ ] Icons and card added to the hit rects; other clicks pass through
- [ ] Needs-you: card opens by itself with speech off; spoken with speech on
- [ ] Done ticks then leaves; Clear; stopped and failed stay
- [ ] Stop on a card ends one task; Esc twice ends all
- [ ] `system.md` explains tasks
- [ ] Format, lint, test twice, build the app
- [ ] Owner check by hand: start a task in another app, see its icon, open its card, stop it, see a done one leave

## What changed from the plan, and why

| Change | Why |
|---|---|
