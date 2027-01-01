# Plan 115: cards at any size, and twenty notes

**Date:** 2026-12-31
**Goal:** "Make it bigger", "make the camera 60% of my screen", a size for every card in Settings; and up to 20 notes at once.
**Status:** built and reviewed. Not tried by the owner.

## Design

| Decision | Choice | Why |
|---|---|---|
| What grows | Everything on the card: words, buttons, a slider, a camera's picture | A wider card with the same small words helps nobody read |
| How | The card's window says it is on a finer screen, and what it draws is enlarged by as much | Enlarged afterwards, words blur: measured, on a screen at one pixel a point. This way no card needed changing |
| "60% of my screen" | As big as fits in 60% of the width and of the height | A tall card would run off the bottom if only its width counted |
| Limits | From half its size to the screen's edge | Smaller can't be read |
| Settings → Widgets → Size of cards | Usual, Large, Larger, Largest; another size asked for by voice shows there too | |
| By voice | `card_size`: bigger, smaller, a share, back to usual; the newest, one by name, all, or always | "Always" is saved, and is for every card on the screen too. Else only that card changes |
| With the question | `size="60%"` in any card tag | One step, not two |
| Where it grows | Round its middle, then clear of notes and the island | |
| Left alone | The agents' card, and the things to say | They belong to the island |
| Notes | 20, not 4. One more replaces the oldest | The owner asked |

## Checklist

- [x] `CardSize`, with its words and limits
- [x] Drawn sharp at any size, changed while it shows, and when the facts change
- [x] The setting, at once for the cards on screen
- [x] `card_size`, during a review and a presentation too, not after Stop
- [x] The size in a card tag
- [x] Handbook, prompt, SPEC
- [x] 20 notes
- [x] Tests; pictures of three real cards at 60% of the screen looked at
- [x] The overlay's tests show their panels behind the wallpaper, not over the owner's work. Since the review of plans 118 to 123 in any
  test process, however it is started; `SOSIA_OVERLAY_BEHIND=0` shows them. None takes the keyboard there either, which it could from behind
- [x] README and what's new
- [x] Review, and its fixes: with plan 114, and listed there
- [x] Tried by the owner on 1 January 2027 (the test given: bigger, smaller, another screen, Size of cards): "looks good"
- [ ] By hand, the rest: the camera at 60%; the slider and buttons of a big card; more than four notes

**Small faults in how things are drawn, put right on 31 December 2026:**

- [x] A card has one shadow. Its close button threw one of its own onto the card
- [x] The pill's thin rim drew a faint upright line past each end
- [x] With Reduce transparency, or Increase contrast, a task card's caret is solid, as the card is
- [x] The count at the top of a finished video's note stays on one line (plan 119)

**Found while building:** at another size a line of words comes out a point or two taller, once SwiftUI has heard of it. So a card is
measured again a moment later.
