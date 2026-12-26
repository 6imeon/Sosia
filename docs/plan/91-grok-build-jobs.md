# Plan 91: the same with Grok Build

**Date:** 2026-12-26
**Goal:** "Get Grok to make me an app that shows the tide times" works as it does with Claude Code and Codex.
**Based on:** `docs/research/grok-build.md`, `docs/research/agent-harnesses.md` (step E), and plans 87 to 90. The owner asked
for it after plan 90.

## Design

| Decision | Choice | Why |
|---|---|---|
| Which agent | The one the owner names. Unnamed: Claude Code, else Codex, else Grok Build | As before, with one more |
| How it runs | The owner's own `grok agent stdio`, one process a job, with their plan's sign-in. A key's is refused. The question says that a model with a key of its own bills that key | A key would be billed, and Grok Build doesn't say when a model has one |
| Rules | Its auto mode, also when its own settings let everything through | "Always auto", in the owner's words |
| Fence | None of Sosia's | The usual ways to build an app and to install a package don't work inside it, and nothing can let them out. Claude Code has none either. The card says that it runs commands by itself |
| Steps, questions, new words | Its own | They work with Sosia's pretend model and don't depend on another |
| What is off | The owner's MCP servers (they start, but their tools can't be used; see 2.0's limit below), helpers, work for later, pictures and films, feedback, its telemetry and trace upload, other tools' hooks | The job is to build in one folder |
| A step it asks about | The same card as the others', by click, and only for that once. "Always" is never pressed | SPEC §11 |
| Commits | Its own, as Claude Code | It can write `.git` |
| A conversation open in a terminal | "Close it there first", as Claude Code | It keeps a list of those |
| The list | Those open, and those of the last hour. An open one is only "Open", another "Saved": whether it works can't be told | What it says |
| Opening one | `grok --resume` in Terminal | No link into its app was found |
| Logo | Its own, black by day and white by night, as its maker has it. From Lobe Icons 1.107.0 (30 November 2026, MIT) | The owner's word: the original look |
| Signing in | In Terminal, by the owner. Sosia says how | It isn't one of Sosia's own models |
| Dependencies | None | |

## Checklist

- [x] The line to the program is shared with Codex's, and can bring a long answer in its place
- [x] `GrokCli`: finding it, what it inherits, its sign-in, why it can't be used
- [x] `GrokJob`: start, steps, questions, steps left to the owner, new words, tokens, end, carrying on
- [x] The third agent: name, logo by day and night, start, trouble, opening
- [x] The list
- [x] `hand_over`, `agents` and the prompt name it
- [x] Tests with a pretend Grok, and one run of the real program against a pretend model
- [x] README, SPEC, notices, changelog, roadmap
- [x] Review and fixes, with plan 90's

## Changes while building

- **Found by running the real program through Sosia's own code**, against the pretend model: a step, a question answered in the
  owner's own words, a commit, tokens, the end, carrying on in a new process, a conversation that had gone, and the list.
  `GrokTryTests` does it again when `SOSIA_GROK_TRY` names a folder; it is skipped otherwise.
- **`--disallowed-tools` does nothing for `grok agent`**, though it is accepted. The job's profile does it: the pretend model
  was offered 12 tools and not 25.
- **What it left running ends with it**, as with Codex.
- **There are now two programs called `grok`, and both work.** `x.ai/cli/install.sh` gives 1.0.116, which this plan began
  with. X.AI's documentation names `x.ai/cli/unified/install.sh`, which gives 2.0.25 ("unified"). Its desktop app, "Grok
  Build", brings neither. Sosia refused 2.0 at first; the owner wanted both. They speak the same messages. What differs in 2.0:

  | What | In 2.0 | What Sosia does |
  |---|---|---|
  | A job's profile | Its list of tools to leave out is ignored | Turns helpers, feedback, goals, workflows, cloud agents, connectors, pictures and films off by variables, for both. Tools for later work have none; in the trials 2.0 didn't offer them |
  | The owner's MCP servers | Started whatever is set | `--deny "MCPTool(*)"`: every call to a tool of theirs is refused. **Reading the documents a server offers can't be turned off.** Kept, as it can read ordinary files too |
  | Tokens | Told at the end of a turn, not after each reply | Counts them then |
  | Tools' names | `Shell`, `TodoWrite`, `AskQuestion` | Reads both |

  `GrokTryTests` passes with the real 1.0.116 and the real 2.0.25, against the pretend model.

## Check by hand

Needs `grok`, signed in: plan 92's card installs it. The owner has the desktop app and a free plan.
On 26 December 2026 a job on it made a working app in nine minutes and 145k tokens, then reached the free plan's limit. The
card said so and kept "Carry on". It was in the list too.

1. "Get Grok to make an app called Reef that shows the tide." Does the card say Grok Build, with steps and tokens?
2. "Tell it to use green." Does it?
3. Esc twice half way, then "Carry on".
4. "Go back to Reef and add a dark mode."
5. Open `grok` in Terminal. "What's Grok working on?" Is it there? Click it.

## Code review — 2026-12-26, against 2b12842

### Fixes

- [x] [Correctness] "Don't allow" would have ended the whole job — Grok Build ends its turn at a no without a reason. The
  reason now goes with the no (its own `followup_message`). Tried with the real
  program and a rule that makes it ask: without the reason the turn was cancelled, with it the job went on
- [x] [Correctness] A default model with a key of its own bills that key, though the owner is signed in to a plan — it can't be
  found out from outside, so the question says it
- [x] [Correctness] After Sosia quit, the tokens began again from nothing — none are shown then
- [x] [Correctness] The list had only the first 30, so an open one could be missed — it reads on, up to ten pages
- [x] [Correctness] An answer of the wrong kind lost Codex's question — it stays, as with Grok Build
- [x] [Spec] A conversation not open in a terminal was called idle — "Saved", and that it can't be told
- [x] [Spec] The question for a job on the board didn't say how the agent works
- [x] [Spec] The list's words, README and the changelog left out open conversations, and that Grok Build comes after Codex
- [x] [Spec] Lobe Icons' licence wasn't in the app — it is, in `Resources/app/Licences`
- [x] [Standards] Names (`plan`, `set`), switches that a new agent must answer, and old comments

### Not fixing

- `AppServer` is Codex's word and Grok Build uses it too — the name fits both: a program that serves an app over a line
- The two jobs' own shells are alike — each follows its own program's messages, and these change apart
- One general list, or one table for name, maker and way — three agents don't need it yet
