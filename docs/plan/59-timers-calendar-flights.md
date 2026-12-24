# Plan 59: Timers, lists, this Mac, calendar and flights

**Date:** 2026-12-24
**Status:** built, except flight prices, which are plan 60.
**Based on:** `docs/research/widgets.md` §4c and §5, `docs/design/widgets-all.html`, plans 57 and 58. From the owner:
"what about checking for flights?"; "yes all looks good do it all"; "also benchmark speed".

## Goal

The last widgets of the approved design.

**Done means:**

- a timer that counts on this Mac, even with Sosia asleep, and rings;
- a list to tick;
- the Mac's battery, storage, memory use and time awake;
- today's events, read from Calendar and drawn here, never sent to the model;
- a flight's status, with the owner's own FlightAware key;
- each part is timed.

## Design

| Part | What |
|---|---|
| Timer | `<card timer="9 min" name="Pasta"/>`. Pause, Add a minute. It stays until it is done or closed, whatever the 90 seconds of other cards. It rings with a sound of the Mac's, three times |
| List | `<card>` lines that start `- [ ]`. Ticks stay on the card |
| This Mac | `<card mac="now"/>`. Battery, free space, time awake, the three apps using the most memory |
| Calendar | `<card calendar="today"/>`. EventKit, full access asked by macOS once. The model hears only how many events there are |
| Flight status | `<card flight="BA117"/>`, with a date when they say one. `GET https://aeroapi.flightaware.com/aeroapi/flights/{ident}`, header `x-apikey`. One page |
| The key | Typed in Settings, kept in the Keychain, sent only to FlightAware. The model never sees it |
| Flight prices | Plan 60. Sosia's conversation has no web search of its own: only a research session has. So prices need a session of their own |
| Stop | Takes away every card but a timer. Only the × or Done ends a timer, or asking Sosia to |

### FlightAware's answer

Read from its OpenAPI file on 24 December 2026.

| Field | What |
|---|---|
| `flights[]` | `ident_iata`, `status` in words, `cancelled`, `diverted`, `progress_percent` |
| `origin`, `destination` | `code_iata`, `city`, `timezone` |
| `scheduled_out`, `estimated_out`, `actual_out` | Leaving the gate, ISO 8601. `_in` is reaching it |
| `departure_delay`, `arrival_delay` | Seconds. Below nothing is early |
| `gate_origin`, `terminal_origin`, `gate_destination`, `terminal_destination` | Words, or null |

Not said there: the order of flights, and the codes for a bad key or an unknown flight. So Sosia sorts by time itself, and
treats 401 and 403 as a bad key.

## Checklist

- [x] The kinds and tags
- [x] Timer: counts, pauses, rings, survives sleep, Stop
- [x] Lists that tick
- [x] This Mac
- [x] Calendar: permission, today, nothing to the model
- [x] Flight status and its key (tested on answers shaped as its file says)
- [ ] Flight status, live: needs the owner's key
- [x] Settings, offers, examples
- [x] The model's instructions
- [x] Timed
- [x] SPEC, README, tests twice, build
- [ ] Code review

## Measured

On this Mac, 24 December 2026. One run each.

| Part | Time |
|---|---|
| This Mac, the first time and again | 43 and 17 ms |
| A timer, a list | Nothing to fetch |

The model, with the instructions Sosia ships, to the tag (7 questions each; a list is written, so it takes longer):

| Model | Tag | A whole list | Right |
|---|---|---|---|
| Opus 5.6 | 1,287 ms | 2,458 ms | 7 of 7 |
| Sonnet 5.6 | 713 ms | 1,856 ms | 7 of 7 |
| Haiku 5.5 | 573 ms | 1,177 ms | 7 of 7, once after three needless tools |

The calendar and a real flight aren't timed: the first needs macOS's leave, the second the owner's key.

## Check by hand

1. "Nine minutes for the pasta." Pause it, add a minute, put Sosia to sleep. It rings and says "Time's up".
2. Press Esc twice with a timer up. The timer stays.
3. "Cancel the pasta timer."
4. "Make me a packing list for Paris." Tick a few things. The card stays until closed.
5. "What's on today?" Turn it on, and macOS asks once. The events match Calendar.
6. "How's my Mac doing?"
7. "Is BA117 on time?" The card opens Settings. Paste a key and turn it on, then ask again.

## Code review — 24 December 2026, against 8723c0b

### Fixes

- [x] [Correctness] With no day, a flight cancelled or landed today was passed over for tomorrow's, and nothing said so. Today's comes first, and any other day is named on the card and aloud
- [x] [Correctness] A flight with only runway times wasn't found
- [x] [Correctness] A timer rang on a screen unplugged while Sosia slept. The next card goes to a screen that is there
- [x] [Correctness, Spec] The model was told a timer's time as first set. It is worked out each turn, for timers with no card too
- [x] [Correctness] "1:30:00" set 90 seconds. "9 min." and "1 hour and 30 minutes" weren't read
- [x] [Correctness, Standards] Sosia took a picture of the screen when a timer rang asleep
- [x] [Correctness] A timer set just as Stop was pressed could run with no card
- [x] [Correctness, Spec] A fourth card pushed out a list being ticked
- [x] [Correctness] The second bell of three was lost
- [x] [Correctness] A slow calendar held up the other widgets. Declined events were counted. The store could go before its events were read
- [x] [Correctness] "Pasta timer" didn't find Pasta. With no name, the one ringing is now meant
- [x] [Correctness] A date was read by the Mac's own calendar, whose years can differ
- [x] [Correctness] Two things to tick with the same words ticked together
- [x] [Spec] The next event's time was said aloud, so it could reach the model when the owner cut in. Only the count is said
- [x] [Spec] Settings and macOS's question didn't say what the model hears of the calendar and the Mac
- [x] [Spec] FlightAware's "They also see" left out that Sosia is asking
- [x] [Spec] The flight offer with no key said it could be turned on there. Pausing said "is set for". An unknown timer's name was answered with "no timer running"
- [x] [Spec] A key FlightAware refused couldn't be removed while the kind was on. A key half typed stayed in the field
- [x] [Standards] A key that couldn't be removed said nothing. Stale comments, SPEC and instructions on `clear_marks`, and a misleading name in This Mac

### Not fixing

- Setting the Mac's clock back makes a running timer longer by as much. It is rare, and going by the clock is what lets a timer be right after the Mac sleeps.
- The cases for a timer in `WidgetMaker` and for "start" in `Timers.change` aren't reached: Swift needs every case, and each does the right thing.
- The calendar's own rules sit in three places. One more kind like it would be the time to gather them.
- "30 min" where the mockup had "30 minutes": it is how trips say it.
