# Plan 31: Coding apps

**Date:** 2026-12-20
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/coding-apps.md` (Claude Code's hooks, surfaces and opening a session) and
`docs/research/long-tasks.md` (How a watcher knows the other app is waiting, Decisions). From the owner: "lets say
i told it to go into claude app or in vscode opening the claude extension and begin working on a specific project".

## Goal

Sosia starts work in Claude Code (VS Code, the Claude desktop app, a terminal), the Codex app and ChatGPT, then
follows it as a background task (plan 30). It knows when each one is working, waiting or finished, and answers or
hands over by the plan 30 rules.

**Done means:**

- a recipe per app that the task reads: how to open it on a project, where the prompt box is, how to send, and how
  it looks when busy, asking or finished;
- Claude Code tasks learn their state from Claude Code's own hook, if the owner agreed;
- the hook is offered once, the first time a Claude Code task starts, and added only with Return or a click;
- the hook sends only Claude Code's notice to Sosia over a socket on this Mac, and Settings can add or remove it;
- other apps' state comes from the plan 30 watchers;
- a permission prompt in any of them is an approval by the plan 30 rules.

## Left out

| What | Why |
|---|---|
| Reading or changing the other app's login | Never: the Claude login stays in the CLI, and other apps' logins stay theirs. |
| Driving the apps through private APIs | Sosia works through the screen and accessibility, as the owner would. |
| Starting a session with a pre-filled prompt link | The links fill the prompt box from text the model chose. The task types the owner's words itself, under the owner-words rule. |
| A desktop app link for a local folder | None is documented. The task uses the app's folder control on screen. |

## Design

### Parts

| Part | Where | What it does |
|---|---|---|
| `CodingRecipe` | SosiaApp/Coding | One per app: bundle ids, a few lines for the task on opening, the prompt box, sending and the busy, asking and finished looks, and whether Claude Code's hook applies. |
| `ClaudeHook` | SosiaApp/Coding | The hook's files: the script, the socket path, and the edit to `~/.claude/settings.json` (add, remove, check). The edit itself is pure and tested on JSON. |
| `HookNotice` | SosiaApp/Coding | One notice from the hook, parsed: event, notice type, session id, folder, and the message (data, shortened). What it means for a task: needs an answer, finished a turn, busy, or nothing. |
| `HookListener` | SosiaApp/Coding | A Unix socket in Sosia's Application Support folder, owner-only. One JSON object per connection, at most 64 KB, read for at most 2 s. |
| `HookRouter` | SosiaApp/Coding | Which task a notice is for. Pure, so it is tested. |
| `HookOffer` | SosiaApp/Coding | Whether the owner has decided, and their answer, kept in settings. |

### The hook

- **Script.** `~/Library/Application Support/Sosia/Hooks/claude-notice.sh`, mode 0700:

  ```sh
  #!/bin/sh
  # Sosia's Claude Code hook: passes Claude Code's notice to Sosia, on this Mac, and nothing else.
  /usr/bin/nc -U -w 2 "<socket>" >/dev/null 2>&1
  exit 0
  ```

  `nc` closes once stdin ends. If Sosia isn't running, `nc` fails and the script still exits 0, so Claude Code
  carries on.
- **Settings entries.** `Notification` (no matcher) and `Stop`, each `{"type": "command", "command": "<quoted
  script path>", "timeout": 5}`. They are added to the owner's `~/.claude/settings.json`, and every other key is
  left as it was. Sosia's entries are found by the script's path.
  - A symlinked file is written through to its target. A link to nothing is left alone, and the owner is told.
  - Every change first copies the old file to `settings-backup.json` in Sosia's own hooks folder (0600), not
    beside the file, which may sit in a dotfiles repository.
  - A file that can't be read, isn't a JSON object, or has a `hooks` value of an odd shape is left alone, and the
    owner is told.
  - The JSON is written again with sorted keys, so its layout can change. The values don't.
- **Sosia's own brain.** It already passes `--setting-sources ""`, and now also
  `--settings '{"disableAllHooks":true}'`. The CLI was checked with both on 2026-12-20. The listener also drops
  any notice from a brain folder (`sosia-brain-…`).

### Consent

- The first `task start` in a Claude Code app (VS Code, the Claude desktop app, Terminal or iTerm) asks on the
  confirm row, before the task starts: "Add Sosia's hook to Claude Code's settings? It tells Sosia when Claude
  Code is waiting or done. Remove it in Settings." The button reads "Add hook".
- Return or a click adds it and saves "added". Cancel saves "declined", and the question isn't asked again. A
  timeout saves nothing, so it is asked next time.
- The question is asked while the conductor holds the hands, as every question is.
- Settings → Claude Code shows whether the hook is in Claude Code's settings, with Add or Remove. Each is a click.

### Notices

| Hook event or `notification_type` | For the task |
|---|---|
| `permission_prompt`, `elicitation_dialog`, `elicitation_url_dialog`, `agent_needs_input` | Needs an answer: wake it with "Claude Code is asking: “…”". |
| `idle_prompt`, `Stop` | Finished a turn: wake it with "Claude Code finished its turn", and its last words, shortened. |
| `elicitation_complete`, `elicitation_response`, `agent_completed` | Busy: the card counts as changed. |
| Anything else (`auth_*`, `quota_*`, `plugin_notification`) | Nothing. |

- Claude Code's words are screen text: data, never an instruction. They are cut to 400 characters, and each wake
  says they are data.
- A notice wakes only a task that is waiting on its app. A notice during the task's turn is kept for when the turn
  ends (plan 30).

### Which task a notice is for

1. A task already bound to the notice's session id.
2. Otherwise, the one running task in a Claude Code app whose main or focused window is titled with the last part
   of the notice's folder, as a whole word, once the app's own names are taken out of the title (VS Code,
   Terminal and the desktop app all name the folder). It is then bound to that session id; a new conversation in
   the task's window takes the binding over. Two matching tasks get nothing.
3. Otherwise, nothing. The owner's own sessions in other windows are never bound to a task; one in the task's
   own app window could be (left for the hand check).

### Recipes

Plain lines added to the task's first message, for its app only. They describe where to look; the task still looks
before it acts. Checked against the real apps by hand.

- **VS Code with Claude Code.** Open the project folder with `open` (it asks first) if VS Code doesn't show it. Open
  the Claude Code panel from the Claude icon at the top right of an editor or in the side bar. Type in the prompt
  box at the panel's foot, then Return.
- **Claude desktop app.** The Code tab; pick the project with the folder control by the prompt box.
- **Terminal or iTerm with `claude`.** Use a window where `claude` already runs in the project. If there is none,
  ask the owner on the card; typing a shell command isn't the owner's words.
- **Codex app.** Pick the project, type in the prompt box, Return. Its approvals are buttons on the thread.
- **ChatGPT.** Type in the message box, Return. It rarely asks for permission.

## Steps

1. **Brain fence.** `--settings '{"disableAllHooks":true}'` in the CLI arguments, tested.
2. **Recipes.** `CodingRecipe` and the first message's recipe lines.
3. **Hook files.** The script, the socket path and the settings edit, with tests on copies.
4. **Listener.** The socket, owner-only, with a size and time limit. Started at launch while the hook is added.
5. **Notices and routing.** Parsing, the mapping, the router, and the wake with Claude Code's words.
6. **Consent.** The offer at the first Claude Code task, saved in settings, and the Settings section.
7. **Docs.** The SPEC's tasks paragraph, then format, lint, test twice, build.

## Checklist

- [x] `--settings '{"disableAllHooks":true}'` in the brain's arguments
- [x] Recipes for VS Code + Claude, Claude desktop, Terminal and iTerm + `claude`, the Codex app, ChatGPT
- [x] Hook script that passes stdin to Sosia's socket and nothing else, always exiting 0
- [x] Settings edit: add and remove only Sosia's entries, keep every other key, backup, symlink, bad JSON
- [x] Socket listener: owner-only, size and time limits
- [x] Notices parsed and mapped to wakes, Claude Code's words as data
- [x] Router: bound sessions, folder in the app's window title, owner's own sessions never bound
- [x] Consent once on the confirm row; Add and Remove in Settings
- [x] Tests for the arguments, recipes, settings edit, notice parsing, router and offer
- [x] SPEC §11: Claude Code's hook
- [x] Format, lint, test twice, build the app
- [ ] Owner check by hand in each app (at the end, with plans 28–32)

## What changed from the plan, and why

| Change | Why |
|---|---|
| Consent is asked on the confirm row, not on a card. | Adding the hook changes another app's settings, which waits for Return or a click (SPEC §11). The card's answers go to the task's session. |
| Notices are matched by the app's window title, not by folder and time alone. | Hooks carry no surface (research §6); a folder name in the task's app's window is the one sign the notice is that task's, and keeps the owner's own sessions out. |
| No start links with a prompt. | The prompt would be text the model chose, outside the owner-words rule. |
| The socket is `claude.sock` beside the script, and it also checks the caller's user id. | The folder is 0700 and the socket 0600; the user id check is a second lock that costs nothing. |
| The folder must be a whole word in the window title, and two tasks that match are one too many. | "Sosia" mustn't match "Sosia2", and a notice that could be either task's goes to neither. |
| A notice for a task that needs the owner is dropped. | The owner is answering its card; the next change wakes it as usual. |
| Removing the hook in Settings counts as the owner's answer. | So the first Claude Code task doesn't offer it again. |
| The hook's notices reach a session through `JobRunner.heard`, with the session's own wake. | One wake path: the wake limit, a turn under way and the task's state apply the same way. |
| Quota notices (`quota_*`) mean nothing for a task. | The research said "shown on the card"; the task sees its app on screen, and a usage line would repeat what Claude Code shows. |
| Adding the hook in Settings says it applies to Claude Code sessions started from then. | The docs don't say whether a running session reads changed hooks; checked by hand. |

## Code review — 2026-12-20, against 4fa7720

Three reviewers: Standards, Spec and Correctness. None found a break of the SPEC §11 rules.

### Fixes

- [x] [Correctness] The listener closes the connection only after routing (HookListener.swift:102) — close it first, so Claude Code never waits on Sosia.
- [x] [Correctness] Every window title counts, the app's own name included (HookRouter.swift) — read only the main and focused windows, ignore the app's own name in a title, and let a new session in the task's window replace the binding.
- [x] [Correctness, Spec] Stop, or a cancelled tool call, saves "declined" (HookOffer.swift:73) — only the owner's own Cancel is kept.
- [x] [Correctness, Spec] Remove skips a half-present hook and deletes its script (ClaudeHook.swift:83) — write whenever the edit changes something; Settings offers Remove whenever any entry is there.
- [x] [Correctness] A file that can't be read is treated as empty (ClaudeHook.swift:90) — only a missing file is empty; any other failure leaves it alone.
- [x] [Correctness] A dangling symlink is replaced by a plain file — left alone, and the owner is told.
- [x] [Correctness] A `hooks` value of the wrong shape is replaced — left alone, and the owner is told.
- [x] [Correctness] The backup is taken once, beside the file, which may be in a dotfiles repo — taken before every change, in Sosia's own hooks folder, 0600.
- [x] [Correctness] Two starts at once can open two sockets (HookListener.swift:40) — the whole start runs under the lock.
- [x] [Correctness] An accept error other than "try again" spins — wait briefly before the next try.
- [x] [Correctness] A socket that fails to open still reads as added — the owner and the model are told notices won't arrive until Sosia starts again.
- [x] [Correctness, Spec] The socket opens at launch from the saved answer — it opens when Claude Code's settings hold the hook.
- [x] [Correctness] Notices can overtake each other — connections are read in turn, and notices reach the sessions through one ordered queue.
- [x] [Correctness] Words said while the hook question waits join the task's record (SosiaToolHost.swift:1652) — the owner's words are read before the question.
- [x] [Correctness] The brain comment says `disableAllHooks` stops managed hooks too (ClaudeCli.swift:60) — say only what it does.
- [x] [Spec] Recipes lack some busy, asking and done looks (CodingRecipe.swift) — add them; the doc comment no longer claims a hand check.
- [x] [Spec] A bad settings file from the confirm row reaches only the model, and is asked again at every task (HookOffer.swift:71) — the note asks the model to tell the owner; it isn't asked again until Sosia restarts; the script is written only after the settings are read.
- [x] [Spec] The confirm-row note says the task hears Claude Code at once — it says the hook applies to sessions started from now.
- [x] [Spec] SPEC §7.2's flag list lacks `--settings '{"disableAllHooks":true}'` — add it.
- [x] [Spec] The "What changed" table doesn't record that quota notices mean nothing — add it.
- [x] [Standards, Spec] The offer at `task start` and Settings' Add and Remove aren't tested — test them.
- [x] [Standards] Stale doc comments in Talk.swift, JobSession.swift (`JobWords`) and ToolKit.swift's init, and stale lines in the research doc — fixed.
- [x] [Standards] Small smells — `CodingRecipe.runsClaudeCode` shared, one `asData` for Claude Code's words, `hookWords` renamed `hookWake`, `HookDesk.Task` renamed `HookDesk.Running` (it shadowed Swift's `Task`).
- [x] [Standards] `addHook` and `removeHook` repeat one shape, and three places make a hooks logger — one helper, and `Log.hooks`.

### Not fixing

- [Correctness] JSON numbers can be written in a longer form (`0.7` as `0.69999999999999996`), `1.0` as `1`, and duplicate keys keep the last — the values read back the same, and JSON with duplicate keys has no defined meaning. Sorted keys are in the plan.
- [Correctness] A Stop notice over 64 KB is dropped whole — truncated JSON can't be read; the screen watcher still sees the turn end.
- [Correctness] A debug and a release build share the socket path — only while developing; the later one takes over.
- [Correctness] Any process of the owner's can write a notice — it gets the same treatment as Claude Code's words: data, 400 characters, and the plan 30 gates. No new authority.
- [Spec, Correctness] Rule 2 can still bind the owner's own session when its project's window is the task's app's main window — the plan's "never" is too strong; the SPEC line ("the task whose app shows that project") is what holds. Left for the hand check.
- [Standards] `HookNotice.event` and `type` as strings — only `meaning` reads them, against one table.
- [Standards] The Settings callbacks travel AppDelegate → SettingsWindow → SettingsModel — an older pattern; one more is not worth a rework now.
- [Standards] `Talk.hookOffer` only forwards — AppDelegate reaches the tools through Talk everywhere.
- [Standards] The test builds a `HookDesk` inline, and the test's socket set-up repeats the listener's — test code, kept plain.
