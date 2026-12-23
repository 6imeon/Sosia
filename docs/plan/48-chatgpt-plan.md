# Plan 48: ChatGPT on your plan

**Date:** 2026-12-23
**Status:** built, 2026-12-23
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
| How (changed, see below) | One `codex app-server` over stdin and stdout, kept running | Measured: ready in 30 ms, and it is what `ChildProcess` already does for Claude. |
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
| Training | One line by the row, shown before ChatGPT is chosen, with a button to ChatGPT's data controls | On a personal plan, screenshots may be used unless it is off (research §1). |
| The name Sosia gives itself | `sosia`, honestly | — |

### Changes while building

| Planned | Built | Why |
|---|---|---|
| One program kept running for everything | One for each conversation, task and research session | As with Claude. It starts in 30 ms, and stopping one can't touch the others. |
| Codex's tools switched off by a fixed list | The names this version has are asked for first | An unknown name stops it from starting. |
| The first copy found is used | The first that is ready | An old copy the owner forgot mustn't hide the ChatGPT app's. |
| — | A turn ends after 60 of the model's replies, 30 in research | Claude Code has the same limit. Codex has none. |
| — | A sign-in with an API key counts as signed out | It would bill the key and not the plan. |
| — | Signing in takes the connection up, unless the owner chose another meanwhile | As saving a key does. |
| — | The owner's `notify` program and skills are switched off too | `notify` is given each turn's words. |
| — | A conversation that got too long starts afresh, with the recap | Sleeping doesn't restart it, so it would stay too long. |
| — | Sosia warns at 90% | Codex reports the share used, and gives no warning. |

No new dependency: Codex is the owner's own program.

## The live gate, first

Before the rest is built, a small test on the owner's Go plan answers what isn't known:

1. A full-size screenshot: how long it takes, and whether small text can be read.
2. Ten things to click on a real screen: how many it hits, beside Opus on the same ten.
3. The real system prompt and all of Sosia's tools: does it use the right one, and speak before it acts?
4. The research fence again, checked by what happens on disk and not by what the model says.
5. How much of the 30 days this used.

### What it found (2026-12-23, Go plan, GPT-6 Luna, effort low)

Done on a made-up screen, so nothing of the owner's was sent.

| Question | Answer |
|---|---|
| A 1456 × 910 picture | First words in 1.8 s. All four small texts were read, one of them 9 px high |
| Ten things to click | 10 of 10, twice. Opus 5.5 at low also hit 10 of 10 |
| The real prompt and tools | It looked, then used the named control. It asked before deleting. It spoke only when a step hadn't worked |
| Speed of a step | First tool call 0.9 to 1.7 s; look, press and answer 3.5 s |
| The research fence | Asked to write a file, read one and run a command, it did none. Checked on disk. Web search worked in 5.2 s |
| Usage | About 1% of the 30 days for eight picture and tool turns and eight others |

If a later model misses clicks, Sosia leans on its named-control tools there, and Settings says the model is best for simple
tasks. It is still offered: the owner decides.

## Checklist

- [x] The live gate, with the numbers in the research.
- [x] `CodexCli`: find, start, environment, arguments, versions.
- [x] `AppServer`: requests, answers and notices over lines of JSON, in any order.
- [x] `CodexBrain`: prepare, send, steer, interrupt, shutdown; tools with pictures; several calls at once.
- [x] The guard, tested with a pretend server that runs a command.
- [x] `CodexConnection`: state, sign-in, models, usage, brains for talk, tasks and research.
- [x] The research fence, tested with a config that has two MCP servers.
- [x] Limit, sign-in and crash words.
- [x] The training line and its button.
- [x] Contract test: the messages and the fields Sosia uses, against the installed version's own schema (`SOSIA_LIVE=1`).
- [x] Codex's brain has the same tests as Claude's: words, pictures, batches, steering, stopping, restarting. Written for it, since each speaks its own protocol.
- [x] README, SPEC §7, roadmap.

## Hand tests (at the end)

1. Choose ChatGPT, wake Sosia, ask what is on the screen, then ask it to open an app and click something.
2. Talk over it, then press Esc twice while it works.
3. Start a background task and, meanwhile, ask it something else.
4. Ask for help in an app it has no guide for: it researches the app.
5. Let it sleep, wake it within the hour, and ask what you were doing.
6. Settings → Model → Open data controls goes to ChatGPT's data controls.
7. On a Mac where ChatGPT is signed out: Sign in opens the browser, and the row is ready once it is done.

## Code review — 2026-12-23, against ac31428

### Fixes

- [x] [Spec] Nothing showed that a research session on ChatGPT saves its guide, and the app fails one that doesn't. The
  live test now asks for it: searched, saved with four sources and reported done, in 27 s. Its instructions no longer
  say to use only Sosia's tools when it also has web search.
- [x] [Correctness, Spec] The guard skipped items of another conversation or an earlier turn. The program has only one
  conversation, so such an item now ends it as well.
- [x] [Correctness] The owner's `notify` program would have been given each turn's words. Off, with their skills. Checked
  that this version takes both settings.
- [x] [Correctness, Spec] A turn Codex refuses was called a crash and lost the conversation. It now fails in plain words
  and the conversation goes on. After a Stop it ends as stopped.
- [x] [Correctness, Spec] Every refused start was called "too old". Now only a request it doesn't understand is; a mistake
  in the owner's Codex settings is said as that. A program too old to list its features is now called too old.
- [x] [Correctness] The list of features counts only when it is whole, and its cache follows links to the program itself.
- [x] [Correctness] Lists that can't be read no longer pass as empty, and every page is read.
- [x] [Correctness] A failed step can't reach the next reply, whichever order Codex reports them in.
- [x] [Correctness] A sign-in finished late doesn't override a newer choice.
- [x] [Correctness] Small ones: the stop after too many replies is tied to its turn; a shutdown reaches a program still
  starting; a cancelled short read stops its program; a steer waits 3 s at most; a short-term rate limit isn't called the
  plan's limit.
- [x] [Spec] A conversation too long for ChatGPT told the owner to let Sosia sleep, which doesn't help. It starts afresh.
- [x] [Spec] SPEC §11 said everything goes to Anthropic. It goes to the maker of the model in use.
- [x] [Spec] The training line shows before ChatGPT is chosen, not after.
- [x] [Spec] Two messages in one reply no longer run together when spoken.
- [x] [Spec] A failure without a code on a used-up plan gives the limit's words.
- [x] [Spec] Sign-in goes on to the next copy when one can't offer a page.
- [x] [Spec, Standards] Tests: the eight that Claude's brain had and this one lacked, the owner's two MCP servers, the choice
  between copies, model pages, usage, the sign-in button, and the contract test by field.
- [x] [Standards] Research conversations work in the empty folder, not the shared temporary one.
- [x] [Standards] Shared: which sends may run, a used-up limit's words, and starting an isolated Codex. What a fence allows
  is asked of the fence. Signing in and updating are one value each.
- [x] [Standards] Names, source notes, stale comments and docs.

### Not fixing

- A research session still gets the owner's own global Codex instructions (`AGENTS.md`). Codex has no setting for it. They
  are the owner's own words, and add no tool.
- One shared lane for tool calls in the Codex and Claude Code brains. Stop depends on both, each works and is tested, and
  the API brains don't use it.
- Moving `CodexSession`'s reading of models and usage to other files, and one place for the 60 replies: small, and clear as
  they are.
- A real sign-in in the browser wasn't tried: the owner is signed in. Hand test 7.
