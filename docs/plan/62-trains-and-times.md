# Plan 62: directions by train, and for a time

**Status:** built.
**Asked for:** "i tried give me directions by train from london to york today but didnt get anything".

## What was wrong

| Fault | What happened |
|---|---|
| "Train" was not in the model's list of ways | It asked for "transit", so buses were let in |
| The route that arrived first won | At one in the morning that was 7 h 24 of night buses, not the morning's train |
| A day or time was dropped without a word | A trip for tomorrow was planned for now |

Sosia's log holds no words and no addresses, so what was said that night is not known. The log shows two cards at 00:54,
then web pages opened in the browser from 01:00. The faults above were found by asking the same question again.

## Design

| Question | Choice |
|---|---|
| By train | `by="train"`. Outside London: rail, metro and tram, no buses. In London: the tube and trains, as before |
| Which route | Soon there and not long on the way: the least of twice the arrival less the start. To arrive by a time, it leaves late and is there in time |
| Day and time | `leave="tomorrow 09:00"`, `arrive="Saturday 17:30"`. A day alone leaves at eight, for `arrive` too. An hour alone is the next one. A weekday whose hour has gone is next week's. The hour is the place's own, and each end is shown on its own clock |
| A time that has gone | Said plainly. Up to an hour ago counts as now |
| Another day than asked | The card and the spoken line say the day, so Boxing Day's "first train on Sunday" is plain |
| No way of the kind asked for | "I couldn't find a way by train", then the next best, or Apple's total for all public transport |
| Walking, cycling, driving | Shown for the time asked for: when to leave, to be there by it |
| "In two hours" | Each turn's note now gives the model the time as well as the date |
| Follow-ups | The turn's note says when each way leaves |
| The buttons | Open the trip for now: neither map app is told the time |
| Web pages | The model is told that the card is the whole answer, and to open a site only when asked |
| What is sent | The time too, to Apple, TfL and Transitous. The settings say so |

## Measured, 24 December 2026, soon after 01:00

| Trip | Answer | First answer |
|---|---|---|
| London to York, by train | 4 h 6, leaving at 05:33 | 0.3 s |
| The same, public transport | 4 h 4, leaving at 05:01. It was 7 h 24 | 0.7 s |
| The same, tomorrow at 09:00 | 2 h 16, on Sunday at 08:05: no trains run before | 0.3 s |
| Oxford Circus to Wimbledon, today at 09:00 | 44 min, leaving at 09:02 | 1.3 s |

Opus 5.6, Sonnet 5.6 and Haiku 5.5 each wrote the right tag for five of five questions, in 0.6 to 2.4 s.

## Checklist

- [x] "Train" in the model's list
- [x] The best route, not the first to arrive
- [x] Leave and arrive times, for all three services
- [x] The day in the card and in the spoken line
- [x] Tests, and the real trips again
- [x] SPEC and settings words
- [x] Review, tests twice, build

## Check by hand

1. "Give me directions by train from London to York today." A card with a train, when it leaves and its map.
2. "And tomorrow at nine?" The card names the day.
3. "I need to be at Heathrow by five this afternoon from King's Cross." It leaves in time.

## Code review — 24 December 2026, against ee64381

### Fixes

- [x] [Correctness, Spec] "Tuesday", "Thursday", "Today" and "Tomorrow" lost their T, so no trip was found. Every weekday is tested.
- [x] [Correctness] A London to Paris train was shown leaving on the clock of Paris. Each end has its own clock.
- [x] [Correctness] An hour with no day that had just passed meant tomorrow. It means now.
- [x] [Correctness] "Saturday 09:00" said on Saturday afternoon was refused. It is next Saturday.
- [x] [Correctness, Spec] With no train, Apple's total for everything was given without a word.
- [x] [Correctness, Spec] A missing train from London said "by tube".
- [x] [Correctness, Spec] Driving, walking and cycling didn't say when to leave, or the day.
- [x] [Correctness] The model wasn't told when a trip leaves, so couldn't answer a follow-up.
- [x] [Correctness, Spec] "In York on Saturday" meant by eight in the morning.
- [x] [Correctness] "Tonight" meant now. It is from seven. "Morning", "afternoon" and "evening" are read too.
- [x] [Correctness] "In two hours" had to be guessed. The model now has the time.
- [x] [Standards] Two wrong comments, one name for two things, and the times worked out twice.
- [x] [Spec] Plan 58, SPEC and the model's words on fares and buttons.

### Not fixing

Nothing.
