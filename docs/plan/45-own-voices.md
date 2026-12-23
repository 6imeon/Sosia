# Plan 45: Voices of Sosia's own

**Date:** 2026-12-22
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/custom-voice.md`. From the owner: "add both and make the guy default", and "they sound
good but can't pronounce read, keep saying red on both voices".

## Goal

Sosia speaks with a voice made for it, on the Mac, with nothing streamed.

**Done means:**

- Settings offers Deep calm man, Low calm woman, Maeve and Apple; Deep calm man is the standard;
- a fresh clone that runs `scripts/fetch-phonon.sh` has both new voices, with no other step;
- "Shall I read it to you?" is said "reed", and "I've already read it" is said "red".

## Left out

| What | Why |
|---|---|
| Changing voice without a restart | As now: the talk loop holds its voice. |
| Other words with two sounds ("live", "lead", "close") | Not heard to go wrong yet. They go in `Heteronyms` when they do. |
| Making voices inside Sosia | Phonon's public model has no voice encoder. |

## Design

| Question | Choice | Why |
|---|---|---|
| Where the files live | `Sources/Speaker/Voices/`, built into the app | They come with the clone. |
| How Phonon finds them | Copied to the model folder's `voices/` just before the model loads, when missing or different | Phonon looks nowhere else, and fetching the model replaces that folder whole. |
| Owners on Maeve | The old saved name, `phonon`, is now unknown, so it reads as the standard voice; Maeve is saved as `maeve` | Every settings file holds `phonon`, chosen or not. The owner asked for the new voice. |
| A voice that isn't there | An error, so Apple's voice speaks | Phonon would speak with its first voice and say nothing. |
| `sosia-sim` | Keeps Maeve | Its runs compare with those recorded in plan 05. |
| "read" | Respelt "reed" or "red" from the words around it, in `PhononVoice` only; left alone where unclear | Phonon guesses. The screen and Apple's voice keep the spelling. |

No new dependency.

## Checklist

- [x] Both voice files in `Sources/Speaker/Voices/`, allowed by `.gitignore`, `check-staged.sh` and `CLAUDE.md`.
- [x] `OwnVoices`: puts a voice in the model folder before Phonon loads.
- [x] `PhononVoice`: a voice that isn't there is an error.
- [x] `VoiceChoice`: four voices with their titles; Deep calm man the standard; Settings lists them.
- [x] Settings saved with `phonon` move to the standard voice.
- [x] `Heteronyms`: "read" as it sounds.
- [x] `Pronunciations` (added 2026-12-23, after the owner heard "deleted", "saucepan" and "democracies" go wrong):
  words Phonon says wrongly, respelt. Eight words so far, each checked in all three voices.
- [x] `sosia-say --phonon-voice NAME`, to try a voice file by name.
- [x] Tests: the voices install and speak, a missing one fails, saved settings, "read" in about 60 sentences.
- [x] README and SPEC §6.2.

## Hand tests (at the end)

1. Start Sosia: it speaks as Deep calm man. Settings → Voice shows it chosen.
2. Choose Low calm woman and restart Sosia: it speaks as her.
3. Ask "Can you read me the first line on screen?" and listen for "reed".

## Code review — 2026-12-22, against b93e26d

### Fixes

- [x] [Correctness] "read" went to "red" in everyday sentences: "All you have to do is read it", "You have read
  access", "The disk is read only", "such as read and write", Heteronyms.swift — permissions and "is read" before
  an object have their own rules, ahead of "have" and "is".
- [x] [Correctness] A time near "read" forced "red" even when it described the message ("read the one from last
  night") — only "she read it" and "I read it last night" count now.
- [x] [Correctness] "Read" at the start of a sentence was always "reed", wrong for "Read and archived three emails"
  — the rule is gone; Phonon says instructions right by itself.
- [x] [Correctness] Non-breaking hyphens and en dashes weren't seen in "read-only" — all hyphens are.
- [x] [Spec] "Shall I open it and read it to you?" was left to Phonon — a second verb after the helper's is covered.
- [x] [Correctness] A failed voice was logged without a reason — the error's kind and number are logged, never its
  text.
- [x] [Correctness] A missing voice was found only after loading the model — looked for before.
- [x] [Spec] `sosia-sim` changed voice, so its runs no longer compared with plan 05 — back to Maeve.
- [x] [Standards] Stale: README's licence section, `sosia-sim`'s usage, plan 04's owner check, `fetch-phonon.sh`,
  where the voices' source files are — corrected.
- [x] [Standards] Phonon was missing from the third-party notices — added, with where the voices came from.
- [x] [Standards] Sosia's own voices were listed in more than one place — `OwnVoices.all`.
- [x] [Spec] No roadmap row — added.

### Not fixing

- "I've set all five to read." is said "reed" — "I've set an article to read" is the same shape, and commoner.
- `title` and `phononName` switch over the same cases — the compiler catches a missing one.
- A Phonon voice name is a bare string — `--phonon-voice` takes any file's name.
- `check-staged.sh` misses a renamed file and a name with an accent — older than this plan; worth its own fix.
- Some `ConversationTests` fail now and then on timing, at b93e26d too. The two seen here,
  `talkingOverItStopsItAndTheNextTurnSaysWhatWasHeard` and
  `whileAStepWaitsForReturnSpeechNeitherApprovesNorStartsATurn`, now wait for the transcript; the others are older
  than this plan and need their own look.
- Plans 40 to 44 have no roadmap row — older than this plan.
