# Plan 105: In other words

**Date:** 2026-12-28
**Goal:** Say "the foot slides" or "it feels cramped". Sosia finds the proper term, shows both, and sends it when you press.
**Based on:** `docs/research/in-other-words.md`, and the owner's note "Sosia Translator".
**State:** Built on 28 December 2026. Its two tests with a real model wait for the owner's yes. The owner chose the name on 28 December 2026.

## What it does

| The owner says | What happens |
|---|---|
| "The foot shouldn't slide", about a game an agent is building | The card from plan 103, now with three lines: **You said**, **It's called**, **It could be**. Return or a click sends it |
| "Make the button blue" | Sent as today, in their words. No card more than there is now |
| "Make it pop" | One question, with two or three answers: "Stronger colour, or bigger?" Then the card |
| "No, only when it goes uphill" | The card comes again, put right |
| "It still slides a bit", after the agent has finished | The card says what was tried. The agent is told that it wasn't enough |
| "What's that called?" | Sosia just says it. Nothing is sent |

## The card

> **Send this to Claude Code?**
> **You said** The foot shouldn't slide
> **It's called** Foot sliding
> **It could be** Walking speed that doesn't match the stride. If not that, lock the foot with inverse kinematics
> **Where** The deer, walking, on the forest track

## Decisions

| Question | Decision | Why |
|---|---|---|
| Cure or complaint? | Both, kept apart. The agent is told: the owner's words are the goal, the cure is a guess, find the cause first | Sosia sees a picture, not the code. The note's own example has four possible causes |
| When does it step in? | Only when the words are a feeling or a symptom | Clear words need no help |
| When does it ask? | When two meanings lead to different work and the screen doesn't settle it. One question | More questions weren't better in the study |
| The owner's own words | Always sent, exactly, with the rest | If Sosia misread them, the agent can still tell |
| A list of terms | Not at first. Test the model, then write a short guide only where it fails | It costs tokens on every turn |
| Whose card? | Plan 103's, with two lines more. Also for a new job and for "carry on" | Not another window |
| Yes by voice | No | SPEC §11 |
| After a question or a correction | `turns` says how many of the owner's last messages to send. Sosia copies them itself | The model picks how far back, never the words |

**Left out:** pictures with it (plan 107); translating languages; a page to look up terms.

## Checklist

### Build
- [x] A mock-up of the card in `docs/design/`, by day and by night, for the owner to look at. Drawn by the app's own card instead: `in-other-words-day.png` and `-night.png`. The term is large, their words are a quote
- [x] `task tell` and `hand_over` take `terms`, each with `called`, `could_be` and `where`, beside the words. The owner's exact words are added by Sosia, not by the model
- [x] The card shows them, whole. Hidden characters refused, as today
- [x] Every agent is told how to take each part. In the message itself, so nothing is said when it isn't used
- [x] What was tried stays with the job, in memory only, and goes along with "still not right". The card says **Sent before**, not "tried": Sosia knows what it sent, not what the agent then did
- [x] `system.md`: when to do it, when to keep out of the way, when to ask. No longer than it saves elsewhere: measure the words before and after. 5,437 words before, 5,636 after, and five short fields on two tools. That is more, not less: it saves none elsewhere. All of it is in the part that is cached, so it stays
- [x] The Handbook: "How do I say what's wrong if I don't know the word?"

### Test
- [x] Each row of the first table that Sosia's own code decides, at the tool. What the model decides ("What's that called?", when to ask) is the 40 phrases' to show
- [x] Words from the screen never go in as "You said"
- [x] The 40 phrases, ten to a field, with the owner's yes. Passes at 36 right terms, and no more than 2 needless questions
  among the clear ones. `InOtherWordsBench`, 28 December, Claude Opus 5.6 at low effort: **40 of 40**, no needless question, in
  32 seconds. It shows that the term is found, not that it helps an agent: that is the next item
- [ ] The same task given to an agent both ways, in the owner's words alone and in other words: five tasks, on a copy of a small project. Their yes first. If it doesn't
  help, say so here and stop

### Added after the owner saw it
- [x] A long paragraph (the owner asked, 28 December). Their words show six lines and scroll; all are sent, up to 4,000 characters. Each different thing they named has its own
  term, guess and place, up to six. A page to try it: `docs/design/in-other-words.html`

### Finish
- [x] SPEC's tool table and §11
- [x] `sosia-code-review`, and its fixes
- [ ] Tried by the owner. "What's that called?" works for them (28 December). The card, without saying who it is for, is still to try

## Code review — 2026-12-28, against 59c4d81 (one reviewer for the three axes, with today's card fix of plan 104)

### Fixes
- [x] [Correctness] What Sosia wrote (`agreed`) stood right under the owner's words in the message — now below "From Sosia", and said to be Sosia's telling
- [x] [Correctness] "Still" took an unrelated earlier complaint when the term was new — only the same term counts
- [x] [Correctness] A kept one sent later, and one for when the job is finished, lost their parts or counted as sent too soon — the parts stay with the job, and count once it has gone
- [x] [Correctness] Going back by a project's name forgot what was sent before — read from its card, and taken along to a new one
- [x] [Correctness] `turns` counted clicks on cards, and lumped words said meanwhile together; after a sleep it dropped the first ones without a word — it counts things said, and says so when it knows fewer
- [x] [Correctness] After a no and then a correction, the first version stayed kept — the correction takes its place
- [x] [Correctness] Going back to a project with another agent that failed at once wrote 0 over the token count (plan 104) — nothing is noted until it has begun
- [x] [Spec] Three ticks above said more than was done — put right
- [x] [Standards] Claude Code's tool names stood in a general type — moved to `CodeAgent`

### Not fixing
- The request to list the steps again isn't on the card (`wordsToSend`): it is Sosia's fixed brief, which no card has shown since plan 87. It asks for nothing to be done
- Text pasted into the box isn't in "You said" — the card shows that it is missing, and `words` can carry it
- Terms work on Sosia's own tasks too, without "still" — useful where a task drives another coding app; it does no harm
