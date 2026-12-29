# Plan 108: Review a game

**Date:** 2026-12-28
**Goal:** "The deer's feet slid just then." Sosia has the last 30 seconds, finds the moment, and shows the movement.
**Based on:** `docs/research/review-together.md`. **Needs:** plans 106 and 107. **State:** Built on 28 December 2026. Offroad World over the full screen still has to be measured, with the owner. To be tried by them.

## What it does

| The owner says or does | What happens |
|---|---|
| "Review this with me", in a game | As plan 106, and the last 30 seconds are kept in memory |
| "The shadow under this tree looks wrong" | One clear picture |
| "Its feet slid just then" | A strip: eight frames from that moment in one picture, with the times on them |
| "No, a bit before that" | An earlier strip |
| "Finish the review" | The 30 seconds go. Only the pictures on the list stay |

## Decisions

| Question | Decision | Why |
|---|---|---|
| How are the 30 seconds kept? | HEVC, 1280 wide, 15 a second, in memory only. The film round the newest four remarks stays as long as the review is on, up to 20 seconds each | Measured: 1.3% of one core and 15 MB, against 200 MB as JPEGs. "A bit before that" often comes later than 30 seconds |
| Which moment? | First, eight moments from four seconds before they began to speak until they stopped, or four seconds after they began. The model can ask for others, up to 12 seconds before, and closer round a point | They speak after it happens. Closer shows a foot at the film's full size |
| Clear enough? | A thing that stands still gets a full picture as well, taken at the first sound | 1280 wide is for movement |
| Where was it? | What the game puts in its window's title. Sosia offers to have the agent add that, once | A game has no address, and any engine can do it |
| Back to the place, to check again? | If the game takes a place in its address, Sosia opens it there. If not, the owner drives | Not every game can jump |
| The game's own sound | "Only my voice", or the key to talk. Sosia suggests headphones if it keeps mishearing | It comes through the speakers |
| Too much for the Mac? | If the Mac runs hot or is in Low Power Mode, it goes to 4 a second, and the island says "fewer frames" | The game matters more. No program can see another's frame rate, so "the game gets slower" isn't noticed by itself |
| What is filmed? | An app that calls itself a game, or what the model starts as one that moves. A site or a deck isn't | Film costs a little all the time |
| Passwords? | The window is searched every two seconds. Film counts only between two searches that both found nothing | A search for every frame would cost more than the film |
| A movement, looked at again? | Sosia films the window for six seconds while the owner makes it happen, and shows the two strips side by side | One picture can't show that a foot no longer slides |

## How it is built

| Part | Where |
|---|---|
| Which film is kept, and which may be used. No screen, no video: only times | `Core/Eyes/Film/FilmRoll.swift` |
| Filming a window, packing and unpacking | `Core/Eyes/Film/WindowReel.swift` |
| The strip, with its times | `Core/Eyes/Film/FilmStrip.swift` |
| When to film, and the search for passwords | `Features/Review/ReviewReel.swift` |
| `moves` and `moment` | `ReviewTool.swift` |

**Measured on 28 December 2026**, with the test window from the research (1440 × 900 points, 60 frames a second), filmed for 40
seconds with the finished code: 14 MB held for 29 seconds, 0.14 seconds for a strip, and no more late frames than without (one in
45 seconds). That is a light window, not a heavy game over the full screen.

**Left out:** film files, sound, reading the game's own state, playing it for them.

## Checklist

### Before building
- [ ] Measured with a heavy game over the full screen, on and off, one minute each: frames a second, the slowest frames, heat. Offroad World, with the owner's
  yes. If it costs more than 2 frames in 60, change the design first

### Build
- [x] The 30 seconds, kept on the Mac's video chip. Dropped at pause, finish, Stop and sleep. Never on disk
- [x] Frames from any moment in it, and the strip
- [x] "Just then", "a bit before", "while it was turning"
- [x] The place from the title or from `#at=` in the address, and the offer to have it added, once
- [x] The sign and the island over a full-screen game, without taking the keyboard or mouse from it. They are panels that let
  every click through and never take the keys; seen over a real full-screen game only when the owner tries it
- [x] Fewer frames when the Mac is hot or on low power

### Test
- [x] The buffer never holds more than 30 seconds, over ten minutes
- [x] Frames that show their own number, packed and unpacked: the strip has the right ones
- [x] Nothing is left in memory or on disk after each way of ending

### Finish
- [x] SPEC §8 and §11
- [x] `sosia-code-review`, and its fixes
- [x] Tried by the owner over the full screen (29 December): Offroad World, five remarks, sent and checked

## Code review — 28 December 2026, against 59c4d81

### Fixes
- [x] [Correctness] Playing the game while Sosia looked again counted as taking over, and ended the look. Now only Stop does, or
  going to another window
- [x] [Safety] Looking again searched for passwords only before and after its six seconds. It does every two seconds, as in a review
- [x] [Correctness] A remark joined to a still thing turned that into a movement
- [x] [Correctness] Another moment for one thing could be written over a strip that the other half of a split still used
- [x] [Spec] The strip of a remark nobody had named stayed on disk. It goes when the review is closed
- [x] [Correctness] With no clear picture, the strip was announced to the model as one
- [x] [Correctness] The second half of a split couldn't have another moment; a dropped remark's film stayed in memory
- [x] [Correctness] A change to the list could end the look that was going on
- [x] [Correctness] Fewer frames on a hot Mac threw away what had been filmed
- [x] [Safety] Two searches for passwords that overlap: an older, clear one could undo a newer one
- [x] [Correctness] Film could be joined across a break
- [x] [Spec] The 30 seconds were promised even when no picture could be taken

### Not fixing
- A window that changes size starts its film afresh: the film has one size. It is a few seconds, once
- The game's own speed isn't watched, as no program can see another's. Only heat and Low Power Mode count
