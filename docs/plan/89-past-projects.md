# Plan 89: going back to a project

**Date:** 2026-12-26
**Goal:** "Go back to Pebble and add dark mode" works days later, with the card cleared and Sosia restarted since.
**Based on:** plans 87 and 88. The owner asked whether it could, and said yes to building it, on 26 December.

## Found out first

| Question | Answer |
|---|---|
| What is lost today? | Only Sosia's note of the job, when it is done or its card is cleared. The folder and the agent's conversation stay |
| How long does the agent keep a conversation? | Claude Code clears old ones away after 30 days, unless the owner's settings say otherwise. Codex's stay until the owner deletes them |
| What does it say of one that has gone? | Claude Code: "No conversation found with session ID", at once, with no turn and no tokens. Codex: "no rollout found for thread id" |
| Does Claude Code ask whether a folder is trusted? | Not when it is run this way. Plan 87 only ran it in a folder Sosia had just made |

## Design

| Decision | Choice | Why |
|---|---|---|
| What is kept | The name, folder, agent, conversation's number, when it was last used, and the disk's number of a folder Sosia made. Never words | The owner's yes named these |
| Where | The file there is: `Handed-over jobs.json`. It is read each time, so deleting it counts at once | One file to know of |
| How it is asked | `hand_over carry_on` with the project's name. `projects` lists them | No new tool |
| Which one | The name or the folder's name. More than one: Sosia asks which. None: it hears what there is | Two can be called Tide |
| The question | Always, by Return or a click, with the whole job, the folder, the plan it uses, and which conversation | SPEC §11 |
| A conversation that has gone | A new one in the same folder. The agent is told to read the project first | The work matters, not the talk |
| Another agent | "Go back to Pebble with Claude Code" starts a new conversation in the same folder | Any agent can read a folder |
| A project Sosia has no note of | A folder right inside the projects folder can be named too. The question says that Sosia has no note of making it, and that the agent will trust what is in it. The same for another folder that stands where Sosia's was | Pebble's own note is gone. It is the owner's click that trusts it |
| Commits there | Only at the owner's word: plan 90 | It may be the owner's own repository |

**Left out:** a window of past projects; projects outside the projects folder that Sosia never made; more than one job at a time.

## Checklist

- [x] The note stays when a job is done or cleared, and old files still read
- [x] Finding a project: by name, by folder, several, none, folders without a note
- [x] Going back: same conversation, a new one, another agent, one that has gone
- [x] The agents' briefs for a project that is there already, and for one that isn't Sosia's
- [x] `hand_over`: `projects`, and `carry_on` by name; the question says which conversation and whose folder
- [x] Tests for all of these
- [x] SPEC, README, changelog, roadmap
- [x] Review and fixes

## Code review — 2026-12-26, against 2b12842

Only this plan's part of what isn't committed yet.

### Fixes
- [x] [Correctness] A repository of the owner's own, put where Sosia's folder was, counted as Sosia's: it would have committed
  there. The disk's number of the folder now tells them apart.
- [x] [Correctness, Spec, Standards] A folder with no note could pass as Sosia's by a list in its `.git`. Now only a note counts.
- [x] [Correctness] One entry that couldn't be read wiped every note. Such a file is put aside, not written over.
- [x] [Correctness, Spec] When a conversation had gone and the new one was cut off early, Carry on sent the first job again, or
  nothing. The latest words are kept until a conversation has them.
- [x] [Correctness] A path to somewhere else matched a project by its last word. A path now means that folder or none.
- [x] [Correctness, Spec] The question could name the wrong conversation when the file had been deleted, and said nothing of it
  when the job was named by its number. A conversation that has gone is now told on the card, and to the model.
- [x] [Correctness] A cleared card could come back at the next start. Notes are found by their folder now.
- [x] [Correctness] Names of folders are cleaned, and ones with hidden characters left out.
- [x] [Correctness, Spec] Clearing a card counted as using the project.
- [x] [Correctness, Spec] Of two called Tide, the one with a note was taken without asking.
- [x] [Correctness] A Stop just as a conversation was begun anew could touch the next run.
- [x] [Spec, Standards] Codex was told two things about commits in the owner's own folder.
- [x] [Standards] `JobPlace` is `ProjectOrigin`. SPEC's row for `hand_over`, and README, say what is done.

### Not fixing
- A name inside another, as "Pebbles" for "Pebble", is taken: names are heard, not typed, and the question shows the folder.
- The three branches of `hand_over` ask in a like way, with other facts and other words. One function for all would hide what
  each question says.
- A lost conversation is told in two ways, as an error and as an end: Codex says so before it begins, Claude Code after.
- "No new words" stays a sentence and not an optional: plan 87's, and the agent gets that sentence.
- `Handovers.swift` is long. The run and its card belong together.

## Check by hand

1. Have a small app made. Clear its card, quit Sosia, open it again. "Go back to … and make it green." Same folder, same conversation?
2. "What projects have you built?"
3. "Go back to Pebble and fix the line at the bottom." Does the question say Sosia has no note of making it?
4. "Go back to … with Claude Code" for one Codex made.
