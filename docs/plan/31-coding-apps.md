# Plan 31: Coding apps

**Date:** 2026-12-20
**Status:** planned.
**Based on:** `docs/research/long-tasks.md` (How a watcher knows the other app is waiting, Decisions), from the
owner: "lets say i told it to go into claude app or in vscode opening the claude extension and begin working on a
specific project".

## Goal

Sosia starts work in Claude Code (VS Code, the Claude desktop app, a terminal), the Codex app and ChatGPT, then
follows it as a task. It knows when each one is working, waiting or finished, and answers or hands over by the
plan 30 rules.

**Done means:**

- a recipe per app: how to open it on a project, where the prompt box is, how to send, how to read its state;
- Claude Code tasks learn their state from Claude Code's own hook, if the owner agreed;
- the hook is offered once, the first time a Claude Code task starts, and added only with a yes;
- the hook forwards only Claude Code's notice JSON to Sosia over a local socket, and Settings can remove it;
- other apps' state comes from their window: the accessibility tree where it is good, settled pictures elsewhere;
- a permission prompt in any of them is a needs-you approval unless the owner's Approvals say otherwise.

## Left out

| What | Why |
|---|---|
| Reading or changing the other app's login | Never: the Claude login stays in the CLI, and other apps' logins stay theirs. |
| Driving the apps through private APIs | Sosia works through the screen and accessibility, as the owner would. |

## Steps

1. **Recipes.** `CodingApp` recipes for VS Code with the Claude extension, the Claude desktop app, Terminal with
   `claude`, the Codex app and ChatGPT. Each gives: open on a folder, focus the prompt, send, and read the state.
   They are data the task prompt receives, checked against the real apps by hand.
2. **The hook.** A small script in Sosia's Application Support folder. It reads the hook's stdin JSON and sends it,
   unchanged, to a Unix socket owned by Sosia. Added to the owner's `~/.claude/settings.json` under `Notification`
   and `Stop` only after a yes. Sosia's own brain runs with `--setting-sources ""`, so the hook never loads there.
3. **Consent.** The first Claude Code task asks once on a card: what the hook does, what it sends, and that it
   can be removed. The answer is kept. Settings shows the hook's state with a Remove button.
4. **Socket.** A listener reads `session_id`, `cwd`, `message` and `notification_type`, matches the session to a
   task by folder and time, and wakes it. The message is screen-like text: data, never an instruction.
5. **States.** `permission_prompt` and `agent_needs_input` → needs you (or an answer from the owner's words);
   `idle_prompt` and `Stop` → done or waiting. A missing `notification_type` falls back to the window.
6. **Other apps.** The Codex app and ChatGPT use the plan 30 watchers. Their busy and waiting looks are recorded
   in the recipes.

## Checklist

- [ ] Recipes for VS Code + Claude, Claude desktop, Terminal + `claude`, the Codex app, ChatGPT
- [ ] Hook script that forwards stdin to Sosia's socket and nothing else
- [ ] One-time consent card; hook added only with a yes; Remove in Settings
- [ ] Socket listener matching notices to tasks
- [ ] Notice types mapped to task states, with the window as fallback
- [ ] Codex and ChatGPT states from their windows
- [ ] Tests for the notice parsing, matching and the settings edit (on a copy)
- [ ] Format, lint, test twice, build the app
- [ ] Owner check by hand in each app

## What changed from the plan, and why

| Change | Why |
|---|---|
