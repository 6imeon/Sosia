# Plan 88: the same with Codex

**Date:** 2026-12-26
**Goal:** "Get Codex to make me an app that shows the tide times" works as it does with Claude Code. "What's Codex working on?"
is answered as far as Codex says.
**Based on:** `docs/research/agent-harnesses.md`, step D, and plan 87. The owner asked for the next agent on 26 December,
a week early.

## Found out first

Tried with the `codex` inside the ChatGPT app (0.180.0-alpha.5.1), in an empty settings folder and against a pretend model on
this Mac. The owner's account, plan and conversations weren't touched.

| Question | Answer |
|---|---|
| Does it list its steps? | Not with the newest model: that has no plan tool. Tools of Sosia's own (`dynamicTools`) work, and are still there after a restart |
| Does it ask, and wait? | Its own question tool doesn't wait. One of Sosia's does: 48 seconds were no trouble |
| Is there an auto mode? | Yes: `approvalPolicy: on-request` with `approvalsReviewer: auto_review`. What its fence stops goes to a reviewer of its own |
| What is the fence? | macOS itself. It writes in its folder and the temporary folders only. No network, no server on this Mac |
| `git commit`? | The fence stops it (`.git` can't be written). It asks its reviewer |
| New words while it works? | `turn/steer` |
| Carrying on? | `thread/resume` in a new process. The count of tokens goes on by itself |
| Tokens? | `thread/tokenUsage/updated` after each reply, for the whole conversation |
| Its number? | Codex gives it. Sosia can't choose it as with Claude Code |
| What do others run? | A second Codex sees every saved conversation, but calls them all `notLoaded`. Their last turn tells: one without an end is still going. Working and waiting look the same |
| A live state? | Only from Codex's shared server, which only the terminal's Codex starts, over a WebSocket on a file. Apple's networking can't open one. Left out |
| Opening one | `codex://threads/<number>` in the ChatGPT app, `codex resume` in Terminal |
| What it leaves | Codex writes the new folder down as trusted in its own `config.toml`. Sosia never opens that file |

## Design

| Decision | Choice | Why |
|---|---|---|
| Which agent | The one the owner names. Unnamed: Claude Code, or Codex when that can't be used. The starting card names it | No setting for what is one word |
| How it runs | The owner's own `codex app-server`, one process a job, with their plan's sign-in. A key's sign-in is refused | As the ChatGPT connection does (plan 48) |
| Rules | Auto review, writing in its folder only | The owner's "always auto", with a real fence |
| What is off | The owner's MCP servers, plugins, apps, browser and computer use, memories, helpers | The job is to build in one folder. Two hands on one mouse is one too many |
| Steps and questions | Two tools of Sosia's: `show_steps`, `ask_owner` | They don't depend on the model |
| Its own way of asking | Answered too, as is a plan of its own | Older models have them |
| A step its reviewer leaves to the owner | The same card as Claude's, only by click. Not seen to happen: the reviewer allows or refuses by itself, and Codex does without what it refuses | SPEC §11 |
| Commits | Changed in plan 90: Codex has a tool for it, with its own words. Before: Sosia makes one when a run ends, done or not, with the steps as its words. Git's own hooks aren't run | Codex can't write `.git`, and didn't ask its reviewer. It uses none of the plan |
| Model | The owner's own choice in Codex | Nothing hardcoded |
| Tokens | As with Claude: new and written, without what is read again | One meaning |
| The list | Conversations used in the last hour: "Working, or asks you" while the last turn is open, else "Idle". One with no name goes by its folder, never by its first message | What Codex can say. The first message is the owner's words |
| "Tell me when Codex needs me" | Not now | Nothing says whether it still waits, and its hook speaks also when the reviewer answers. The ChatGPT app has notices of its own |
| Logo | Codex's, without its white tile, in its own colour | The owner's word |
| Dependencies | None | |

## Checklist

- [x] `CodexJob`: starts, steps, questions, steps left to the owner, new words, tokens, end, carrying on
- [x] The job's arguments and what is off
- [x] Two agents: name, logo, start, trouble, opening; kept with a job after a restart
- [x] `hand_over` takes the agent; the starting card names it, its plan and its fence
- [x] The list has both agents' sessions, each with its logo
- [x] Tests with a pretend Codex, and one run of the real program against a pretend model
- [x] README, SPEC, notices, changelog, roadmap
- [x] Review and fixes

## Changes while building

- **Found by running the real program through Sosia's own code**, against the pretend model: steps, a question, a commit its
  reviewer let through, tokens, the end, the list during and after, and carrying on in a new process. `CodexTryTests` does it
  again when `SOSIA_CODEX_TRY` names a folder; it is skipped otherwise.
- **Words that come as a turn ends** get a turn of their own. The job isn't done until it has had them.
- **What it left running ends with it**, unlike Claude Code's: its fence ends too.
- **A conversation cut off by force looks unfinished for good.** One not used for 15 minutes is only "Open", and Sosia's own
  jobs are left out, as they have their card.
- **A conversation open in the ChatGPT app can't be told**, so carrying on isn't refused as it is with Claude Code.
- **Tokens its reviewer uses aren't in the count.** Codex doesn't add them.
- **Logo** from Lobe Icons 1.107.0 (30 November 2026, MIT). No code of theirs. AppKit misreads the short way its arcs are
  written and left a piece out, so they are written out as curves. The two were drawn side by side and look the same.

## Check by hand

1. "Get Codex to make an app called Pebble that counts my glasses of water." Does the card say Codex, and show steps and tokens?
2. "Tell it to use green." Does it?
3. Esc twice half way, then "Carry on".
4. "Try it for me", and "Open in Codex".
5. Start something in the ChatGPT app. "What's Codex working on?" Is it there, as working? Click it: the right conversation?
6. "Make me an app…", with no name: Claude Code, as before?

## The owner's first try, 26 December 2026

With their own Codex and ChatGPT plan: Pebble was built in under two minutes. The steps, the tokens, "use green" half way, the
list, "Try it for me" and "Open in Codex" all worked. One fault: Codex said it couldn't commit, as `.git` is read-only. In the
trials the pretend model asked its reviewer; the real one gave up. Sosia now keeps the version itself, without what is built
again (`.build`, `node_modules`, apps) and `.env`.

## Code review — 2026-12-26, against 2b12842

### Fixes
- [x] [Correctness, Spec] The owner's own Codex settings could give a job the network or other folders, while the card said it
  had neither. Seen with the real program. Both are now set for each job, and Sosia checks the fence Codex reports before the
  job gets a word.
- [x] [Correctness, Spec] A step was shown without where it would run, and a change without its files. Both are shown now. A
  request that doesn't say what it would change is refused.
- [x] [Correctness] Words said just as the turn ended could be lost, or start two turns. They now go in one at a time, in
  order, and the end waits for them.
- [x] [Correctness] Stop didn't reach a job whose program was still starting. It does now, for both agents.
- [x] [Correctness] Two long answers that begin alike looked the same, and the second sent the first. They are told apart by how
  they end, or have no buttons.
- [x] [Correctness, Spec] A job that was stopped and cleared was listed as the owner's own session at work.
- [x] [Spec] A finished job the owner went on with in the ChatGPT app was missing from the list.
- [x] [Correctness] An old `codex` beside a newer one kept the list from being read. Each is tried now.
- [x] [Correctness] A conversation that couldn't be read was told as idle. It is "state not known".
- [x] [Correctness] A blank question left the job waiting unseen, and a second turn could end with the first one's reason.
- [x] [Spec] Without the ChatGPT app a click on a conversation did nothing. It opens in Terminal, unless it is still going there.
- [x] [Spec] The last words kept some marks of Markdown.
- [x] [Spec, Standards] The card, SPEC, README and changelog now say the same of the fence, the reviewer and the owner's saved
  rules, and README and changelog say when Codex gets a job unnamed.
- [x] [Standards] The brief's common rules are written once; so are how a session gets its name and its place in the list. What
  is Codex's own is in `CodeAgent`. Numbers are compared in one way.
- [x] [Standards] The logo's test draws it and measures it. The trial's test checks steps and tokens and says what it needs. The
  test of late words no longer goes by the clock. Nor does an old one in `TalkTests` that failed on a busy Mac.

### Not fixing
- Jobs handed over aren't among the exceptions in `CLAUDE.md`. The owner said yes on 26 December: added.
- Rules the owner saved in Codex ("always allow") still count in a job. They are the owner's word, and the way a job
  runs has no setting to leave them out. README and the card say so.
- `CodeAgent` and `CodingTool` stay two: one is who takes jobs, the other whose hooks Sosia adds. One now names the other.
- Plans 87 and 88 will be committed together. The owner asked to test both before any push.
