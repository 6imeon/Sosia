# Plan 30: Background tasks

**Date:** 2026-12-20
**Status:** planned.
**Based on:** `docs/research/long-tasks.md` (The hard limit, Shape, Answering the other app's AI, Hands while tasks
wait, Decisions).

## Goal

Tasks run on their own while Sosia does other things. Each task has its own brain session. A local watcher keeps
an eye on the task's window without calling the model, and wakes the task when something changes. Only one task
uses the mouse and keyboard at a time, the owner comes first, and a background task acts only once the owner has
been idle for a few seconds.

**Done means:**

- each task runs in its own fenced `claude -p` session, with the same flags as the conductor's;
- a watcher per task wakes it on an accessibility change or when its window picture settles after a change;
- a hands lock gives one task, or the conductor, the mouse and keyboard at a time; the conductor goes first;
- a background task acts only after the owner has been idle for 4 s: it switches to its window, acts and
  switches back; owner input pauses it at once;
- a task answers the other app's AI only from the owner's words, and records which words it used;
- anything the owner's words don't cover goes to needs-you;
- the other AI's permission prompts are approvals, under a new Approvals kind, "Another app's AI asks to do
  something", which defaults to Always ask;
- at most three tasks run at once; usage is shown when it gets high;
- Esc twice stops every task and the conductor, locally.

## Left out

| What | Why |
|---|---|
| App-specific ways to start and read coding apps | Plan 31. This plan uses the accessibility observer and window pictures. |
| The Claude Code hook | Plan 31, with consent. |
| Acting in the background without focus | The owner chose "wait until idle". Background access stays limited to reading. |

## Steps

1. **Sessions.** `JobRunner` starts a `ClaudeCodeBrain` per task with its own MCP tool host. The task's system
   prompt adds its goal, its app and window, and the owner's words that started it. Sessions close when the task
   ends. The conductor stays as it is.
2. **Tool host per task.** A task's host has the acting and looking tools, not the conductor-only ones (replies,
   transcript, pace, task). Its acting steps go through the same rules, confirm gate and log.
3. **Hands lock.** `HandsLock` in Safety: a queue with the conductor first. A task asks for the hands before any
   acting step and gives them back after the step settles. Stop and the owner's input release it at once.
4. **Idle rule.** A background task's request waits until `InputWatcher` has seen no owner input for 4 s. It then
   notes the front app and window, brings its own window forward, acts, and puts the owner's window back.
5. **Watchers.** `JobWatcher`: an `AXObserver` on the task's app (value changed, element created, window
   created); and a `desktopIndependentWindow` picture every 3 s, compared locally, waking the task once a change
   has settled (the plan 16 settle rule). No model call while nothing changes.
6. **Answers.** Before a task answers the other AI, it must name the owner's words it relies on. Sosia checks
   the words are in the owner's record for that task. Without them, the task goes to needs-you with the
   question. The card shows the answer and the words.
7. **Approvals kind.** `Approvals` gains `otherAI`, "Another app's AI asks to do something", default Always ask.
   Deletes, installs, network, money and secrets always ask, whatever the setting.
8. **Limits.** Three tasks at most. Usage from the CLI's results is summed per wake; past a threshold the island
   says so and new tasks ask first.
9. **Stop.** Esc twice ends every session and releases the lock. A card's Stop ends that one session.

## Checklist

- [ ] `JobRunner` starts and ends a fenced session per task
- [ ] Task tool hosts with the acting and looking tools only
- [ ] `HandsLock` with the conductor first, tested
- [ ] Idle rule: 4 s with no owner input, switch, act, switch back; input pauses
- [ ] `JobWatcher`: accessibility observer and settled window pictures, no model calls while idle
- [ ] Answers carry the owner's words, checked; otherwise needs-you
- [ ] Approvals kind for another app's AI, default Always ask, hard cases always ask
- [ ] Three tasks at most; high usage shown
- [ ] Esc twice ends all sessions; a card's Stop ends one
- [ ] Tests for the lock, the idle rule's timing, the answer check and the Approvals kind
- [ ] Format, lint, test twice, build the app
- [ ] Owner check by hand: two tasks wait while Sosia talks; one acts only when the owner is idle

## What changed from the plan, and why

| Change | Why |
|---|---|
