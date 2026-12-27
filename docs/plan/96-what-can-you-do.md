# Plan 96: "What can you do?", and the first days

For somebody who has just installed Sosia and doesn't know what to say. It uses the handbook of plan 95. The research is in
`docs/research/help-about-itself.md`, §5.

## What it does

- **The card.** "What can you do?" gets one spoken sentence and a card under the island: five things to say, each about something else.
  What works now comes first. One that needs something turned on is amber and says what. A click on a line does it, just as if they had
  said it. A click on an amber one opens its switch. "Make me an app that…" opens the box to type in, with its beginning there to
  finish. A line in the menu, "What Can Sosia Do?", opens the same card.
- **At the first wake, once,** when nothing is left to put right: "I'm here. Ask what I can do at any time.", and under it the card with
  three things to try. No tour.
- **In the first week,** woken with nothing said for nine seconds: one quiet line on the island. Each once, one a day at most.
- **When something is off,** the answer names it and offers to show the switch.

## Decisions

| Question | Decision | Why |
|---|---|---|
| Where the card is | Under the island, like the other cards | A new user sees where Sosia lives. Agreed 26 December 2026 |
| Hints in the first days | On at first. Each once, and one switch ends them all | They send nothing. Agreed 26 December 2026 |
| The look | Number 5 of `docs/design/help-card/`, Round the orb, dark by day and by night, in the orb's own colour | The owner's choice, 27 December 2026 |
| When the three things to try come | With the hello, at the first wake, not when the permissions are done | Sosia is asleep then, and Settings is open to say that all is set. At the wake they can be used at once |
| Which things | None about files or people somebody may not have | A click must do something on every Mac |
| Lights or calendar | Lights once the home is connected, otherwise the calendar | Few have Home Assistant |
| Somebody who had Sosia before this | Gets the hello and the lines too | They haven't seen them, and one switch ends them |
| What is kept | When the first wake was, and which lines were shown, in Sosia's settings | So that none comes twice |

## Checklist

- [x] The owner picks a design
- [x] The card, by day and by night, with VoiceOver
- [x] The menu line
- [x] Three things to try after the permissions (at the first wake)
- [x] The first wake, and the quiet lines, each once, with their switch
- [x] An answer about something that is off offers to show the switch
- [x] Tests, documents, review
- [x] Tried by the owner: the card, its lines, the menu and the first hello
- [ ] Tried by somebody who has never seen Sosia: three things done in ten minutes, with no help

## Code review — 2026-12-27, against 7f4b376

Of what this plan adds. Plan 95 was reviewed before it.

### Fixes
- [x] [Correctness] Woken before hearing had loaded, the hello never came: nothing said that it had — it now waits for hearing itself
- [x] [Correctness] "Make me an app that…" did nothing while a question waited, and left its words in the box to type in — the card stays,
  and a beginning nobody added to isn't kept
- [x] [Correctness] A line clicked with the box to type in open had its steps held — the box closes first, and keeps what is in it
- [x] [Correctness] The card could cover another card — then it goes to a quiet place, as others do
- [x] [Correctness] "Make me an app that…" on a card left up after sleep turned the microphone on — it wakes quietly, as ⌃⌥W does
- [x] [Correctness] A clicked line was answered on screen — it is answered as if it had been said
- [x] [Correctness] VoiceOver couldn't press a line — it can, for these lines alone, whose words are Sosia's own
- [x] [Spec] A shortcut another app had taken kept the hello and every hint away — only permissions, hearing and the voice do
- [x] [Spec] With Screen Recording or Accessibility missing, "What am I looking at?" looked ready — it is amber, and opens the permission
- [x] [Spec] "Undo that" came when there was nothing to undo — it says when to use it
- [x] [Spec] With "Answer only to its name" on, the hints got no answer — they begin with the name
- [x] [Spec] The settings row, CHANGELOG and README said less than it does — put right
- [x] [Standards] SPEC had only the tool — it has the card, the hello and the hints
- [x] [Standards] A shortcut's failure was read from its words, a door without an entry went to the home, and the card's screen was
  borrowed from the coding agents — `HelpNow.blocked`, no place, and `Shared/CardScreen`
- [x] [Standards] The hints' setting sat among the coding ones, and two names said little — moved and renamed

### Not fixing
- The menu line turns the microphone on, as Wake does — the card shows things to say, so they must be heard
- The other "off" answers don't offer the switch in their own words — the rule in `system.md` does it for all of them
- A long line on the island, or a card opened later, can cover the card's top — rare, and it can be dragged
- Woken by name with a request that takes over a second to begin, the hello can come first — it is once, and harms nothing
- The agents' cards have the same gap with VoiceOver — older, and a click there can start a job
- "⌃⌥W" is written in the hint — it is fixed in the code
