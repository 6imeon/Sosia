# Plan 60: flight prices

**Status:** planned. Split from plan 59: Sosia's conversation has no web search, so prices need a session of their own.
**Research:** `docs/research/widgets.md` §4 (no free fares service is left), and the measurements below.

## Goal

"Find me flights to New York in February" shows a card at once, with a button for Google Flights. The prices the
owner's model finds on the web fill in a few seconds later.

## Measured first

A session with web search only, at low effort, 24 December 2026. Three made-up trips each: London to New York and back,
Berlin to Lisbon one way, Chicago to Denver in a month.

| Model | Prices in | Searches |
|---|---|---|
| Opus 5.6 | 12.6 to 15.8 s | 2 |
| Sonnet 5.6 | 9.3 to 17.4 s | 1 or 2 |
| Haiku 5.5 | 10.0 to 13.0 s | 2 |

The time is mostly the searching, so a smaller model hardly helps. **The prices are signs, not offers.** Most were
"from" prices for days nearby, and some were for another month or had no date. So the card must say which dates a price
is for, and send the owner to Google Flights for the real one.

## Design

| Question | Choice |
|---|---|
| Tag | `<card fares="London" to="New York" out="2027-02-10" back="2027-02-17"/>`. `out` can be a month, 2027-02. No `back` is one way |
| First | The card with "Looking for fares" and the Google Flights button, at once. Sosia says they are on their way |
| Then | Up to four rows: the price, what it is for, and the site that gave it. Under them: "Found on the web just now. Check the price before you book" |
| None found, or it fails | The card says so and keeps its button |
| Who searches | The owner's chosen model, in a session of its own with web search and nothing else: no tools of Sosia's, no page fetching, no screen. A model that can't search gives only the button. It never borrows another connection, as the switch says the trip goes to "your model's maker" |
| What it gets | The trip and today's date. Nothing of the conversation |
| What a page says | Data. The session can only write lines, and Sosia reads only lines with a price in them. The conversation hears the same short lines, marked as facts and never instructions |
| Ends | With the card, Stop, or after 45 seconds |
| Off until turned on | Yes. It says what is sent and to whom, as in the approved mockup |
| Booking | Never. The button opens Google Flights, by the owner's own click |

## Checklist

- [ ] The kind, its switch, its tag and its example
- [ ] A session with web search only, on each connection that can
- [ ] The card: at once, filled in, none found, too slow
- [ ] Reading the lines: a price or nothing
- [ ] The model's instructions
- [ ] Timed, with a benchmark kept in the repo
- [ ] SPEC, README, research
- [ ] Tests twice, build
