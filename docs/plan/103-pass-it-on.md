# Plan 103: Pass on what we agreed

**Date:** 2026-12-27
**Goal:** "Tell Claude that" sends what the owner and Sosia have just agreed. Nobody says it twice.
**State:** Built on 27 December 2026, not committed. To be tried by the owner, then reviewed.

## What went wrong

The owner talked through changes to their game with Sosia, agreed on a list, and said to tell Claude. Sosia answered that it can pass on only their
exact words, and asked them to say the whole list again in one go. "highly annoying and i have to repeat myself if i tell sosia to tell or pass on
something it should do it or ask to confim".

**Why.** `task tell` takes no text. It sends the last thing the owner said (`latestWords`), which here is "tell Claude that". It was made so in plan 30
for a good reason: a web page that Sosia read could otherwise put words into a program that runs commands. A new job doesn't have this fault:
`hand_over` lets Sosia write the job, and shows it for a click.

**Found with it.** If the agent has a question open, anything told goes to it as the answer. A list of changes would be taken as "Yes".

## What it does

| The owner says | What happens |
|---|---|
| "Tell it to use blue" | Sent at once, in their words, as today |
| "Tell Claude that", "pass it on", "send it the list" | Sosia writes out what was agreed. A card shows it whole: **Send** or **Not now**. Return or a click sends it |
| "Send it when it's finished" | The card comes now. After the press the list is kept, and the job goes on with it by itself when it is finished |
| "No, leave out the gun" | The card comes again with the new list |

## Decisions

| Question | Decision | Why |
|---|---|---|
| Whose words are on the card | Sosia's summary of what was agreed: every wish, and nothing the owner didn't say or agree to | The point of the plan |
| Ask first, or just send? | Always one press. The owner's choice, below | The list may hold words from a page or the screen, and the agent runs commands by itself |
| Yes by voice | No, as with a new job | SPEC §11 |
| How much fits | 1,200 letters, as a new job. Longer goes in two | It must be shown whole |
| "Not now", or the card runs out | The list is kept until sent, changed, or the job's card is closed. "Send it" brings it back | It shouldn't be said again |
| Sosia sleeps, or a long talk starts afresh | An unsent list stays with the job's card. In memory only, so quitting Sosia loses it | The same. Nothing of the talk is written to disk |
| The job finished while the card was up | The press carries it on with the list. After a Stop or a failure it doesn't: the list is kept | The list still gets there, with one press |
| The agent has a question open | The list goes as a message of its own, and the question stays | Found above |
| Sosia's own tasks in other apps | The same card. The text counts as the owner's words only where they said it | Those words widen what a task may do unasked |
| Carrying on a job without saying what | Offers the kept list as its job, whole, on the usual card | It is what the owner wanted next |
| Never | "Say this in one go" | |

## Chosen by the owner

**Always one press** (27 December 2026, "do 1"). The card shows the list, and Return or a click sends it. It also catches what Sosia misheard, before
the agent spends half an hour on it. Not chosen: sending straight away when nothing from a page or the screen was in the talk.

## Checklist

- [x] `task tell` takes `words`; without it, the owner's own go as today
- [x] The card, with the whole text, the job's name and its agent. Hidden characters refused
- [x] A list told while a question is open leaves the question
- [x] Kept until sent: "not now", a timeout, sleep, a fresh start of a long talk
- [x] "When it's finished": agreed to at once, kept with the job, sent at its end. **Changed from the plan:** it was to ask at the end. The owner
  may be away by then, and one press was what they chose. A Stop or a failure takes it back to "not sent yet"
- [x] The job ended meanwhile: the card carries it on
- [x] All five agents, and Sosia's own tasks
- [x] `system.md` and the tool's words: gather what was agreed and send it; never ask them to repeat it; never say that it was sent before it was
- [x] Tests: each row of both tables; words from the screen never go without a press; Stop while the card is up
- [x] The handbook and SPEC. The changelog is written at 0.1.5's release
- [x] Review and fixes
- [ ] Tried by the owner: talk about three changes, then "tell Claude that"

## Code review — 27 December 2026, against d6828be

One review of plans 100 to 103 together. What concerns this plan:

### Fixes
- [x] [Correctness] `task tell` with a card didn't hold the hands, so its question could take another session's place — it does, as `hand_over`
- [x] [Correctness] A list with a yes for later could be lost to a second message, and two runs could begin from one — it has a place of its own, is taken once, and a later one is added to it
- [x] [Correctness] A start that failed had already thrown the list away — it goes only when the run has begun
- [x] [Correctness] After Stop, a job that had just finished had a very small chance to go on — what is to come is taken back first, then the run is stopped
- [x] [Correctness] A list too long to show was kept, and failed again each time — it isn't kept, and what was kept before stays
- [x] [Spec] Sosia's own tasks didn't keep a list — it is kept with the card, for both kinds
- [x] [Spec] Tests that were ticked but missing: Stop while the card is up, words from the screen, Sosia's own tasks, too long, a second list, a start that fails
- [x] [Standards] Clearer names: `agreed`, `goesNext`, `isGoing`

### Not fixing
- A message sent in the moment an agent finishes, before Sosia has heard that it did: the agent has it, and may not act on it. It lasts milliseconds, and the card shows the job as done
