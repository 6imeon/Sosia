# The bar and the reply box

**Date:** 2026-12-23
**Status:** both chosen. Built in `docs/plan/56-replies-where-theres-room.md`.

## Chosen by the owner

- The bar: design 1, "Lit edge", in `docs/design/reply-box.html`. No arrows: the speed is not shown.
- The reply: number 18 of the twenty, "Note where there's room", as first drawn. The five takes on it stay as a
  record.
- Before that, the box: none of the first five. Twenty more are in `docs/design/reply-ideas.html`. Three of them can appear
  anywhere on the screen, as notes do.

## What is wrong with today's box

- It widens from its middle as words arrive, so the text slides sideways.
- Every line has the same weight, and a reply past eight lines is cut off.
- An old reply comes back during a long job. `Conversation.showNotice` covers the reply with "Using your pointer",
  then `noticeRead` shows the reply again. It does this for every step that uses the pointer.

## What we learned

| Finding | What it means here |
|---|---|
| Readers must track moving text with their eyes ([reading rates for moving text](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC5562726/)) | Words fade in where they will stay. The shape, light and material do the moving. |
| Streamed text usually fades in by word, over about 150 ms, at a steady pace apart from the network's ([Streamdown](https://streamdown.ai/en/docs/animation), [Upstash](https://upstash.com/blog/smooth-streaming)) | Reuse `NotePacer` (plan 54). |
| Drops are distance fields joined with a smooth minimum ([GameDev.net](https://gamedev.net/shaderlab/28-smooth-sdf-blending/)) | The overlay's Metal shaders can do this. |
| Glass bends a picture of what is behind it ([part 1 of a WebGL2 write-up](https://javascript.plainenglish.io/building-real-liquid-glass-for-the-web-with-webgl2-shaders-part-1-fd6c8dc9f6da)) | Our own glass or ball would need live screen capture. macOS 26's glass does not, but looks as Apple made it. |

## Number 18, and five takes on it

The owner likes 18, "Note where there's room", and asked for five takes on it beside the original:
`docs/design/reply-notes.html`.

| Take | What changes from 18 | Work |
|---|---|---|
| 18A The orb brings it | The orb itself flies over, sits on the note's corner and pulses with Sosia's voice | Medium |
| 18B Made of the orb | A piece of the orb swims across and opens into a note of the same swirling light | Medium |
| 18C On a line of light | A line joins the note to the orb, with a bead of light for each word. It can be dragged | Medium |
| 18D Glass | The spark lands and the spot turns to thick glass | Easy with macOS's glass, hard to match exactly |
| 18E One thought at a time | One sentence a note. The last tucks in behind; pointing at them fans them out | Medium |

The bar's sound wave was in the Lit edge design the owner chose, and was left out of the twenty by mistake. It is back
on both pages: it moves with the owner's voice while Sosia listens, breathes slowly in a quiet room, and is flat while
Sosia thinks or replies. In the app it would follow the microphone level the overlay already reads each frame.

## Settled in the build

| Question | Answer |
|---|---|
| Light screens | The note picks light or dark from what is behind it, as notes do. The bar is always dark. |
| Very long replies | Up to 1,200 letters. The note grows, and its words shrink a little only if it would not fit the screen. |
| Reduce Motion | No spark, light or ripple. The note fades. |
| The message that came back | Confirmed by a test that plays a long job with several pointer steps. The reply and notices now have separate channels. |
