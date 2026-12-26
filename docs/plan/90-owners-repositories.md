# Plan 90: in the owner's own repositories

**Date:** 2026-12-26
**Goal:** An agent can work in a project the owner made without Sosia, and their own work there is safe.
**Based on:** plan 89. The owner asked why Codex can't commit as Claude Code can, and said yes to a safe way. They also asked
that Sosia offer a new branch when something there isn't committed.

## Found out first

| Question | Answer |
|---|---|
| Does a new branch protect work that isn't committed? | Not in the same folder: Git takes that work along. A second folder on a new branch does (`git worktree`): it begins at the last commit, and the first folder isn't touched |
| Can Sosia commit in such a folder? | Yes. Its `.git` is a file that points to the first repository. Codex can't write there either |
| What does the copy lack? | What isn't committed, and what Git ignores, such as `node_modules` and `.env`. The agent may have to build it again |

## Design

| Decision | Choice | Why |
|---|---|---|
| Something isn't committed | Sosia asks before anything else: a new branch in a copy of its own, or the same folder beside that work | The owner's words. It is asked aloud, and the question that follows says which |
| When it asks again | Only when something there has changed since the last job left it | "Now make it blue" shouldn't ask twice |
| The branch | `sosia/` and the job's first words, in the projects folder as "Weather add-a-dark-mode" | Both say what they are |
| Commits on it | Always: by Claude Code and Grok Build as they go, by Sosia for Codex | It is there for that |
| Commits in the owner's own folder | Only at their word. Claude Code and Grok Build make their own. For Codex, Sosia does once it is done, when all that isn't committed is the agent's and the branch is where it was | Work of the owner's is never swept in |
| What a commit leaves out | What is made again by building, and `.env` | A key must not end up in one |
| Hooks and signing | Neither, in Sosia's own commits. What Claude Code and Grok Build run is theirs | Nothing else runs because of Sosia |
| Looking, before the click | The project's own filters are off and submodules aren't looked into | They can run commands |
| Getting it back | The owner merges the branch, or asks an agent to. The card names it. Nothing is pushed | Merging is theirs to decide |
| Nothing committed at all | No branch is possible. The question says that Git can't take a change back | Pebble is such a one |

**Not told apart:** what the owner changes in the same folder while the agent works there.

## Checklist

- [x] Git in a file of its own: how a repository is, a commit since then, a branch in a copy
- [x] Asking when something isn't committed, and not twice
- [x] The question: the branch, the commit, or that there is no way back
- [x] The card says how the commit went and which branch it is on
- [x] The briefs: the owner's work is left as it is
- [x] The setting is called "Projects folder", as Sosia also looks there
- [x] Tests with real Git
- [x] SPEC, README, changelog, roadmap
- [x] Review and fixes

## Changes while building

- **A change to the first file in the list was missed**, as the space before its name was trimmed. A test found it.

## Check by hand

1. In a project of your own with everything committed: "Go back to … with Codex, change … and commit it." One commit, by Sosia?
2. Change something and don't commit it. Ask for another change. Does Sosia ask where? Choose the branch: is your folder as you
   left it, and the new one beside it?
3. "Now make it blue": does it go on without asking?

## Code review — 2026-12-26, against 2b12842

Three reviews, together with plan 91's.

### Fixes

- [x] [Correctness] A repository on no branch, a folder inside a repository, and one that couldn't be read all counted as
  "nothing committed", so the owner's work there wasn't asked about — each is told apart now, and a branch can be made from
  "no branch"
- [x] [Correctness] Looking at a repository ran the filters its settings name, before the owner's click — they are switched off
  for looking. A commit still runs them, as Git LFS needs
- [x] [Correctness] "Sosia committed it." was said when there was nothing to commit — it has words of its own
- [x] [Correctness] With more changes than Sosia reads, a new one could be missed — such a look never matches another
- [x] [Correctness] After Sosia's own commit the old standing was kept, so the next commit was refused
- [x] [Correctness] A wish for a commit never reached Claude Code or Grok Build — it is in their words, and in the question
- [x] [Correctness] Stop did nothing while Sosia committed — it ends that too
- [x] [Correctness] A commit to the branch that failed wasn't said, nor the branch when a run failed
- [x] [Correctness] The branch and the wish for a commit were lost when Sosia quit
- [x] [Correctness] Making the branch ignored Stop, had 30 seconds, and could leave a half made one behind
- [x] [Correctness] The card's "Carry on" went on beside uncommitted work without asking — it says what to say instead
- [x] [Correctness] Git LFS wasn't found, as Git had only the system's `PATH`
- [x] [Correctness] `.env.local` and its like could be committed — left out, and the briefs say so too
- [x] [Spec] "No hooks, nothing signed" and "nothing of theirs would go with it" promised more than is so — both say what is
- [x] [Standards] Names (`mark`, `plan`), and Sosia's part with Git in a file of its own (`HandoversInGit.swift`)

### Not fixing

- `dist/` and `target/` are left out of commits by the project's own `.gitignore`, if at all: some projects keep them on purpose

## After the owner tried it, 26 December 2026

Claude Code committed Pebble. Then Codex changed it, and Sosia still didn't commit, though they had asked.

- [x] **What macOS and Swift leave beside the code counted as the owner's work.** `.DS_Store` and `.build` weren't ignored in that
  repository. Sosia never commits them, and now it doesn't look at them either
- [x] **It turned the owner down where it could have asked.** With something of theirs uncommitted, the question now says that
  Sosia commits that first, as a version of its own, and lists the files. Then it commits what the agent changed. Nothing is
  committed if it is no longer what they were shown
- [x] The same in a repository without a commit: what is there becomes the first
- [x] Tests with real Git: as Pebble was, files that change after the question, a file with a new name, no branch
- [x] Tried again by the owner: two commits in Pebble, theirs first
- [x] **The commit was called "Pebble", with Codex's steps under it.** They want it to say what changed, by the one who knows.
  Codex now has a tool to commit with: it says when, and writes the message; Sosia runs Git, as its fence keeps `.git` shut.
  In their own folder it does nothing unless they asked for a commit
- [x] A conversation from before this can't be given the tool. There, and for what Codex leaves, Sosia commits under Codex's last
  words, which say what changed
- [x] Tests with real Git, and the real program against a pretend model
- [ ] Codex's messages tried by the owner

On no branch, as in the middle of a rebase, Sosia still can't, and says so.
