# Plan 61: moving widgets by hand

**Status:** built.
**Asked for:** "make it so i can move the widgets around".

## Design

| Question | Choice |
|---|---|
| Where to hold it | Anywhere on the card that isn't a button, a thing to tick or a slider. It moves once the pointer has gone 3 points |
| Once let go | It stays where it was put. If part of it is off the screen, it comes back in by as little as it takes |
| Other screens | It can be dragged to any of them |
| How long it stays | Until it is closed, or Stop. Someone who places a card wants to keep it. It doesn't count towards the three at most |
| More of it comes, or it changes height | Its top-left corner stays. It moves up only when it has no room below |
| New widgets, notes and replies | Keep clear of where it is now |
| Dragged over another card | It goes on top |
| Whose hand | Only the owner's own mouse, as with a widget's buttons. Never Sosia's pointer. A drag can't start during one of Sosia's own pointer steps (plan 63; at first, only while Sosia listened or rested). While Sosia acts, it pauses it, as any real input does |
| Esc twice while Sosia sleeps | Takes away cards that would go by themselves. When only placed cards and lists are left, Esc is the front app's again: they have a × |
| The next widget | Opens where there is room, as before. No place is remembered |

## Checklist

- [x] Dragging, and letting go
- [x] It keeps its place, on the screen, for as long as it is wanted
- [x] Buttons and sliders still work, tested with mouse events sent to a card
- [x] SPEC
- [x] Review, tests twice, build

## Check by hand

1. Drag a weather card by its title. It follows the pointer, and stays past a minute and a half.
2. Drag it half off the screen and let go. It comes back in.
3. Drag it to another screen.
4. Drag the slider on a currency card. The amount changes and the card doesn't move.
5. Set a timer, drag it to a corner, and put Sosia to sleep. It stays there, and rings there.

## Code review — 24 December 2026, against 089e8e6

### Fixes

- [x] [Correctness] A drag SwiftUI cancelled left the card held, so the next one jumped or did nothing. Another press starts afresh
- [x] [Correctness] Placed cards kept Esc twice for Sosia for hours after it slept. Lists to tick did too
- [x] [Correctness] A tall card dropped on a short screen lost its last parts for good
- [x] [Correctness] A quick flick of a slider could move the card. Where the press began is what counts
- [x] [Correctness] A card in the owner's hand could have stopped a click of Sosia's own reaching the app beneath
- [x] [Correctness] A button pressed with a slip of the hand was tested over 2 points only. Now 24
- [x] [Standards] Two comments, and the plan's words on who can move a card

### Not fixing

- VoiceOver has no way to move a card. It reads them wherever they are.
