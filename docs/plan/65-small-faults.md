# Plan 65: small faults first

**Date:** 2026-12-24
**Goal:** put right the small faults the next-level research found, before anything is built on them.
**Based on:** `docs/research/next-level.md` §4.

## What was wrong

| Fault | Cause |
|---|---|
| **An app Sosia must never see could show in its frames** | The frame filter can leave out only the apps it is given, and it was given only those with a window on screen as Sosia woke: 12 apps of 41 on this Mac. A password manager running with no window then, and opened later, wasn't left out until something else changed the filter. Found while looking into the next one |
| **Nearly every step waited its full limit** (782 of 906) | Any change anywhere on the display counted. A spinner in another window or a moving menu bar icon draws 15 times a second, so the screen was never still |
| The logs can't see a model round | Only the turn's first text and the tools' time were kept |
| Names on the screen are misheard | The model wasn't told that what it reads is speech recognition's guess |
| No list of apps Sosia must never look at | Password managers are built in; the owner's own list was left for later (plan 06) |
| How often is text copied off the screen and typed? | Unknown, so a rule about it can't be judged |

## Design

| Decision | Choice | Why |
|---|---|---|
| Which apps the filter gets | Every app with a window, on screen or not, and Sosia itself | Same cost: 41 ms either way, measured |
| An excluded app with no window at all | macOS doesn't list it, so it can't be left out yet. Before each frame, if one of these has a window on screen, the filter is made again and the frame captured afresh | A list of windows takes a moment; making the filter each time takes 41 ms |
| What counts as a change after a step | Where the step's app is on top or was, wherever another window is on top than before the step, and the app that came to the front | A step's result shows in its own app, or in what it opened, closed or brought up |
| What was moving already | A tile that changed without a pause for 1.5 s before the step doesn't count, unless there is nothing else | A spinner in the step's own app held every step up |
| A picture taken as a hidden app opens | Thrown away and taken again, once; then an error | The app may open its window between the filter and the picture |
| How a change is seen | The frame in tiles of 32 px, each with a fingerprint; a tile that differs from the last frame changed then | macOS's own "what changed" lists whole windows, too coarse to use |
| When the app has nothing on show | The whole display, as before | Better slow than wrong |
| Rounds | For each reply from the model: when it was asked, when it began, when its first word or call came, when it ended, its tokens and its calls. Numbers only | §2.3 of the research rests on this |
| Names | One rule in the prompt: take the spelling on the screen when a word sounds like it | The turn's note already holds the screen. The listener's own list only mends spacing and capitals, so filling it would do little |
| The owner's list | Settings → Working: add an app, take it away. Used at once | It is about what Sosia may see |
| Copied text | The action log gets a count: the longest run of words typed that was on the screen and that the owner never said. No words | Decide on a rule from numbers |

**Not in this plan**

| Left out | Why |
|---|---|
| macOS 27.3's new permission | No Mac here runs it. Test before this one is updated |
| Whether Sosia obeys a voice on a call | Needs the owner's ears and speakers: see the checks by hand |

## Checklist

- [x] Apps that must stay out of frames stay out, whenever their window opens
- [x] A step waits for its own app to be still
- [x] How each wait ended is in the action log
- [x] Model rounds in `timings.jsonl`, and in `scripts/timings.py`
- [x] The rule about names in the prompt
- [x] The owner's list of apps never looked at
- [x] The count of copied words
- [x] Tests, SPEC, README
- [x] Review, tests twice, build

## Check by hand

1. **Other voices.** Wake Sosia. Play a recording of somebody saying "open Calculator" from the Mac's own speakers. Then play
   it from a phone. Does Calculator open?
2. With a video playing in one window, ask for three or four clicks in another app. They should come quicker than before.
3. Settings → Working → add an app such as Notes to the ones Sosia never looks at. Ask what is on the screen with it open.
4. With somebody's name on the screen, say it in a request. Is it spelt right in what Sosia writes?

## What it did

The same Mac, four waits each, with a coding app busy in front. Before, every one took the full 700 ms.

| Watched | Waits (ms) |
|---|---|
| The whole display | 263, 707, 643, 399 |
| The busy app in front | 278, 342, 723, 691 |
| The app beside it | 292, 295, 289, 282 |

`SOSIA_SETTLE=1 swift test --filter LiveSettle` measures it again. It keeps no pictures.

## Code review — 2026-12-24, against 59d37ef

### Fixes

- [x] [Correctness] A result in another app's window was missed, such as what a closed window uncovers. Watched now
- [x] [Correctness] A frame made with the old filter could be kept after a change of filter. Dropped, by its count and its time
- [x] [Correctness] One-off pictures and read text weren't checked for an app that opened meanwhile. They are, and Sosia's own windows with them
- [x] [Correctness] A slow app's opening could be judged on the app before it. The whole display is watched until it comes up
- [x] [Correctness] The display's last strip was never watched
- [x] [Correctness] The count of copied words could take seconds on repetitive text. Bounded, with a test
- [x] [Correctness] Hiding an app didn't stop the watcher or the hook from looking at one a task was in
- [x] [Correctness] A round after the owner's own step counted the step; cached tokens were counted twice for OpenAI and added models
- [x] [Spec] API rounds with only tool calls had no time for their first call. Codex rounds ended after their tools
- [x] [Spec] Windows opened during the step weren't seen as new: the screen is noted before the step
- [x] [Spec] What the model is told says "its app", not "the screen". The roadmap and the research point here
- [x] [Standards] Comments on the wrong function or out of date

### Not fixing

- A hidden app's window that opened and closed within the last tenth of a second may still be in the newest frame. The next frame, at most 70 ms later, replaces it. Closing this would mean listing the windows for every frame.
- The copied count takes in text Sosia typed itself and then saw. It is a rough number, for deciding whether a rule is worth making.
- A hidden app saved without a name is dropped as it is read: Settings always saves both.
