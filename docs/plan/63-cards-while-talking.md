# Plan 63: cards while anyone talks

**Status:** built.
**Asked for:** "ive noticed for the drag if im speaking or it is speaking i cant drag or delete widget".

## What was wrong

A card took the mouse only while Sosia listened or rested. The rule was there so that none of Sosia's own clicks, meant for
the app beneath, could land on a card. But it also shut the cards while the owner spoke, and while Sosia spoke, thought or
waited, when most of the time nothing was being clicked.

## Design

| Question | Choice |
|---|---|
| When can the owner click, drag or close a card | At any time but during one of Sosia's own clicks, drags, scrolls or drawings |
| How Sosia's clicks still miss the cards | Each pointer step first shuts every card, and waits until that is done. It was only told before, and nothing waited |
| After a step | A card opens again at the owner's next move of the pointer, as the step's last events may still be on their way |
| Notes and replies | The same rule, so their × works too |
| Moving the mouse while Sosia works | Still pauses Sosia, as any real input does |
| While a question waits for Return | A card can be moved out of the way. That doesn't answer the question |
| In a lesson, when it is the owner's turn | A press on a card doesn't count as the step Sosia showed |
| The owner is pressing a card as a step starts | The step waits for them to let go, for three seconds at most |
| A card still being written | Takes no clicks until it is done, as before |

## Checklist

- [x] A pointer step shuts the cards and waits
- [x] Cards and notes open whoever is talking
- [x] Tests: every state of Sosia, the order of a step, and a step that fails
- [x] SPEC, plans 24, 57 and 61
- [x] Review, tests twice, build

## Check by hand

1. Ask for the weather. While Sosia says it, drag the card, then close it.
2. Drag a card while you are talking.
3. Ask Sosia to click something under a card. The click reaches the app.
4. In a lesson, drag a card aside when Sosia says "Your turn". It goes on waiting.

## Code review — 24 December 2026, against 411e50c

### Fixes

- [x] [Correctness] In a lesson, dragging or closing a card would have counted as clicking what was under it.
- [x] [Correctness] A step that started while the owner was pressing a card could have lost its click to that card.
- [x] [Spec] The test of a shut card passed without the rule. It now puts the pointer on the card, and tries two steps at
  once and the owner's own moves.
- [x] [Standards] Plans 24 and 57 gave the old rule.

### Not fixing

Nothing.
