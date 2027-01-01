# Plan 120: words said wrongly

**Date:** 2026-12-31
**Goal:** the owner heard "taller" said wrongly, and asked for any other such words to be found and fixed.
**Status:** done.

| | |
|---|---|
| The gap | "Taller" is right inside a sentence and wrong as its first word ("teller"). Earlier sweeps heard only the commonest words first |
| Heard | 15,727 words as the first word, in both of Sosia's voices |
| Added | 195 entries in `Pronunciations.swift`: taller, tallest, were, heard, author, timer, headers, installing, menu, quieter and others |
| Then | 42 words given a comma and a small letter as the first word (`SmallLetters.swift`): alive, taller, call, eggs, ninth, envelope and others |
| Ordinary sentences | 55 of 178 written wrongly before, 9 after; those nine sound the same as what was meant |

All of it was judged by two recognisers on the Mac, not by ear. The method, and the words no respelling put right, are in
`docs/research/custom-voice.md`.

## Checklist

- [x] "Taller" and words like it heard in both voices, first, middle and last
- [x] The commonest words and their forms heard as the first word
- [x] A respelling for each that has a good one, and its plural heard
- [x] Tests
- [x] The words left over tried with a comma and a small letter, and with other openings
- [x] "Smaller" on its own, heard by the owner in a film on 1 January 2027: "smahler" in both voices, right with the comma and small letter. Added to `SmallLetters.swift`
- [x] "Shorter" and "floor" heard in five places each, in both voices: right in every sentence, wrong only when the one word is the whole reply. Left as they are: Sosia seldom answers in one word, and the respellings are no better for "shorter" and worse in sentences for "floor"
- [x] 20 sentences before and after, for the owner: `docs/design/advert/next/drafts/words-before-after.m4a`, on their Mac only. Gone by 1 January 2027, and not needed
- [x] Heard by the owner on 1 January 2027, five sentences that begin with such a word, said by Sosia itself: "sounds good"
