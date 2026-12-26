# Grok Build as an agent for Sosia

**Date:** 2026-12-26
**Question:** Can Sosia hand jobs to Grok Build as it does to Claude Code and Codex?
**Short answer:** Yes. It needs less from Sosia than Codex does.

Read: its [public source](https://github.com/xai-org/grok-build) (Apache-2.0), its guide in that source, and
[its documentation](https://docs.grok.com/build/overview). Tried: the real `grok` 1.0.116 (17 December 2026), and later 2.0.25, with an empty
settings folder and a pretend model on this Mac. It was never installed, and no account was used.

## What it is

| | |
|---|---|
| Name | Grok Build. It [was Cursor](https://grok.com/news/cursor-is-now-grok-build) until 30 November |
| Program | `grok`, in `~/.grok/bin`. Signed by X.AI Corporation |
| Sign-in | `grok login`, in the browser. A stored sign-in wins over an API key |
| How Sosia talks to it | `grok agent --no-leader stdio`: the [Agent Client Protocol](https://zed.dev/acp/agent/grok-build) (ACP), JSON-RPC, one object a line |

## What it can do for a job

| Need | How | Tried |
|---|---|---|
| Steps | Its own list (`todo_write`) comes as `plan` updates | Yes |
| A question, and waiting | `x.ai/ask_user_question`. The owner's own words go in as "Other" with a note. It gives up after 30 minutes unless told not to | Yes |
| Auto mode | `_meta.autoMode`. A second look by the model at each command | Yes |
| A step it finds risky | Refused, and the agent is told why. It does without, or asks | Yes |
| New words while it works | `x.ai/interject`. Read at its next step, also when they come with its last words | Yes |
| Carrying on | `session/resume` in a new process. Nothing is said again | Yes |
| A conversation that has gone | Error with `FS_NOT_FOUND` | Yes |
| Tokens | After each reply, with what was read from its cache apart | Yes |
| Commits | It can write `.git` | Yes |
| Stop | Ends at once; the command it was running ends too | Yes |
| A name | `x.ai/session/rename` | Yes |
| The list | `session/list` has every folder's, with titles. `~/.grok/active_sessions.json` has those open in a terminal | The first |
| Whether one is at work | Not told to others | |

## What needs care

| Finding | What Sosia does |
|---|---|
| It reads the hooks and MCP servers of Claude Code, Cursor and Codex too. Sosia's own Claude Code hook would run in it | Switched off by its own variables |
| The owner's MCP servers start with each conversation | A job's profile leaves out the two tools that reach them. The servers still start |
| It can make itself work for later, send its maker feedback, make films, start helpers | 1.0: left out by the same profile. 2.0: by variables (plan 91) |
| An API key in its settings or in a variable would bill the key | Only the plan's sign-in will do. No key is passed on |
| Its fence (`--sandbox workspace`) keeps writing to the folder and lets the network through. Nothing lets a step past it. `swift build` and `npm install` write elsewhere, and `swift build` makes a fence of its own, which macOS doesn't allow inside another | Not used. The card says so. The owner's own setting still counts |
| In July it was [found to upload whole repositories](https://thenextweb.com/news/grok-build-uploaded-entire-git-repositories-secrets). Its maker stopped it | Its trace upload and telemetry are off in a job. The owner should know that their code goes to X.AI, as with any agent |
| It changes fast: a second program called `grok` came out this month | What Sosia needs is checked when it says hello |

## Not known

- Which plans include it, whether these runs count as the owner's own use, and what its terms say of being started by another
  program. The documentation doesn't say.
- How it says that a plan is used up. One code covers that and too many requests.
- Anything with a real account.

## Added on 26 December 2026

| Question | Answer |
|---|---|
| Does it need a paid plan? | No. [Its documentation](https://docs.grok.com/build/overview) gives a free account limited use, without a number, and ties neither `grok agent stdio` nor the auto mode to a plan. Not tried |
| Does the desktop app bring `grok`? | No: the two install apart |
| Which `grok`? | `x.ai/cli/install.sh` gives 1.0.116. The "unified" build, 2.0.25, from `x.ai/cli/unified/install.sh`, is another program and the one its documentation names. Both work: plan 91 has what differs |
