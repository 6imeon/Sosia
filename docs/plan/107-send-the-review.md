# Plan 107: Send the review, and check it again

**Date:** 2026-12-28
**Goal:** One press sends the list and its pictures to a coding agent. When it is done, Sosia takes you through each item, before and after.
**Based on:** `docs/research/review-together.md`. **Needs:** plans 104 and 106. **State:** Built on 28 December 2026. To be tried by the owner.

## What it does

| The owner says or does | What happens |
|---|---|
| **Send to Claude Code** on the list | The list itself is the question: every item, picture and the project are on it. That press is the yes |
| "Send only the first three" | The others stay on the list |
| "Fix this one now", during a review | That item alone, on plan 105's card, with its picture |
| The agent finishes | "Seven fixed, one it couldn't. Shall we look?" |
| "Yes" | Back to each place in turn: the same page, size and position. Before and after, side by side |
| "Good" / "Not yet, still too close" | Ticked off / kept, with what was tried, for the next round |
| "Send it again" | Only what is still open |
| A deck in Keynote | No agent for that. "Fix them yourself" makes it a task of Sosia's own, with its usual questions |

## Decisions

| Question | Decision | Why |
|---|---|---|
| Which project? | For a site on this Mac, the folder of the program that serves it. For a file or an app Sosia had built, its folder. Otherwise it asks | The owner shouldn't have to say it. It is shown before the press |
| How do pictures get there? | Copied to `.sosia/reviews/<name>/` in the project, a folder of its own for each send, and the agent is given their paths | It works in its own folder only, and opens a picture when it needs it: 20 at once are about 42,000 tokens |
| Git | That folder leaves itself out of Git, and never goes into a commit Sosia makes | They are pictures of the owner's screen |
| Afterwards | The copy goes once everything sent with it is right, or the review is deleted. Sosia's own stays until they delete it | Closing the list isn't the end: the agent may still be at work with the pictures |
| How does it know what was fixed? | The agent writes a line for each item: fixed, not fixed, or a question | Its word is data. The owner's look decides |
| Nothing changed in the after picture? | Sosia says so by itself | "Fixed" is often said too soon |
| Can it take the owner there? | It opens the page and scrolls there. Another window size is said, and the box is left off the after picture. That is Sosia acting, so a key or the mouse pauses it | SPEC §11 |
| How often round? | As often as they like, one press each | |

**Left out:** GitHub issues, a review from somebody else, a check without the owner.

## How it is built

| Part | How | Why |
|---|---|---|
| The press | The list's button, or "send it", brings the same card as any job: the whole list, the pictures, the project and the agent. One Return or click there | The finished list shows one thing at a time, so its own button can't be the yes to all of it (SPEC §11) |
| Sending | `hand_over` and `task tell` take `review`, the numbers to send. Nothing of theirs is made again: a new branch, work that isn't committed, five agents, Stop | Plans 87 to 105 have settled all that |
| Git | `.sosia` holds a `.gitignore` that leaves out all of itself | It needs no change to the owner's repository, and holds in a copy on a branch too |
| Results | The agent writes `result.md`, a line for each. Sosia reads it when the job ends, and says how many | Its own last words are cut to a line |
| Going back | The model opens the page and scrolls with its usual tools, then `review look` takes the picture: only of the same page, at about the same place | Every rule about opening and acting stays as it is |
| Before and after | Side by side, over the screen, with **Good** and **Not yet**. Said aloud counts too | |

## Checklist

### Build
- [x] The folder of a site on this Mac, from its port. Never guessed: shown, or asked
- [x] The copy into the project, left out of Git
- [x] The words to the agent: one item at a time, find the cause first, write down each result
- [x] The press covers exactly this list, these pictures, this project and this agent. A change asks again
- [ ] Each of the five agents reads a picture by its path. Claude Code, Codex and Grok Build do, see "Tried with real agents".
  OpenCode and Hermes aren't on the owner's Mac
- [x] The agent's results, read back as data
- [x] Going back to a place: page, size, position; the slide
- [x] Before and after, and "nothing changed here"
- [x] The next round, with what was tried

### Test
- [x] Each row of the first table, with a pretend agent
- [x] A results file with orders in it does nothing
- [x] No review picture gets into a commit: the folder leaves itself out of Git for whoever commits. Tried with real Git, in the
  project and on a branch
- [x] One real picture to each agent the owner has. Their yes first

### Finish
- [x] SPEC §10 and §11, and the tool table
- [x] `sosia-code-review`, and its fixes
- [x] Tried by the owner (29 December): one site, sent, fixed and checked twice round

## Code review — 28 December 2026, against 59c4d81

### Fixes
- [x] [Correctness] `anyway` could take a picture of another page than the one remarked on. It now lets through only another
  length or window size of the same page
- [x] [Correctness] A second send wiped the first one's results. Each send has its own folder and its own `result.md`, and the
  count at the end is over all of them
- [x] [Correctness] "Shall we look?" could open a newer review than the one the agent worked on
- [x] [Safety] The card left out the review's name and what was tried before, though both were sent. Both are on it
- [x] [Correctness] A second look showed the first look's picture. Each has its own file, and the old one goes
- [x] [Correctness] `show` and `finish` did nothing sensible during the second look. One goes back to the list, one ends it
- [x] [Correctness] A send that failed half way left pictures in the project
- [x] [Correctness] What was never sent was asked about too, and an old "Good" counted for the new round
- [x] [Correctness] The same result was read twice, and written down twice as tried
- [x] [Correctness] The owner's words lost their quotes and were cut at 1,000 letters. They go as said
- [x] [Correctness] A send that waits until the job is done cleared the results of the one it was at
- [x] [Correctness] A new colour as light as the old one counted as no difference
- [x] [Correctness] A window of another size had its box in the wrong place
- [x] [Spec] A repository Sosia had never been told of couldn't be proposed from the site's own server
- [x] [Correctness] Found by the new tests: a remark kept with "Not now" couldn't be sent while the review was still on
- [x] [Correctness] Found by the new tests: two sends in one second shared a folder

### Not fixing
- "No difference" is judged in small squares, so a change of a pixel or two may be missed. It says "to be seen", not "nothing"

## Tried with real agents — 28 December 2026

With the owner's yes, on their own plans, in new folders outside their projects (`AgentPicturesBench`). A page of two paragraphs, and
a review whose answers are only in its pictures: words on a sign, and the moment a ball jumps back in a strip (plan 108).

| Agent | Opened both pictures | Words on the sign | The jump | Results in the form asked | Time |
|---|---|---|---|---|---|
| Claude Code, twice | Yes | Right | Right | Yes | 25 s, 21 s |
| Codex, three times | Yes | Right | Right once, one moment too early twice | The first time numbered 3 and 4; then right | 83 s, 57 s, 54 s |
| Grok Build, once | Yes | Right | Right | Yes | 165 s |

- [x] Codex copied the numbers of the example in the message, so its results would have been lost. The message now has a line for
  each thing, with its real number
- [x] The strip's labels are larger and numbered, to say what follows what where a row ends
- Codex still reads the strip one moment out sometimes. It sees the movement, so that is left as it is
- Git never showed the review's folder, for any of them
