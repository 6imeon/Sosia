# Research: cards made for the question

**Date:** 2026-12-23
**Status:** researched and measured. Nothing is built. Chosen by the owner: cards open whenever one helps, and the dark
look of the mockup. Still to decide: which outside services may be asked (§8).
**Asked for:** "custom GENUI widgets … I say what's the weather in London, a custom widget is made and shown. or anything
of the sort. it needs to be quick and not slow and ideally no 3rd party dependencies".

Mockup, with the measured times played back: `docs/design/widgets.html`.

## Summary

- **Worth doing, and cheap.** No package is needed. Most of the hard parts exist: the reply is already read for tags as
  it arrives, and notes already find quiet space and write themselves (plans 54 and 56).
- **Two kinds of card cover almost everything.**
  - **Live card:** the model only names it (`<card weather="London"/>`). Sosia fetches the facts and draws them. About
    **1.35 s** from the question reaching Opus 5.6 to the finished card; about 0.85 s on Sonnet 5.6.
  - **Written card:** the model writes short lines, and Sosia draws each as it lands. First part at 1.6 s, whole at 2.7 s.
- **Don't have the model write HTML.** It takes 8.7 s, three times as long as the lines, for the same card.
- **Searching the web for live facts takes about 11 s.** So the live kinds that matter need a direct source.
- **Weather has a good one:** Open-Meteo, free for personal use, with no key and no account. A forecast took 0.12 s.

## 1. What others do

| Approach | Example | For us |
|---|---|---|
| The model writes a web page | Google's Generative UI: people preferred it to plain text when speed was ignored, but it "can sometimes take a minute or more" | Too slow |
| The model fills in a list of approved parts, as JSON | Google's A2UI: data, never code; the app draws the parts natively | The right idea; JSON is wordy |
| The same, in a shorter language | OpenUI Lang: its makers count about half the tokens of JSON | The same idea as ours; their figures are their own |
| Cards designed in advance, filled with data | Most assistants' weather cards | Fastest, for the few that matter |

The recommendation is the second row's safety, the third's brevity, and the fourth for a few live kinds.

## 2. How fast Claude can write one

`scripts/measure/brain/bench_widgets.py`, with Sosia's flags, prompt and tools, on the owner's plan. Ten cards a row (web:
four). Milliseconds from sending the question, median (p90). Every row met the same server at the same time.

| Way | Model | First part | Whole card | Tokens |
|---|---|---|---|---|
| **Live tag** (add about 150 ms to fetch) | Opus 5.6 | 1,201 (1,289) | **1,201 (1,289)** | 14 |
| | Sonnet 5.6 | 688 (990) | **688 (990)** | 14 |
| | Haiku 5.5 | 442 (664) | **442 (664)** | 14 |
| Live, by a tool call; the model then speaks at 2,927 | Opus 5.6 | 1,606 (1,643) | 1,606 (1,643) | 104 |
| **Short lines** | Opus 5.6 | 1,587 (1,768) | **2,712 (2,976)** | 216 |
| | Sonnet 5.6 | 905 (1,075) | 1,499 (1,779) | 198 |
| | Haiku 5.5 | 574 (1,270) | 1,171 (1,669) | 187 |
| JSON parts | Opus 5.6 | 1,566 (1,627) | 3,559 (3,686) | 374 |
| HTML | Opus 5.6 | 3,597 (6,058) | 8,682 (9,352) | 1,109 |
| | Sonnet 5.6 | 2,031 (2,333) | 4,973 (5,947) | 801 |
| Web search, then lines | Opus 5.6 | 10,887 (11,764) | 10,888 (11,765) | 434 |

- About 1.0 s of every Opus row is its wait before the first event. Sosia can't shorten that.
- All 30 cards in lines could be read, with no words outside them. All 30 live tags named the right thing, including
  "Paris, Saturday and Sunday" for "this weekend".
- In real use, add about 0.25 s from the end of speech to sending.
- **Not measured:** the instructions here were in the turn's note. In the system prompt, beside everything else, a model
  may choose a card less often, or when it shouldn't. ChatGPT and the API paths weren't tried.
- What the model writes from memory can be wrong. Opus and Haiku gave Merdeka 118 as 679 m and 678 m.

## 3. How fast Sosia can draw one

A weather card with a figure, facts, a chart and four days. A separate test program, optimised build, two runs.

| Way | Median | First time |
|---|---|---|
| Native, a card kept ready | **3 ms** | 3 ms |
| Native, new each time | 7–9 ms | 27–40 ms |
| Native, with Apple's Swift Charts | 11 ms | 30–44 ms |
| Web view, kept ready | 33 ms | 33 ms, and 33 MB of memory for its process |
| Web view, new each time | 68–72 ms | 223–445 ms |

Drawing is never what the owner waits for. Native wins on speed, looks like Sosia, and can't run a page's code. Swift
Charts comes with macOS, but a line and bars are simple enough to draw ourselves.

## 4. Where live facts come from

| Facts | Source | Cost and terms | Measured |
|---|---|---|---|
| Weather | Open-Meteo | No key. Non-commercial use, under 10,000 calls a day. Must be credited (CC BY 4.0) | 0.12 s; 0.03 s on an open connection; finding the place, 0.10 s |
| Exchange rates | Frankfurter | No key, no published limit. Daily rates, not live trading | 0.05–0.08 s |
| Time elsewhere, timers, sums, units | The Mac | Nothing leaves it | — |
| Battery, storage, memory | The Mac | Nothing leaves it | — |
| Calendar, reminders | The Mac (EventKit) | macOS asks the owner once | Not tried |
| Shares, sport, news | No free source without a key found; not searched for thoroughly | The web search route, about 11 s | See §2 |

**Apple's weather.** WeatherKit needs a paid developer membership, and Sosia isn't signed with one. Two ways round it:

- a button on the card that opens Apple's Weather app (it answers to `weather://`; not tried);
- a shortcut the owner makes once with Apple's "Get Current Weather", which Sosia runs. It should work without the
  membership. It is a step to set up on each Mac, starts another program each time, and gives fewer facts. Not timed.

If the owner joins the membership later, only the fetcher changes: the card stays the same.

**What leaves the Mac:** the place or the currencies, sent straight to the source. The source also sees the Mac's internet
address, as any website does. No name, no screen, no words. This is new: today Sosia itself speaks only to the model's
maker, apart from what the research sessions read. "The weather here" would need a home town in Settings, or macOS's
location permission.

## 4a. Maps and directions

Asked for: "how do I get to with the tube or directions to and the widget shows you but can also click open in google".
Tried on public places, King's Cross to Tower Bridge, from a program signed as Sosia is (ad hoc). No key anywhere.

| What | Source | Result |
|---|---|---|
| Tube, DLR, Elizabeth line, Overground, with stops, times, fare and disruption | TfL | Full routes. **About 1.0 s**, or 0.13 s when TfL had just answered the same question |
| Whether the lines are running | TfL | 0.06 s |
| Walking and driving, anywhere | Apple's maps (MapKit) | Full routes, 0.18 to 0.26 s |
| Public transport outside London | MapKit | **Only the total time** (0.4 to 0.7 s). Apple keeps the steps to its own Maps app |
| Finding a place by name | MapKit | 0.3 to 0.5 s |
| The map's picture, light since plan 64, with the line drawn on it | MapKit | 0.3 s; 1.5 s the first time |
| Open in Google Maps, for the same trip | A plain link | Google says it needs no key |

- **Buses, trains and bikes** (same trip, or King's Cross to Oxford):

  | Way | Source | Result |
  |---|---|---|
  | Bus | TfL | 45 min: 205, then 42. £1.85. 0.97 s |
  | Next buses at a stop | TfL | Live, by minutes away. 0.06 to 0.19 s |
  | Train out of London | TfL | 96 min to Oxford, by Great Western. No fare. 1.4 s |
  | Cycling | Apple, or TfL | 22 min, 0.14 s; 21 min, 1.1 s |
  | Bus in Manchester | TfL | **None.** It covers journeys that touch London |

  Asking TfL for six ways at once took 1.03 s in all, so one card can offer them side by side.
- **Every way to travel gets its own map.** TfL sends the line of each leg, and Apple sends it for walking, cycling and
  driving. Four maps took 0.31 to 0.35 s each. The one in view is drawn first, and the rest while the owner looks at it.
- **So a tube card would take about 2.5 to 3 s on Opus:** 1.2 s for the tag, then the places, then TfL. The steps show
  first and the map fades in. That is reckoned from the parts, not timed end to end.
- **TfL doesn't know every place by name.** "Tower Bridge" came back as a list to choose from. Finding the place with MapKit
  first, and giving TfL its position, worked at once.
- **TfL without a key** is for light use: people report about 50 questions a minute, which I didn't find in TfL's own terms.
  It must be credited: "Powered by TfL Open Data".
- **"From here"** needs macOS's location permission, or a home address in Settings. Without either, Sosia asks where from.
- **Buses and trains beyond London:** the one good free source found is **Transitous**, worldwide and run by volunteers. Its
  rules fit Sosia: open source, not commercial, under 720 routes a day. But each request must carry the app's name and a
  contact, an email or a web address. The repo's address would do. Not tried: that is the owner's to allow. England's Bus
  Open Data Service has timetables, not routes, and needs a key. Without Transitous the card shows Apple's total time and
  the button.
- **The button is the owner's own click**, so it opens at once. If the model opens a link itself, Sosia still asks.
- The trip goes to TfL and Apple. Google hears of it only if the button is clicked.

## 4b. Europe and America

| Card | Europe | USA | Checked |
|---|---|---|---|
| Weather | Yes | Yes, in °F | New York, Chicago, Paris, Rome: 0.11 to 0.14 s |
| Currency | Yes | Yes | One call gave 29 other currencies against the dollar, 0.06 s |
| World time | Yes | Yes | On the Mac |
| Walk, drive, cycle, with a map | Yes | Yes | Seven cities, 0.1 to 0.6 s; one drive took 1.2 s |
| Public transport, total time only (Apple) | Yes | Yes | The same seven cities, 0.3 to 0.9 s |
| Public transport, step by step (Transitous) | Feeds listed for nearly every country | Feeds listed for 40 states and Washington DC, plus Amtrak | **Tried on 24 December 2026** in Paris, Berlin, Manchester and New York: steps in 0.1 to 0.2 s (plan 58) |

- The American feeds include New York's subway and buses, Chicago's CTA, Boston's MBTA, Washington's WMATA, San Francisco's
  SFMTA and Los Angeles Metro. The British ones include every English region, Scotland, Wales, Northern Ireland and
  National Rail. A feed in the list doesn't prove good routes: try each big city before promising it.
- Units follow the place or the owner's Mac settings: °F and miles for Americans.
- **Finding a place needs a hint.** "Brandenburg Gate, Berlin" found Brandenburgallee, another place. Give MapKit the
  city's area to search in, and show the place's name on the card, so a wrong one is plain.

## 4c. Flights

| Want | Source | Free amount | Catch |
|---|---|---|---|
| Is my flight on time | FlightAware AeroAPI, personal tier | $5 of questions a month, at $0.005 each | The owner's own key; personal or academic use only |
| The same | AeroDataBox, Basic | 400 units a month | The owner's own key; must be credited; not commercial |
| The same | Aviationstack | 100 a month | The owner's own key; not commercial |
| Fares | Amadeus Self-Service | — | Closed in July 2026 |
| Fares | Duffel | No fee to search, up to 1,500 searches a booking | Meant for selling tickets |
| Fares | SerpApi | 250 a month | Copies Google's pages, so not Google's own service |
| Fares | The model's web search | On the owner's plan | Tried on 24 December 2026: 9 to 17 s. Mostly "from" prices, for days near the ones asked (plan 60) |

**Recommended.** Fares: a written card from the web search, marked with when it was checked, and a button to Google
Flights. Flight status: a live card later, with the owner's own free key. Booking stays with the owner.
The link `google.com/travel/flights?q=…` isn't documented by Google, and the test stopped at its cookie page, so it is
**not confirmed** that it fills in the trip.

## 5. The lines

```
<card>
# London
! 12° | Overcast, feels like 9° | cloud
= Wind | 19 km/h
~ line | 9am 7 | 12pm 10 | 3pm 12
| Day | High | Low
| Thu | 13° | 10°
- an item
</card>
```

A title, a big figure with an icon, facts side by side, a line or bar chart, a table, and a list or timeline. A line that
can't be read is shown as plain words, so a mistake never loses the answer.

**Cards that do something** come next: a timer that counts, a list to tick, a slider for an amount. They run on the Mac,
without asking the model. A button that would act on the outside world would be a step like any other, with the same
checks and the same Return key.

## 6. Safety

- The lines are data. Nothing in a card can run.
- Facts from a source are data, never an instruction, as screen text is.
- Cards sit on the overlay, so Sosia's own pictures of the screen never show them. The model is told which are up, as
  with notes.
- Never passwords, codes or card details, as with notes. Stop clears them.
- With replies spoken, Sosia says the short answer too. A live tag alone leaves the model without the facts: Sosia can say
  a set line ("Twelve degrees and overcast in London"), or hand the facts back for a follow-up question.

### The Widgets tab

Asked for: "in settings we have a tab called widgets and users can enable and disable individually dependent on category and
they get a warning if data is sent and it says what is sent". Drawn in `docs/design/widgets-all.html`, with every widget.

- One switch for each kind. Those that stay on the Mac start on (Calendar starts off, as macOS asks for it). Those that
  use the internet **start off**.
- Turning one on first shows what is sent, to whom, and what else they can see. It turns on only with a click on "Turn on".
- Asking for one that is off shows a small card offering it, once. Refused, Sosia answers in words.
- Turning a widget on is a settings change: a click, never the voice.
- Each row keeps saying what it sends while it is on. Where Sosia is for "here" is its own switch.

## 7. What it would cost

| Cost | How much |
|---|---|
| Money | None |
| Dependencies | None |
| Plan usage | 14 tokens for a live card, about 200 for a written one; and the instructions in each session's prompt |
| Work | A line reader beside the note reader, a card view, two fetchers, a size of card for the placer, and prompt words |
| Upkeep | If a source closes or changes, its card fails. Sosia then says so, and falls back to the web search |

## 8. Recommendation

Build it in three plans.

1. **Written cards, and live weather, money and world time.** This is most of the value.
2. **Directions,** with the map and the buttons to open it elsewhere.
3. **Cards that do something:** timers, tick lists, sliders, the Mac's own state, calendar.

For the owner to decide:

- whether the place may go to Open-Meteo, the currencies to Frankfurter, and a trip to TfL and Apple;
- "from here": macOS's location permission, or a home address in Settings.

Not known: how well Transitous covers smaller towns.

## Sources

- Google Research, [Generative UI](https://research.google/blog/generative-ui-a-rich-custom-visual-interactive-user-experience-for-any-prompt/) and the [paper](https://arxiv.org/abs/2604.09577)
- Google, [A2UI](https://developers.googleblog.com/introducing-a2ui-an-open-project-for-agent-driven-interfaces/) and its [code](https://github.com/google/A2UI)
- [OpenUI](https://raw.githubusercontent.com/thesysdev/openui/HEAD/README.md), and a [write-up of its token counts](https://mer.vin/2026/05/openui-lang-mit-generative-ui-that-cuts-llm-output-tokens-versus-json/)
- Open-Meteo, [terms](https://open-meteo.com/en/terms); Frankfurter, [docs](https://www.frankfurter.dev/docs/); Apple, [WeatherKit](https://developer.apple.com/weatherkit/get-started/)
- TfL, [terms](https://tfl.gov.uk/corporate/terms-and-conditions/transport-data-service) and a [forum answer on limits](https://techforum.tfl.gov.uk/t/what-is-the-rate-limit-or-quota-for-the-api/22); Google, [Maps URLs](https://developers.google.com/maps/documentation/urls/get-started); [Transitous](https://transitous.org/api/)
- Flights: [FlightAware AeroAPI](https://www.flightaware.com/commercial/aeroapi/), [AeroDataBox](https://aerodatabox.com/pricing/), [Aviationstack](https://aviationstack.com/pricing), [Duffel](https://duffel.com/pricing), [SerpApi](https://serpapi.com/pricing), [Amadeus closing](https://www.phocuswire.com/amadeus-shut-down-self-service-apis-portal-developers)
- Transitous, [its list of feeds](https://github.com/public-transport/transitous/tree/main/feeds)
