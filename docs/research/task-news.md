# Research: task news

Date: 20 December 2026. For plan 38.

## What the owner saw

The owner asked Sosia to do something in Blender as a background task. It finished, and Sosia said nothing. Asked
about it, Sosia said it doesn't receive updates, so the owner had to look for themselves.

## Why

| Finding | Where |
|---|---|
| A finished task only ticks on its card, then the card leaves after 3 s. Nothing is said. | `JobDesk.linger`, plan 29 |
| Plan 29 said "with speech on, Sosia says the question" and left a notice for tasks that run on their own to plan 30. Plan 30 never added it. | `docs/plan/29-task-icons.md`, "What changed" |
| The conductor's turn note lists only the tasks on the board. Once a done card has left, the next turn knows nothing of it, so the model says it has no news. | `SosiaToolHost` turn note, `JobBoard.line` |
| The `task` tool tells the model "the turn note lists open tasks" and "never wait or look just to watch a task". It never says Sosia hears when one ends. | `ToolSchemas` |
| Blender draws its own interface, so accessibility sees few of its changes. The watcher falls back to a small window picture every 3 s. A change counts as settled after 2 s of quiet, which is less than the gap between pictures. During a render every picture differs, so the task is woken about every 3 s. Each wake is a model turn, and after 60 the task fails with "ran too long". | `JobWatcher`, `ChangeSettler`, `JobSession.wakeLimit` |

The research for plan 28 (`long-tasks.md`) already asked for this: "It shows on the counter and in the panel, and
Sosia says it out loud if speech is on."

## What to do

1. **Say the news.** When a task's own session (or a research session) reports done, failed or needs you while
   Sosia is awake, Sosia says one short line, in its own words, not the model's: "Render in Blender is done.",
   "Render in Blender failed.", "Render in Blender needs you: Which file?". It shows the same words on the island.
   With replies on screen it only shows them.
2. **Not over anything.** The line waits while Sosia is talking, a turn is under way, the owner is speaking, or a
   step waits for Return. It is said at the next quiet moment. If the owner starts a turn first, the model gets it
   in that turn's note, to say briefly.
3. **The model knows.** The next turn's note carries the news, whether or not it was said yet, until the model has
   answered a turn that carried it (the way plan 36's wake note works). The `task` tool says that Sosia tells the
   owner the news itself.
4. **Only a task's own news.** The conductor's own `task done` or `update` comes from the owner's words, and its
   reply already covers it, so it isn't news.
5. **Asleep.** While dozing (plan 37) the card opens by itself, and the wake note says where each task is. No line
   is said asleep.
6. **Pictures settle slower.** A change seen only in a picture waits for twice the picture gap (6 s) without
   another change, so the next picture has to look the same. Accessibility changes keep the 2 s wait.

## Left out

| What | Why |
|---|---|
| The model writing the news line | It would cost a turn on the owner's Claude plan for every task event, and add seconds. Fixed words are instant. |
| A system notification | Sosia's island is the place for its news; the owner hasn't asked for Notification Centre. |
| Watching work Sosia started in its own turn without a task | The model is told to start a task for long work in another app. Nothing watches a step once its turn ends. |
