# Plan 48: ChatGPT on your plan

**Date:** 2026-12-23
**Status:** planned, after plan 47
**Based on:** `docs/research/openai-and-any-model.md` §1–§4

## Goal

Sosia runs on the owner's ChatGPT subscription, and does there what it does on the Claude plan.

**Done means:** with "ChatGPT, on your plan" chosen, each of these works as it does on Claude Code.

| On the Claude plan today | On the ChatGPT plan |
|---|---|
| Talking, looking, pointing, clicking, typing, drawing | Sosia's tools as `dynamicTools` |
| Pictures from tools and in turns | `inputImage` and `image` items |
| Steering, barge-in, Stop | `turn/steer`, `turn/interrupt` |
| Remembering across sleep; the recap after a restart | The process is kept; a new one gets the recap |
| Background tasks | Each has its own isolated thread |
| Research sessions with web search | The second fence (research §3.2) |
| The models and efforts the account has | `model/list` |
| Plan usage, and the limit said in plain words | `account/rateLimits` |
| Not installed, signed out, too old: said plainly | `account/read`, and starting the program |

## Design

| Question | Choice | Why |
|---|---|---|
| How | One `codex app-server` over stdin and stdout, kept running | Measured: ready in 30 ms, and it is what `ChildProcess` already does for Claude. |
| Which program | `~/.local/bin`, Homebrew, then the one inside the ChatGPT app | One the owner installed themselves comes first. |
| Its version | Tried, not only compared: a start that refuses the isolated thread is "too old" | The app ships test versions, and their numbers say little. |
| Conversations and tasks | `isolatedDynamicTools`, with Codex's own tools also switched off by flag | Two fences. The first alone wasn't measured. |
| If the isolated thread is refused | Sosia doesn't start on it, and says so | Never fall back to a thread with a shell. |
| Research | A normal thread: web search on, no environment, read-only, every MCP server in the config off by name | The isolated one has no web search. |
| The owner's MCP servers | Names only, from `config/read`, on each start; their keys and settings are never kept or logged | They must be named to be switched off. |
| A guard on both | A command, file change or MCP call in any turn stops the turn and fails it | If a new version brings a tool back, Sosia notices. |
| Requests for approval from Codex | Always declined | Only Sosia's own gate approves. |
| The environment | An allowlist; no `OPENAI_*` | A key there would bill the key and not the plan. |
| Sign-in | A button. Codex makes the web address, Sosia opens it, and Codex finishes the sign-in | Sosia never sees the token (SPEC §11). |
| The email in `account/read` | Never read, kept or logged | As with Claude. |
| History | `ephemeral`, and history off | Nothing said or seen is written to disk. |
| Training | One line by the row, with a button to ChatGPT's data controls | On a personal plan, screenshots may be used unless it is off (research §1). |
| The name Sosia gives itself | `sosia`, honestly | — |

No new dependency: Codex is the owner's own program.

## The live gate, first

Before the rest is built, a small test on the owner's Go plan answers what isn't known:

1. A full-size screenshot: how long it takes, and whether small text can be read.
2. Ten things to click on a real screen: how many it hits, beside Opus on the same ten.
3. The real system prompt and all of Sosia's tools: does it use the right one, and speak before it acts?
4. The research fence again, checked by what happens on disk and not by what the model says.
5. How much of the 30 days this used.

If Luna misses clicks, Sosia leans on its named-control tools there, and Settings says the model is best for simple
tasks. It is still offered: the owner decides.

## Checklist

- [ ] The live gate, with the numbers in the research.
- [ ] `CodexCli`: find, start, environment, arguments, versions.
- [ ] `AppServer`: requests, answers and notices over lines of JSON, in any order.
- [ ] `CodexBrain`: prepare, send, steer, interrupt, shutdown; tools with pictures; several calls at once.
- [ ] The guard, tested with a pretend server that runs a command.
- [ ] `CodexConnection`: state, sign-in, models, usage, brains for talk, tasks and research.
- [ ] The research fence, tested with a config that has two MCP servers.
- [ ] Limit, sign-in and crash words.
- [ ] The training line and its button.
- [ ] Contract test: the shapes Sosia uses, against the installed version's own schema (`SOSIA_LIVE=1`).
- [ ] `Brain` tests shared by every brain, run on Codex's.
- [ ] README, SPEC §7, roadmap.

## Hand tests (at the end)

1. Choose ChatGPT, wake Sosia, ask what is on the screen, then ask it to open an app and click something.
2. Talk over it, then press Esc twice while it works.
3. Start a background task and, meanwhile, ask it something else.
4. Ask for help in an app it has no guide for: it researches the app.
5. Let it sleep, wake it within the hour, and ask what you were doing.
