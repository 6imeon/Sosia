# OpenCode and Hermes as agents for Sosia

**Date:** 2026-12-26
**Question:** Can Sosia hand jobs to OpenCode and to Hermes, as it does to Claude Code, Codex and Grok Build?
**Short answer:** Yes, both. They speak the same protocol as Grok Build. OpenCode needs no account. Stopping Hermes needs care.

Read: their source ([OpenCode](https://github.com/anomalyco/opencode), [Hermes](https://github.com/NousResearch/hermes-agent),
both MIT) and their documentation. Tried: the real OpenCode 2.6.1 (17 December 2026) and the real Hermes 1.0.7 (18 December
2026), each in a home folder of its own, with a pretend model on this Mac. No account and no real model was used.

## What they are

| | OpenCode | Hermes |
|---|---|---|
| Maker | The OpenCode team | Nous Research |
| Program | `opencode`, in `~/.opencode/bin` | `hermes`, in `~/.local/bin` |
| Installer | `opencode.ai/v2/install` | `hermesagent.com/install.sh`. Python, Node and its own pages come with it: some minutes |
| Model | [Free ones without an account](https://opencode.ai/docs/zen/), its own plans, or any provider | Nous's own portal, or any provider. None until its set-up is done |
| How Sosia talks to it | `opencode acp` | `hermes acp` |
| Where the work happens | In that process | **In a background program, the gateway.** `hermes acp` is a window onto it |

Version 1 of OpenCode has the same name but can't be given words while it works. Sosia asks for version 2.

**OpenCode's free models aren't all private.** Its page says that some providers may keep what they are given and learn from
it while the model is free. The question before a job says so.

## What they can do for a job

| Need | OpenCode | Hermes |
|---|---|---|
| Steps | Its `todowrite` tool, off until `experimental.todo` is set | `plan` updates |
| A question | A form, with a field for the owner's own words | It has no question tool over ACP. It may end its turn with one |
| Auto mode | Everything runs. Only reading `.env` asks. **Nothing checks its commands** | Its own check asks about risky ones. Edits in the folder go, others ask |
| A no to a step | **Ends its turn.** Sosia begins another with the reason | It is told to stop and wait. Sosia tells it to go on without |
| New words while it works | `_session/steering`. Read at its next step | A prompt that begins `/steer` |
| Carrying on | `session/resume` in a new process | The same. It tells the whole conversation again first |
| A conversation that has gone | Error −32602 with the number | Error with `not_found` |
| Tokens | At the end of a turn, for that turn | At the end of a turn, for the conversation. The count begins again when the gateway does |
| Its conversations | A list of all, whatever the folder | Only those begun over ACP, and asking starts the gateway |
| A name for one | It makes its own | `/title` |
| Commits | Its own | Its own |

## Stopping

- **OpenCode** ends with its process. A command under way ended too.
- **Hermes doesn't.** With its window closed mid-command, the job went on: the command finished and the next one ran. With
  `session/cancel` sent first, it stopped at once, also when the window closed right behind it. So Sosia sends that first.
- The gateway isn't Sosia's to kill: the owner's other windows and bots may be using it. One started for a job ends itself
  after ten idle minutes.

## Things to take care of

| Risk | What to do |
|---|---|
| A gateway begun for a job would wake the owner's Hermes bots and timed tasks | `HERMES_SINGLE_QUERY_SESSION=1` begins one for conversations only. Tried: approvals still ask |
| The owner's MCP servers | OpenCode: a policy for the run keeps them out. Tried, with a control. Hermes: no way found for one run |
| A key in the shell's settings would be billed | Neither inherits any. Keys saved in the program still work |
| Hermes keeps memories and skills by itself | The brief asks it not to. That is a request, not a lock |
| Hermes says only that a turn failed, not why | Sosia names the likely reasons: its model's sign-in, or a limit |
| OpenCode waits at a limit, up to 15 minutes a time | When the wait is over two minutes, Sosia ends the job and says so. It can be carried on |
| OpenCode moves a command to the background after its timeout, ends its turn, and wakes when that is done. Sosia would call the job done | The brief asks for long commands in the foreground. A turn that ends with one running is followed by one more, to wait for it or not. Tried |
| OpenCode's helpers work on after its turn, and speak in the job's name | Off for a job. Tried |
| Hermes shows a command with its keys hidden when it asks | Nothing: what is hidden is a key. SPEC says so |
| Words that begin with a slash are commands to both | Sosia puts words before them |

## Not known

- How either does with a real model. That is for the owner to try.
- Hermes 1.1.1 and OpenCode 2.6.7, which came out in the last week.
