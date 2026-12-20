# Coding apps: Claude Code hooks, surfaces and opening a session

**Date:** 2026-12-20
**For:** plan 31 (coding apps).
**Sources:** the Claude Code docs, read on 2026-12-20: the hooks reference (`code.claude.com/docs/en/hooks`), the
VS Code settings page, the desktop page, the CLI reference, the env-vars page and the deep-links page. Also
`claude --help` from the installed CLI (2.1.286).

## What we need to know

Plan 31 lets a background task (plan 30) work in Claude Code and know when Claude Code is busy, waiting for an
answer, or finished. Claude Code's own hooks can tell Sosia this directly. The questions:

1. What a hook entry in `~/.claude/settings.json` looks like.
2. What the `Notification` and `Stop` hooks receive on stdin.
3. Which Claude Code surfaces run the owner's hooks.
4. How a hook fails, and how to make sure it never gets in Claude Code's way.
5. How to keep the hook out of Sosia's own brain sessions.
6. Whether a hook can tell which surface it ran in.
7. How to open a Claude Code session on a folder from outside.

## Findings

### 1. The settings entry

Settings hold event → matcher group → handlers. A command handler has `type`, `command` and an optional
`timeout` in seconds.

```json
{
  "hooks": {
    "Notification": [{ "hooks": [{ "type": "command", "command": "<script>", "timeout": 5 }] }],
    "Stop": [{ "hooks": [{ "type": "command", "command": "<script>", "timeout": 5 }] }]
  }
}
```

- `Notification` takes an optional `matcher` on the notice type. Leaving it out runs the hook for every type.
- `Stop` has no matcher. A matcher there is ignored.
- In an interactive session, hooks wait until the folder's workspace trust prompt is accepted. This includes hooks
  in the owner's own `~/.claude/settings.json`.

### 2. What the hooks receive

Every hook gets `session_id`, `transcript_path`, `cwd` and `hook_event_name` (and some others).

**Notification** adds `message`, an optional `title` and `notification_type`. The documented types:

| Type | What it means for a task |
|---|---|
| `permission_prompt` | Claude Code asks to do something. Needs an answer. |
| `elicitation_dialog`, `elicitation_url_dialog` | An MCP server asks a question. Needs an answer. |
| `agent_needs_input` | Claude Code waits for the owner. Needs an answer. |
| `idle_prompt` | Claude Code has been idle at its prompt. Waiting for the next instruction. |
| `agent_completed` | A sub-agent or background agent finished. |
| `elicitation_complete`, `elicitation_response` | A question was answered. Back to work. |
| `auth_success`, `auth_storage_failure` | Login events. Ignored: Sosia never touches the login. |
| `quota_auto_resume_fired`, `quota_auto_resume_stale`, `quota_auto_resume_disabled` | Usage limits. Ignored: the task sees the app on screen. |
| `plugin_notification` | A plugin's notice. Ignored. |

`permission_prompt` fires only after the prompt has waited about **six seconds**. In the desktop app and VS Code,
where permission requests go through the SDK's `canUseTool`, the timing differs. So the window is still the fast
signal; the hook is the sure one.

**Stop** adds `stop_hook_active`, `last_assistant_message` (the text of Claude's final reply), `background_tasks`
and `session_crons`. Stop does not fire when the user interrupts.

### 3. Surfaces

"Hooks run in the terminal, IDE extensions, the Desktop app, and cloud sessions." Cloud sessions don't read the
local `~/.claude/settings.json`. The VS Code page says the extension shares hooks with the CLI through
`~/.claude/settings.json`. The desktop page shows local sessions reading that file but doesn't name hooks
outright. **We check the desktop app by hand.**

### 4. Failure and timeouts

| Event | Exit code | Effect |
|---|---|---|
| Notification | any | Ignored. A Notification hook can't block anything. |
| Stop | 2, or JSON `decision: "block"` | Claude keeps going. **The hook must never do this.** |
| Stop | 0, or another non-zero code | Claude stops as normal. |

- When a hook fails or times out, Claude Code carries on (unless the handler sets `onFailure: block`, which we
  never do).
- The default timeout is 600 seconds. Ours sets 5.
- Hooks run with the owner's full permissions. The script must do one thing only.

So the script reads stdin, passes it to Sosia's socket with a short timeout, prints nothing and **always exits
0**. If Sosia isn't running, the socket is missing, the send fails, and Claude Code carries on.

### 5. Keeping the hook out of Sosia's brain

Sosia's brain already runs `claude` with `--setting-sources ""` (see `claude-code-brain.md`), so it loads no user
settings and no user hooks. The docs also give `--settings '{"disableAllHooks": true}'`, which wins over project
and local settings. Plan 31 adds it as a second guard. `--bare` also skips hooks, but it never reads the login,
so it can't be used.

As a third guard, the listener drops any notice whose `cwd` is inside Sosia's own brain folders.

### 6. Telling the surface apart

There is none. No environment variable or stdin field names the surface. `CLAUDE_CODE_REMOTE` is set only in
cloud sessions. Sosia matches a notice to a task by `cwd` instead (plan 31: the folder's name in the task's window title), and knows the surface from the task.

### 7. Opening a session from outside

| Surface | How | Notes |
|---|---|---|
| VS Code | `vscode://anthropic.claude-code/open?prompt=…` | Opens a Claude tab in the **focused** VS Code window. The prompt is filled in, not sent. No folder parameter, so open the folder in VS Code first. |
| Terminal | `claude-cli://open?cwd=<path>&q=<prompt>` | Opens a new terminal window in that folder. The prompt is not sent. The link works only after an interactive session has run on this Mac. |
| Desktop app | none documented for a local folder | Use the app's Project folder control, on screen. `claude://` links are only for SSH sessions. |

None of them sends the prompt. That suits Sosia: sending is a separate step the task takes. Even so, the prompt
text must still pass the owner-words rule (plan 30), whichever way it gets into the box.

## What this means for plan 31

- **Hook script.** `/bin/sh`, in Sosia's Application Support folder. It sends stdin to a Unix socket with
  `/usr/bin/nc -U -w 2` and always exits 0. The entries use a 5-second timeout, with `Notification` (no matcher)
  and `Stop`.
- **Settings edit.** Merge the two entries into `~/.claude/settings.json` and leave every other key alone.
  Removing the hook takes out only Sosia's entries, found by the script path. Write to a temporary file, then
  swap it in. Keep a backup the first time.
- **Consent.** Asked once (plan 31 moved this to the confirm row). Settings shows it and can remove it.
- **Listener.** A Unix socket in Sosia's Application Support folder, readable only by the owner (`0600`). One JSON
  object per connection. Unknown or malformed input is dropped. `message`, `title` and `last_assistant_message`
  are screen-like text: data, never instructions. They are shortened before a task sees them.
- **Matching** (superseded: plan 31 matches the folder's name in the task's window title; see its Design). A notice goes to the running coding task whose folder equals `cwd`, or contains it. If there are
  several, the most recent one wins. A notice from Sosia's own folders, or one that matches no task, is dropped.
- **States.**
  - `permission_prompt`, `elicitation_dialog`, `elicitation_url_dialog` and `agent_needs_input` wake the task to
    answer: needs-you by default.
  - `idle_prompt` and `Stop` wake the task to check whether the work is done.
  - `elicitation_complete`, `elicitation_response` and `agent_completed` mark the app busy.
  - The rest are ignored.
- **Opening.** VS Code: open the folder, then the deep link without a prompt, then type the owner's words.
  Terminal: the deep link with `cwd`, then type. Desktop app: on screen. Codex and ChatGPT: open the app, then
  type.

## Not checked yet

- Whether the desktop app runs the owner's hooks. Checked by hand at the end.
- The exact busy and waiting looks of the Codex app and ChatGPT. The plan 30 watchers handle both without a
  recipe, so the recipes describe them in words for the task prompt.
