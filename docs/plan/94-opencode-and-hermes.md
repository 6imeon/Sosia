# Plan 94: the same with OpenCode and Hermes

**Date:** 2026-12-26
**Goal:** "Get OpenCode to make me an app that shows the tide times" works, and so does "get Hermes to…".
**Based on:** `docs/research/opencode-and-hermes.md`, `docs/research/agent-harnesses.md` (step E), and plans 87 to 93.

## Design

| Decision | Choice | Why |
|---|---|---|
| Which agent | The one the owner names. Unnamed: Claude Code, Codex, Grok Build, OpenCode, Hermes, the first that can | As before, with two more |
| The code | One job for both (`AcpJob`), and a value for what each does in its own way (`AcpProgram`) | They speak one protocol. Grok Build keeps its own: its words are different ones |
| Rules | OpenCode's own: everything runs, and `.env` asks. Hermes's own check, and edits in the folder | "Always auto", in the owner's words. The card says that nothing checks OpenCode's commands |
| Model and account | Whatever the owner set in the program. OpenCode needs none | Sosia can't tell which it is. The question says that some free ones may keep what they're given |
| A step they ask about | The same card, by click, and only for that once | SPEC §11 |
| What is off | OpenCode: the owner's MCP servers, sharing, updates, timed work. Hermes: the owner's bots and timed tasks, in a background program begun for the job | The job is to build in one folder |
| Stop | OpenCode: the program and all it started, killed. Hermes: a cancel, then its window closes | Hermes's work is in another program, which others may use |
| Conversation numbers | Text, checked. They were UUIDs | OpenCode's look like `ses_d4c6…` |
| The list | OpenCode's of the last hour, as "Saved". Hermes's not | Hermes lists only what other apps began, and asking starts its background program |
| Not installed | Plan 92's card. OpenCode's has no sign-in; Hermes's installer goes on to its set-up | Their makers' own commands |
| Logos | Their makers' own, from their repositories (MIT), black by day and white by night, without their tiles | The owner's word: the original look |
| Dependencies | None | |

## Checklist

- [x] Conversation numbers that aren't UUIDs, and records from before still read
- [x] `AcpProgram`: finding it, what it inherits, why it can't be used, its brief
- [x] `AcpJob`: start, steps, questions, steps left to the owner, a no, new words, tokens, limits, end, Stop, carrying on
- [x] OpenCode and Hermes as values of it
- [x] The fourth and fifth agent: names, logos by day and night, start, trouble, opening
- [x] The setup card's commands for both
- [x] OpenCode in the list
- [x] `hand_over`, `agents` and the prompt name them
- [x] Tests with a pretend program, and runs of both real programs against a pretend model
- [x] README, SPEC, notices, changelog, roadmap, research
- [x] Review and fixes
- [x] CLAUDE.md's exception for jobs and its rule on logins name them. The owner said so

## Changes while building

- **Found by running the real programs through Sosia's own code** (`AcpTryTests`, when `SOSIA_ACP_TRY` names a file): steps, a
  question in the owner's own words, new words mid-command, a refused step, tokens, carrying on in a new process, Stop
  mid-command, a refused key, and the owner's MCP servers staying out.
- **Hermes closed without a cancel goes on working.** So Stop, and Sosia's own quitting, send the cancel and wait up to 0.3
  seconds for it to leave. Should Sosia crash, a Hermes job goes on by itself.
- **OpenCode's list of steps is off** in its releases. It is turned on for the job's run alone.

## Check by hand

1. "Get OpenCode to make an app called Lagoon that shows the tide." Not installed: does the card install it, and then offer
   "Start"? Does the job run with a free model?
2. "Tell it to use green." Does it?
3. Esc twice half way, then "Carry on".
4. "Go back to Lagoon, add a dark mode and commit it."
5. "What are my agents doing?" Is OpenCode's conversation there? Click it.
6. The same with Hermes, after `hermes setup`. Stop it mid-way: does the folder stay as it was?

## Code review — 2026-12-26, against 2b12842

### Fixes

- [x] [Correctness] An OpenCode job was called done, and its program ended, while a command it had left running went on:
  a turn that ends with one running is followed by one more, to wait for it or not. The brief asks for long commands in
  the foreground. Tried with the real program.
- [x] [Correctness] OpenCode's helpers work on after the turn and speak in the job's name: they are off for a job, and what one
  says is passed over.
- [x] [Correctness] Words sent before Hermes was at work became a second turn, and Stop ended that one: they wait for its first
  sign of work. Tried, with a Stop straight after.
- [x] [Correctness] A Hermes job that failed could go on unseen: it is told to stop then too.
- [x] [Correctness] A Hermes conversation whose background program was lost in the middle of a turn takes nothing more: the job
  begins another. A lost turn says that Sosia lost sight of it. A busy one no longer stops a job from being carried on.
- [x] [Correctness, Spec] Words the agent couldn't take, or took as its turn ended, were lost: they have a turn of their own.
- [x] [Correctness] An answer that isn't one of OpenCode's choices, where it has no room for others, ended the turn: it is told in
  words.
- [x] [Correctness] Helpers' conversations are left out of the list. A space before a slash no longer makes words a command.
- [x] [Spec] A limit that had passed was still given as the reason for a later fault.
- [x] [Spec] The set-up card said "sign in" for all: it says what each needs. Hermes is set up, not signed in to.
- [x] [Spec] The trials by hand check how each job ended. Tests for the briefs, the list and how Hermes's window is closed.
- [x] [Spec] SPEC, README, the research and three comments said things that weren't quite so. The agents tool says that Hermes's own
  can't be listed.
- [x] [Standards] `worksElsewhere` says what `isWindow` meant; `maker` had no use; the comment on `AcpProgram` is true.

### Not fixing

- `AcpProgram` and `GrokCli` start a program in much the same way, and `AcpJob` and `GrokJob` answer a step in much the same
  way: Grok's is older and tried, with extras of its own. One more agent of this kind would be the time to join them.
- `CodeAgent` has paired arms for the two: one property more would save few lines.
- Stop while a conversation is still being opened waits for that to end: no words have been sent by then.
- Hermes hides keys in the command it asks about: what is hidden is a key, and the owner sees the rest. Its reason for asking
  isn't on the card, as with the others.
- Tokens of helpers aren't counted: there are none.
- The pretend model isn't in the repo: the trial says what it is.
