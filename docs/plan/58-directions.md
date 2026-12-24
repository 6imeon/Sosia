# Plan 58: Directions, departures and "here"

**Date:** 2026-12-24
**Status:** built.
**Based on:** `docs/research/widgets.md` §4a and §4b, `docs/design/widgets-all.html` (the trip, departures and location
cards), plan 57. From the owner: "how do i get to with the tube or directions to and the widget shows you but can also
click open in google"; "for transport what about alternatives maybe a person asks for a bus"; "can we not have the map for
each transport method?"; "ideally at first europe and america".

## Goal

Ask how to get somewhere, and a card shows the ways side by side: how long each takes, its steps, and its own map.

**Done means:**

- public transport in London, step by step, from TfL;
- walking, cycling and driving anywhere Apple covers;
- public transport elsewhere, step by step, from Transitous, and Apple's total time when it has no route;
- the next departures at a stop;
- a map for each way;
- buttons that open the same trip in Google Maps or Apple Maps;
- "here" works once the owner turns My location on;
- each part is timed.

## Design

| Part | What |
|---|---|
| The tag | `<card from="King's Cross, London" to="Tower Bridge, London" by="tube"/>`, `<card departures="King's Cross, London"/>`. `leave` and `arrive` came with plan 62. "here" stands for the Mac's place |
| Finding a place | MapKit: the town first, then the name inside it. Asked whole, "Brandenburg Gate, Berlin" found a street in another town. The card shows the name it found, so a wrong one is plain |
| Which service | Both ends inside TfL's area: TfL. Otherwise Transitous: any public transport, or only buses or trains when the owner asks for one. Walk, cycle and drive: MapKit |
| The order | Every way is asked for at once. The card opens with the first answer, and the others fill their places |
| Maps | MapKit's picture, light since plan 64, with the line on it. The way in view first, then the others, so another tab has its map at once |
| Settings | Two new kinds, both off until turned on: Directions and departures, and My location |
| Location | macOS asks once, on the owner's click. Read only when the owner says "here". A trip with no start is asked about: "From here?". Weather gets it to the nearest kilometre. The model hears the answer, but not the town, the stops or the steps |
| Two questions | A trip from here needs both kinds, so the card asks about one, then the other. A new question needs 0.4 s on screen before a click counts, so a double click answers only the first |
| Credit | "Powered by TfL Open Data", or a link to Transitous's sources. Apple's maps carry their own |
| Limits | One Transitous request a question, so well under its 720 a day. The same trip twice in a minute asks TfL and Transitous once |

### What each one sends

| Widget | Sent | To |
|---|---|---|
| Directions | Where the trip starts and ends, and when (plan 62) | Apple; TfL in London; Transitous elsewhere, with Sosia's name, version and GitHub page |
| Departures | The stop | Apple to find it, then TfL or Transitous |
| My location | Where the Mac is, when the owner says "here" | The services of the widgets that are on, and Apple to name the town |

Transitous's rules want an app's name, version and a way to reach its maker with each request, so it alone gets those. The
owner is told before turning it on. No key, no account and nothing about the owner goes to anyone.

## Checklist

- [x] The kinds, what they send, the tags
- [x] Places: found, named, kept
- [x] TfL: routes, steps, fares, disruption, departures
- [x] Transitous: routes, steps, departures (tested on answers shaped as its documentation says, and live)
- [x] Transitous, live, with the owner's yes: 24 December 2026, below
- [x] MapKit: walk, cycle, drive, and the total time by public transport
- [x] The trip card: ways, steps, buttons
- [x] A map for each way
- [x] Location: the permission, "here", the nearest kilometre
- [x] Settings and the offer card
- [x] The model's instructions
- [x] Timed, in London and two other cities
- [x] SPEC, README, tests twice, build
- [x] Code review

## Measured

On this Mac, 24 December 2026, just after midnight. One run each, so take them as a guide.

| Trip | First on screen | Its answer | Its map | Every way and map |
|---|---|---|---|---|
| King's Cross to Tower Bridge, by tube (first of all) | 554 ms | 1,435 ms | 1,818 ms | 3,084 ms |
| The same, a minute later | 572 ms | 572 ms | 909 ms | 2,171 ms |
| Oxford Circus to Greenwich, by bus | 417 ms | 417 ms | 817 ms | 2,257 ms |
| Alexanderplatz to the Brandenburg Gate, on foot | 529 ms | 551 ms | 970 ms | 1,442 ms |
| Times Square to JFK, by car | 1,388 ms | 2,326 ms | 2,606 ms | 2,606 ms |
| Next departures at a stop | | 633 to 1,588 ms | | |

The model, with the instructions Sosia ships, from the question being sent to the tag being written (7 questions each):

| Model | Tag | Right |
|---|---|---|
| Opus 5.6 | 1,236 ms | 7 of 7 |
| Sonnet 5.6 | 768 ms | 7 of 7 |
| Haiku 5.5 | 594 ms | 7 of 7 |

So with Opus a trip in London shows about 1.7 to 2.7 s after the question is sent, and with Sonnet about 1.2 to 2.2 s.
Run them again with `SOSIA_NET=1 swift test --filter LiveTrip` and
`scripts/measure/brain/bench_widgets.py --use-my-plan --ways trip-opus`.

### Transitous, live

24 December 2026, just before 1 am in London. Public places, one request at a time.

| Trip | Answer | Its own time | The whole card |
|---|---|---|---|
| Gare du Nord to the Louvre, Paris | 30 min, night buses N13 and N24 | 214 ms | 1.7 s |
| Alexanderplatz to the Brandenburg Gate, Berlin | 12 min, U5 | 111 ms | 1.4 s |
| Manchester Piccadilly to the Etihad Stadium | 17 min, Blue Line tram at 05:07 | 98 ms | 1.6 s |
| Grand Central to the Brooklyn Museum, New York | 36 min, 4 and 2 | 127 ms | 1.7 s |
| Departures: Gare du Nord, Manchester Piccadilly | Seven each | 44 and 46 ms | Not timed |

**It found a fault.** Every trip had been refused, as Sosia asked for at most 4 routes and Transitous looks for 5 unless
told. Sosia then showed Apple's total with no steps. It now asks for 3 of both, and a refusal is logged with its number.
A train known only by its running number, such as NT064600, now shows who runs it.

One trip, told whole: add `SOSIA_TRIP="London; York; train; today 12:00"` (plan 62).
To run it again: `SOSIA_TRANSITOUS=1 swift test --filter LiveTransitous`.

## Check by hand

1. "How do I get from King's Cross to Tower Bridge on the tube?" The offer names Apple, TfL and Transitous. Turn it on.
2. Pick each way. The card resizes and its map is there.
3. Click Google Maps and Apple Maps. Each opens the same trip.
4. "When's the next bus from Oxford Circus?" The minutes count down.
5. "What's the weather like here?" Two questions at most, then macOS asks once.
6. Refuse location in macOS, then ask again. Sosia says where to change it.
7. "How do I get to the Louvre from Gare du Nord?" Steps by Metro, with a link to Transitous's sources.
8. "How do I get to the British Museum?" Sosia asks whether it is from here.

## Code review — 2026-12-24, against c9ca66c

Three reviews by reading: standards, spec, correctness.

### Fixes

- [x] [Correctness] A trip's buttons come after the card, so a click already on its way could open them. New buttons in
  view now need 0.4 s on screen, as an offer's do.
- [x] [Correctness, Spec] After a question about "here", the next turn told the model the town, the stops or the steps,
  and the settings didn't say so. The model now hears only the answer, and the settings say that.
- [x] [Correctness, Spec] A trip to "here" had links to a place called "Here". It has none now.
- [x] [Correctness] A train to Wimbledon was left out at Wimbledon Park. Names are now compared whole.
- [x] [Correctness] One stop that didn't answer lost every departure.
- [x] [Correctness] Waiting for the owner to answer macOS had no end. It is a minute now.
- [x] [Correctness] Location turned off in macOS was used for five more minutes. It is checked first now.
- [x] [All three] The Mac's place was kept until the app quit. It goes after five minutes, and a route after one.
- [x] [Correctness] Two trips from here made two location questions.
- [x] [Correctness] A card that couldn't open while Sosia slept was fetched all the same.
- [x] [Correctness] Points off the Earth in a route could have broken the map. They are left out.
- [x] [Correctness] The arrival time could be in the Mac's zone, not the place's.
- [x] [Correctness] A train hours away read as a short trip. The card shows when it leaves, and Sosia says it.
- [x] [Correctness] Apple's maps being out of reach was called "I couldn't find it".
- [x] [Correctness] The first location was used however wide. It waits for one within 150 m, for 8 s at most.
- [x] [Correctness] A long trip could be taller than a small screen. It gives up steps first.
- [x] [Spec] The location offer left out Apple. The trip's left out maps, the version, and that all ways are asked for.
- [x] [Spec] A place found in another town wasn't plain. Its town is in the title then.
- [x] [Spec] Asking for a bus outside London was ignored.
- [x] [Spec] Departures didn't name their stop. TfL got the place to more than a metre.
- [x] [Spec] Places found are kept, but never one looked for near "here".
- [x] [Standards] "here" is told in one place. Hosts are constants again. Four comments were wrong.

### Not fixing

- "Only when you say here" rests on the model, not the code: a check on the words would miss "near me" or a yes to "From
  here?". The setting now says "only for a question about here".
- `TripPlanner.plan` is long, and three small switches repeat. Splitting them would not make them clearer.
- Walk and cycle have no step row, as the figure says the same. The example in Settings has no map: drawing one would ask
  Apple before the owner has agreed.
