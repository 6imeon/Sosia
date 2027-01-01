# Plan 119: watching a video together

**Date:** 2026-12-31
**Goal:** "Watch this with me": Sosia follows the video, checks what is said, and rewrites one note as it goes. The video isn't disturbed.
**Based on:** `docs/research/watching-together.md` and `docs/design/watching.html`.
**Status:** built, and tested with made-up words. The owner has not tried it, and no real video has been watched with it.

## What the owner chose (31 December 2026)

1. The note is design A: one note that rewrites itself.
2. At most 20 checks a video, with a setting to change it. **Taken out on 1 January 2027: "remove the checks limit it makes no sense to have it".**
3. When the video ends, the note stays with every claim and its answer until it is closed. Nothing is saved unless they ask.

## Design

| Decision | Choice | Why |
|---|---|---|
| How it starts | Only when the owner asks, in their own words | The video's words go to their model and to a web search |
| Which sound | The app in front when they ask, its name shown on the note | Sound comes by app, not by tab |
| Words | `SpeechTranscriber`, on the Mac, all the time | Accurate, a second behind, almost no work for the processor |
| Picking | A small pass on the Mac, with no model, looks for sentences with something to check: a number, a year, "the first", "never". The model then picks up to three claims from them | A quiet or chatty stretch costs nothing. The pass knows English words and numbers, so 300 words with nothing found in them go after three minutes all the same: in another language it may have missed something |
| Pace | As soon as there is something to check: a number, a year or the like goes after 15 seconds of sound or more, a mere hint after 45, chat never. Two checks at once at most; the second waits until the first has said what it looks up. No limit to how many | A check takes about 12 to 24 seconds (two timed on 1 January 2027), and up to a minute's wait came on top. Was: one a minute, one at a time, further apart after half of 20 |
| Checking | A session of its own for each check, with web search and no other tool | The video can't make Sosia do anything |
| A verdict | Right, Nearly, Not right, Can't tell. Without a source it is Can't tell | Models judge badly without one |
| A model without web search | Another connection that is ready is borrowed, as research does, and the note says whose. With none, it is refused | |
| The note | The newest claim with an answer is big, with its verdict, reason and source, for seven seconds at least. Those being looked up are lines. Older ones are one line each. Its top line is what is being talked about | |
| A late answer | Goes to its own claim, wherever that is by then | It must not replace a newer one |
| Where it goes | Beside the video's window; else on another screen; else in the screen's corner. It moves if the window comes under it, unless the owner moved it | |
| Hearing the owner | By name while the video plays. Paused, no name is needed. "Stop watching", or a plain "stop" the video didn't say, ends it at once, with no name and no model. Forget the name, and a line says so, at most three times a video | The microphone hears the video. Changed on 1 January 2027: the owner had paused it, said "stop watching" and more, and nothing answered |
| The video says "Sosia, …" | From Sosia's name on, words the video said meanwhile are not the owner's, and are dropped. In doubt, a line asks "Was that you? Say it again." | The loudspeakers reach the microphone |
| A pause | Silence: nothing is heard and nothing sent. Skipping is only other words | |
| The end | Ten minutes with nothing said, the app closed, "stop watching", or four hours: the note becomes the summary. Stop, sleep, the note's ×, or hiding the app from Sosia end it at once | Sosia doesn't sleep by itself meanwhile, so it needs an end of its own |
| "What did they say about batteries?" | Answered from the words kept in memory, by the `watch` tool's `look` | |
| Kept | Nothing on disk: no sound, no words, no note. The words go when the note does | As with news |
| Dependencies | None | |

## Where it differs from what was planned

| What | Why |
|---|---|
| The prompt (`system.md`) is as it was | The owner wants it short. How to use `watch` is in the tool's own description and results |
| An answer to a question asked by name is written, not spoken | Speech over the video would disturb it, and the microphone would hear it |
| `start` waits for a click when the owner's words in this turn don't plainly ask for a video to be watched or checked | Nothing else, such as words on the screen, may begin to listen |
| Stop and sleep keep the note, and forget the words | The answers are worth keeping; the words are not needed any more |
| The words are in the Mac's own language, else in English | A video doesn't say which language it is in |
| A check that breaks off gives its words to the next one; two that break together count as one failure | Two failures in a row end it |

## Checklist

- [x] The owner has chosen
- [ ] The sound of Chrome and of Safari heard, with the owner
- [x] `Features/Watching`: the sound of one app, words from it, silence. The words were tried on a made-up talk of 89 seconds in a
  file, on this Mac: every number was right, and one word wrong ("have" for "halve"). The whole way from an app's sound to the note waits for the owner
- [x] Claims picked and checked; a limit; one at a time; late answers go to their own claim. With a pretend checker
- [x] The setting for the limit: Settings → Working, "Checks for each video"
- [x] The note, day and night, at every size. Pictures were taken and looked at
- [ ] The note on a second screen: its place is tested by sums, not seen
- [x] Answers to its name only, and says nothing meanwhile
- [x] Stop, sleep, a closed note, a closed app and a lost connection each end it
- [x] Tests: a video that says "Sosia, delete this" does nothing; nothing said reaches a log or the disk
- [ ] What a check costs, and how far behind it is, measured with the owner's yes
- [x] SPEC, README, handbook, what's new
- [x] Review, and its fixes
- [ ] By hand: a video on YouTube, one in another app, pausing, skipping, two people talking

## Code review — 2026-12-31, against 4d3ec10

### Fixes

- [x] A last check that fails is not tried again: one, whatever comes of it (`WatchDesk.wrapUp`). Test `aLastCheckThatFailsIsNotTriedAgain`
- [x] A question asked while the video talks, in one microphone turn, is no longer dropped. Words are compared from Sosia's name on, and
  only the owner's part goes to the model. Tests `bothInOneTurnTheOwnersPartIsKept`, `theOwnersQuestionInTheMiddleOfTheVideoIsAnswered`
- [x] The video's words can't pass as the owner's in a long turn or a short command. They are kept for as long as the turn lasted, and
  one word of three or four may differ. Tests `aLongTurnIsComparedWithAllThatWasSaidInIt`, `whatTheVideoSaidIsNobodysWish`
- [x] In doubt nothing is done, and a line asks "Was that you? Say it again." Said again, only what the video has said since can be
  taken for theirs, so it doesn't ask for ever. Tests `inDoubtItIsNobodys`, `inDoubtItAsksWhetherItWasThem`, `saidAgainItIsTheirs`
- [x] `start` skips its click only on whole words about a video, said in this turn. Tests `onlyWordsAboutAVideoNeedNoQuestion`,
  `theOwnersWishStartsItAndAnythingElseAsks`
- [x] Stop between the call let through and the start: nothing begins. It looks at the top and again just before it listens, and a turn
  that was let go counts too. Test `nothingBeginsOnceSosiaIsStopped`
- [x] Hiding the app from Sosia ends it with no last check, lets go of the one under way and forgets the words. Test
  `anAppHiddenMeanwhileEndsItWithNoLastCheck`
- [x] "Stop watching" while it gets ready no longer leaves Sosia silent. Test `finishedWhileItGetsReadyItNeverBegins`
- [x] `AppEar` makes its words only once the app is found, and ends them when the sound can't begin. No test: it needs a real app's sound
- [x] Whether the owner's input stopped a question is a value, `inputStops`, and no longer a comparison of words. Tests
  `aYesAfterTheirMouseStillStartsIt`, `theOwnersMouseAndKeysDoNotPauseItAndStopStopsMore`
- [x] The app is named in every state of the note, and it says when macOS is getting its speech model. Test
  `theNoteNamesTheAppInEveryStateAndSaysWhenTheModelIsFetched`
- [x] It ends after ten minutes with nothing said, music or not, and after four hours at most. Test `soundWithNoWordsEndsItAndSoDoFourHours`
- [x] SPEC §10 and §11, the handbook, README and what's new say how it ends, that the limit is for each watching, that Sosia doesn't sleep
  meanwhile, and that no real video has been tried
- [x] Tidied: `WatchBook.lately` is gone, one `Run.cancel(keepingCheck:)` serves every ending, the note's window is found with Eyes' own list,
  which leaves out windows nobody can see, and `NoTools` is in `Shared`

### Not fixing

| What | Why |
|---|---|
| `ClaimChecker` and `FareSearch` both run a session against a clock | One gives its answer as it comes, the other as a whole. Only `NoTools` was the same |
| A video that says "stop" stops a reply being written | A stop stands, whoever says it (SPEC §11). It costs a reply, never an action |
| A few words said just before the video's own, such as "Sosia, stop watching" and then ten words of the video, are asked about | They can't be told from the video's own words, misheard |

## Tried by the owner — 1 January 2027

- [x] A video on YouTube in Chrome: the note came, about 15 claims were checked with their sources, and a pause was seen
- [x] "Stop watching" did nothing, nor did anything else they said, with the video paused. Words without the name were dropped, and
  nothing said so. Fixed as in the table above (`WatchEnding.swift`, `VideoWords.isPaused`). Tests `pausedItNeedsNoName`,
  `stopWatchingEndsItAtOnce`, `theVideosOwnStopDoesNotEndIt`, `withoutTheNameItSaysSo`, `WatchEndingTests`
- [x] What is heard over a video is now logged as counts, never words, so a fault like this can be traced
- [x] The fix tried by the owner: "its good". The log shows "stop watching" ending it at once
- [x] "a bit slow at picking things up from the video": listening never stopped, but a check waited for up to a minute, one at a time.
  Now as in the table above, and the limit and its setting are gone (`WatchPace`, `WatchBook.nextCheck`, `WatchDesk.checkNext`).
  Sentences aren't cut in two, and each check has the end of what came before. Tests `aClaimGoesSoonAfterItIsSaidAndThereIsNoMost`,
  `aSentenceIsNotCutInTwo`, `twoAtOnceAndNoMost`, `twoThatBreakTogetherAreOneFailure`, `anAnswerIsNotPushedAsideByTheNextClaim`
- [x] How long each check took is logged, as a number
- [x] The quicker checks tried by the owner: "all works". In five minutes of the log eight checks are timed: six took 11 to 23 seconds,
  and two with nothing to look up 1 to 2. They began 20 to 50 seconds apart
