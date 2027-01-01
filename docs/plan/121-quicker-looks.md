# Plan 121: quicker looks

**Date:** 2026-12-31
**Goal:** Sosia waits less after each step to see what it did, and what it sees is as good as before.
**Based on:** `docs/research/where-the-time-goes.md`, "Looking".
**Status:** built and reviewed. To be tried by the owner.

| Part | Before | After |
|---|---|---|
| A new picture of the screen | 90 ms | 49 ms |
| A picture of one app | 77 ms | 36 ms |
| Waiting for the screen to settle after a change | 254–499 ms | 16 to 31 ms less |
| Finding a whiteboard's labels, on a busy Mac | 472 ms | 295 ms |

Nobody would notice one of these. A job of 50 steps gets a few seconds back.

## How

| Choice | Why |
|---|---|
| The last capture filter is used again | Making one lists every window, which takes longer than the picture |
| It is made anew when the display or the hidden apps change, when a hidden app it doesn't know shows a window, or when a picture fails | A hidden app and Sosia's own overlay are never in a picture. After each picture it is checked again, as before |
| 60 frames a second only while a step is waited for, else 15 | A change is seen sooner. With a video playing, 60 all the time costs about 16% of a core |
| The rule for "still" stays | Shorter gaps gave wrong pictures |
| Labels are read the quick way, and the careful way too when one is missing | The quick way alone lost labels on small boards. Together they lose none |
| Excalidraw's zoom is still read the careful way | A wrong digit there would put a whole drawing in the wrong place |

## Checklist

- [x] The filter is kept. 16 checks with test apps: moved, closed, new, hidden, restarted, one app only. A hidden app that kept starting
  while 398 pictures were taken was in none
- [x] The stream is quicker while a step is waited for. The right picture each time: 210 of 210 before, 198 of 198 after. 12 more
  were set aside, as another app's window had opened over the test window
- [x] Labels: quick, then careful. Other languages checked
- [x] Tests, SPEC §8.1, the research
- [x] Reviewed
- [ ] Tried by the owner

## Not done

| What | Why |
|---|---|
| JPEG quality 0.5 or 0.6 | Small text reads worse: 47.7% of the words at 0.75, 43.9% at 0.6 and 39.5% at 0.5 on a big screen |
| Remembering which words are risky (4.1 to 1.2 ms) | A stored safety answer for 3 ms |
| Writing a look's text as bytes (0.44 to 0.11 ms) | A second copy of the format for a third of a millisecond |
| Keeping the filter for a waiting task's small picture (50 ms) | It is taken every 3 s, and nobody waits for it |

## Left open

- [ ] **Begin the look and its picture while the screen settles**, and throw them away if it changes: about 50 ms a step (estimate). Chrome may bring
  its accessibility tree up to date after the pixels are still, and a look begun early would then be old with nothing to show it. To be
  measured with a real browser first, with the owner's yes
- [ ] **Send only the part of the picture that changed.** The next step, and the biggest: a typed line would cost 76 tokens, not 1,960
  (the table is in the research). It needs a real model, to see that it clicks as well

## Code review — 2026-12-31, against 4d3ec10

Of plans 118, 121, 122 and 123 together. There was nothing to fix in this one.
