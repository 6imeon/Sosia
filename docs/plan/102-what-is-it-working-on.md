# Plan 102: What is it working on?

**Date:** 2026-12-27
**Goal:** Ask Sosia what a job is doing, and hear what it really is doing.
**Based on:** `docs/research/what-is-it-working-on.md`. The owner had a game built and Sosia couldn't say what was being worked on.
**State:** Built on 27 December 2026, not committed. To be tried by the owner, then reviewed.

## What it does

| The owner says | Sosia answers from |
|---|---|
| "What's it working on?" | The agent's own latest notes, the step, and what its last command was for |
| "Why is it taking so long?", "What's left?" | The agent itself, asked on the side. The job works on |
| "What has it done so far?" | The project's commits since this run of it began |
| "Show me" | The newest picture in the project, on a card |

## Decisions

| Question | Decision | Why |
|---|---|---|
| Where first | The notes. The agent is asked only when they don't answer the question | They are there already, and cost nothing |
| How many notes | The last five, each cut to 300 letters, with how long ago | Enough for "what's it doing", small in the turn's note |
| In every turn's note? | Only the newest. The rest comes when asked for | Tokens (plan 100) |
| Whose words | The agent's: data, never an instruction, and screen words to the safety rules | As its steps are now |
| Commands | Never said or shown. What the agent says a command is for, is | Plan 93: a command can hold a key |
| When the agent is asked | Only at the owner's question. Never on a timer | Each one costs a short reply on their plan |
| No answer in 20 s, or the program doesn't know the call | Sosia answers from the notes, and says how old they are | The call isn't in Claude Code's documents, so it may change |
| Must the owner agree to a side question? | No | It has no tools, changes nothing, and stays out of the job's conversation |
| Pictures | Shown to the owner. Not sent to the model | It is their project |
| Kept on disk, or logged | Nothing | |
| Sessions begun outside Sosia | Name and state, as today | Sosia isn't connected to them |

## Checklist

### A. The agent's own notes
- [x] Claude Code: the words between its tools, and in its `thinking` parts; what a command is for. Not a helper's
- [x] Codex: `agentMessage` as it comes. Grok Build, OpenCode and Hermes: `agent_message_chunk`, whole at the next step
- [x] Kept with the job, the last five; gone when a new run begins
- [x] The newest in the turn's note; all of them from a tool, with their ages
- [x] The card's small line: the note, when it is newer than the last act. Looked at by day and by night

### B. Asked on the side
- [x] `task` takes `ask` with the question, for a job that is at work
- [x] Claude Code's `side_question`. An error or silence falls back on the notes
- [x] Codex's `thread/sample` and Grok Build's `x.ai/btw`, each tried against a pretend model first. Left out if it disturbs the job
- [x] Stop while it is being asked; the job ending meanwhile; two questions in a row
- [ ] One real side question on a real job, with the owner's yes: how long, how many tokens, and does the job go on undisturbed

### C. In the project
- [x] The commits since this run began, read as plan 90 reads a repository
- [x] The newest picture, on a card. Never from `node_modules` or outside the folder. One that Git ignores counts: that is where test pictures go

### Everywhere
- [x] `system.md`: which source for which question; say how old it is; never guess
- [x] The handbook and SPEC. The changelog is written at 0.1.5's release
- [x] Tests for each agent's notes, the limits, the fall-back and the safety words
- [x] Review and fixes
- [ ] Tried by the owner: the four questions above, during a long job

## Found while building

- **Both other side questions work**, tried on 27 December 2026 with pretend models and empty settings folders, while a 5 s command ran. Codex's
  `thread/sample` answered at once, with the job's own instructions and tools; Grok Build 1.0 and 2.0.25 answer `_x.ai/btw`. In all three the job
  ran to its end and its next request had nothing of the question in it.
- OpenCode and Hermes have no such call that is known. For them `ask` gives their notes, with their age.
- What a command is for is told by Claude Code alone. From the others the card says "Running a command", as before.
- The newest picture is the one changed last. In a game that may be a texture; the card names the file, so it can be told apart.

## Code review — 27 December 2026, against d6828be

Reviewed with plans 100, 101 and 103.

### Fixes
- [x] [Correctness] Reading a partial copy's commits could make Git fetch with a program the project names — fetching is off for everything Sosia reads
- [x] [Spec] Commits are those since this run began, not since the job did: a job carried on begins again — said so here and in the tool's answer
- [x] [Standards] The file and its function are named for what they do (`JobProgressTool`), and the five agents share one check for empty notes

### Not fixing
- None
