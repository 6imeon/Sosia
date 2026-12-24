# Plan 60: flight prices

**Status:** built. Split from plan 59: Sosia's conversation has no web search, so prices need a session of their own.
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
| Tag | `<card fares="London" to="New York" out="2027-02-10" back="2027-02-17"/>`. `out` can be a month, 2027-02. No `back` is one way, and for a month `back="none"` is |
| First | The card with "Looking for fares" and the Google Flights button, at once. Sosia says they are on their way |
| Then | Up to four rows: the price, what it is for, and the site that gave it. Under them: "Found on the web just now. Check before you book" |
| None found, or it fails | The card says so and keeps its button |
| Who searches | The owner's chosen model, in a session of its own with web search and nothing else: no tools of Sosia's, no page fetching (ChatGPT's and OpenAI's web search can open pages by itself), no screen. A model that can't search gives only the button. It never borrows another connection, as the switch says the trip goes to "your model's maker" |
| What it gets | The trip and today's date. Nothing of the conversation |
| "From here" | Not taken: My location promises the model isn't told the place. Sosia asks which city |
| Today's date | Now on every turn's note, as "in February" needs a year. Claude Code gives it already; the other connections may not |
| What a page says | Data. The session can only write lines, and Sosia reads only lines with a price in them. The conversation hears the same short lines, marked as facts and never instructions |
| Ends | With the card, Stop, or after 45 seconds |
| Off until turned on | Yes. It says what is sent and to whom, as in the approved mockup |
| Booking | Never. The button opens Google Flights, by the owner's own click |

## Checklist

- [x] The kind, its switch, its tag and its example
- [x] A session with web search only, on each connection that can
- [x] The card: at once, filled in, none found, too slow
- [x] Reading the lines: a price or nothing
- [x] The model's instructions
- [x] Timed, with a benchmark kept in the repo
- [x] SPEC, README, research
- [x] Tests twice, build

## Measured

On this Mac, on the owner's Claude plan, 24 December 2026.

| Part | Time |
|---|---|
| The tag, Opus 5.6, Sonnet 5.6, Haiku 5.5 | 1,359, 714 and 972 ms. All 9 right |
| The card and its button, after the tag | 4 ms |
| The prices, through Sosia's own code | 14.5 and 14.0 s (Opus 5.5, the standard model) |

`scripts/measure/brain/bench_fares.py` times the search alone. `SOSIA_FARES=1 swift test --filter aRealSearch` times it
through Sosia. Both use the plan's allowance. ChatGPT, the OpenAI API and the Claude API haven't been tried live.

## Check by hand

1. "Find me flights to New York from the 10th to the 17th of February." Turn it on. The card shows at once and fills in.
2. Press Google Flights. It opens with the trip filled in.
3. Close the card while it is looking. Nothing comes back.
4. "How much is it to fly from here to Rome in March?" Sosia asks which city.

## Code review — 24 December 2026, against 05c451e

### Fixes

- [x] [Correctness] Words before the first line, such as "Let me search.", lost the first price
- [x] [Correctness] A month as the day back made up a day. It is asked about instead
- [x] [Correctness, Spec] The 45 seconds didn't cover starting the model. They do now, and a model that comes late is shut down
- [x] [Correctness] Prices such as "From £412", "₹1,24,000", "Rs 45,000" and "1 240 €" were left out, and "10 FEB" was taken for one
- [x] [Correctness] "One way in March" lost "one way"
- [x] [Correctness] The day's date could be in another calendar's years
- [x] [Spec] Only Claude Code's session was tested. The other three connections' settings are too, though not live
- [x] [Spec] SPEC named research as the one session with web search. Settings said the model never gets the screen: it now says "for a widget"
- [x] [Standards] The tests didn't check that a session was shut down. Comments that said only research has web search, a branch never taken, and an unclear name

### Not fixing

- Claude Code can start a program for a moment if it is shut down just as it starts. It is older than this plan, and the program is ended when the brain goes.
