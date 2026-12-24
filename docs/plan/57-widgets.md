# Plan 57: Widgets

**Date:** 2026-12-23
**Status:** built, reviewed.
**Based on:** `docs/research/widgets.md`, `docs/design/widgets-all.html` (every widget, and the Settings tab). From the
owner: "lets say i say whats the weather in london a custom widget is made and shown"; "it needs to be quick and not slow
and ideally no 3rd party dependencies"; "it should open whenever it helps"; "in settings we have a tab called widgets and
users can enable and disable individually … and they get a warning if data is sent and it says what is sent"; "also
benchmark speed".

This is the first of three. **58** adds directions, departures and the Mac's location. **59** adds timers, lists, This
Mac, the calendar and flights.

## Goal

Ask something a picture answers better than words, and a small dark card opens where there is room. Sosia draws it
itself: no web view, no package.

**Done means:**

- weather, rain, currency and world time come as live widgets, from facts Sosia fetches;
- the model can write a widget of its own: a table, bars, a line, steps or a list, drawn line by line as it comes;
- Settings has a Widgets tab with a switch for each kind, and one that sends data turns on only after saying what is sent;
- nothing is sent to a service whose widget is off;
- each part is timed, and the figures are here.

## Two kinds

| Kind | What the model writes | Who has the facts |
|---|---|---|
| Live | `<card weather="London"/>` | Sosia fetches them. The model never waits for them, so it is quick |
| Written | `<card>` and short lines, `</card>` | The model |

The lines: `# title`, `! figure | words | icon`, `= label | value`, `~ line` or `~ bars` with `| label value`,
`| a | table | row`, `- item`, `- 9:00 | item`. Any other line is plain words, and so is one that can't be drawn.

## Design

| Part | What |
|---|---|
| A new box | `Widgets`: the kinds, what each sends, the content, the lines, the fetchers. No screen in it. `Overlay` draws the content; `SosiaApp` joins them. |
| The tag | `ReplyTagReader` (was `NoteTagReader`) reads `<card>` as it does `<note>`, from the model's own reply only. A live tag with its `/` forgotten still works. |
| The choices | On, off, or not chosen yet. Kinds that stay on the Mac start on. Kinds that send start not chosen. |
| Not chosen yet | Asked for one, Sosia shows a card that says what would be sent, with **Turn on** and **Not now**. Only a click counts, never the voice: it is a settings change. **Not now** is remembered, and the model is told to answer in words (at the next turn, if Sosia is asleep). **Keep off** in Settings is remembered too. Several of one kind get one offer. |
| Off | The turn's note tells the model which kinds are off, so it answers in words. If it writes one anyway, nothing is fetched. |
| Spoken replies | Sosia says one short line from the facts: "It's 12 degrees and overcast in London." With replies on screen the widget is enough. |
| Later questions | The next turn's note says what each widget on screen shows, as data, so "will I need a coat?" works. |
| Its place | As a reply's note: quiet space near the island, clear of notes, the reply and other widgets. Three at most; the oldest goes. |
| Its life | A minute and a half, longer while the pointer is on it. × closes it. It outlives Sosia's sleep, which comes after 30 s of quiet. Stop takes it away. |
| Clicks | As notes: only the owner's own pointer, and only while Sosia listens or rests, so no step of Sosia's can land on one (since plan 63: at any time but during Sosia's own pointer steps). |
| Units | °F and mph in the USA, °C and mph in the UK, °C and km/h elsewhere: by the place asked about. |
| The network | One session with no cookies, no cache on disk and no redirects. It says only that Sosia is asking. 4 s a request, so 8 s at most. HTTPS only. Sizes are capped. |
| What comes back | Read as data. Names from a service are cut short and stripped of line breaks before the model sees them. |

### What each one sends

| Widget | Sent | To |
|---|---|---|
| Weather | The place asked about | Open-Meteo |
| Currency | The two currencies, not the amount | Frankfurter |
| World time, tables, charts, steps | Nothing | |

Each service also sees the Mac's internet address, and that Sosia is asking.

## Checklist

- [x] `Widgets` target: kinds and what they send, content, choices
- [x] The lines, read as they come, with limits
- [x] Weather, rain, a chosen day; units by place
- [x] Currency, with a slider that asks nothing more
- [x] World time
- [x] The tag reader takes `<card>`
- [x] The conversation: fetch, the spoken line, failures, cuts
- [x] The drawing, matching the mockup
- [x] The panel: place, grow, close, life, clicks, sleep, Stop
- [x] The card that offers a widget
- [x] Settings: the tab, the warning, the preview
- [x] The model's instructions and the turn's note
- [x] Reduce Motion, Increase Contrast, VoiceOver
- [x] Timed: model, fetch, draw
- [x] SPEC, README, format, lint, tests twice, build
- [x] Looked at on the screen
- [x] Code review

## Measured

On this Mac, 23 December 2026. Medians.

| Part | Time |
|---|---|
| Weather, the first time (finds the place, opens connections) | 216 ms |
| Weather, the same place again | 30 ms |
| Weather, another place | 46 to 51 ms |
| Rain | 47 ms |
| Currency, the first time | 46 ms |
| Currency, another | 15 ms |
| World time | 1 ms |
| Drawing a new card, debug build | 11 to 23 ms |
| Drawing its next line, debug build | 1 to 3 ms |

The model, with the instructions Sosia ships, from the question being sent to the tag or the whole card being written
(9 questions each, one run):

| Model | Live tag | Written: first line | Written: whole card |
|---|---|---|---|
| Opus 5.6 | 1,268 ms | 1,603 ms | 2,517 ms |
| Sonnet 5.6 | 742 ms | 894 ms | 1,430 ms |
| Haiku 5.5 | 498 ms | 535 ms | 1,366 ms |

So a weather card is on the screen about 1.3 to 1.5 s after the question is sent with Opus, and 0.8 to 1 s with Sonnet.
Nearly all of it is the model. Haiku answered one of the nine in words.

A web page written by Opus took 8,682 ms, and a web search 10,888 ms (`docs/research/widgets.md`).

To measure again:

- `SOSIA_BENCH=1 swift test --filter WidgetSpeed` for drawing (it shows cards on the screen);
- `SOSIA_NET=1 swift test --filter LiveServices` for the services;
- `python3 -I scripts/measure/brain/bench_widgets.py --use-my-plan --runs 1 --ways real-opus,real-sonnet,real-haiku` for
  the model (it uses the Claude plan).

Each turn's line in `timings.jsonl` has `firstWidgetMs`.

## Check by hand

1. Ask "What's the weather in London?" A card offers the widget. **Turn on**: the weather comes in its place.
2. Ask again. It comes at once, and Sosia says one line. With replies on screen it says nothing.
3. Ask "Will it rain in Manchester tomorrow?", "How much is 250 pounds in euros?" and move the slider, and "What time is
   it in Tokyo and New York?"
4. Ask "Will I need a coat?" with the weather up. Sosia answers from the card.
5. Ask "Compare Swift and Rust". The table draws a line at a time.
6. Settings → Widgets: turn currency off, ask again, and Sosia answers in words.
7. **Open Weather** opens Apple's Weather app.
8. Close one with its ×. Let Sosia sleep: the others stay. Press Esc twice: they go.

## Code review — 23 December 2026, against 6b2c67c

### Fixes

- [x] [Correctness, Spec] **Turn on** clicked after Sosia fell asleep sent the place and then dropped the card: sleep and
  Stop look alike to it. The click now fetches whatever the sleep state, and Stop ends it by taking the card away.
  **Not now** clicked asleep reaches the model with the next turn.
- [x] [Correctness, Spec] Esc twice did nothing once Sosia was fully asleep. The stop keys now stay on while a widget is up.
- [x] [Correctness] A card took a click the moment it appeared. It now waits 0.4 s, as the confirm row does.
- [x] [Correctness] A held reply said the widget's line after its own end, or lost it.
- [x] [Correctness] Talking over Sosia during a fetch lost what the widget had to say, and left the pill's words up.
- [x] [Correctness, Spec] A weekend question made two offers for one kind.
- [x] [Correctness, Spec] "Cambridge, MA" gave Cambridge in England, unnamed. American states work by their letters, and a
  town that isn't where it was asked for shows where it is.
- [x] [Correctness, Spec, Standards] The services saw more than the warning said: the owner's languages, and Sosia's name.
  The languages are no longer sent, and the warning gives the name. Redirects aren't followed.
- [x] [Spec] A line that can't be drawn is shown as words. Numbers keep their unit, and "1.2M" beside "900K" draws right.
- [x] [Correctness] "Tomorrow morning", "this weekend", "24 December" and "tonight" are understood. No "-0°".
- [x] [Correctness, Spec] A city whose time zone isn't known is named instead of dropped.
- [x] [Correctness] The fetch from **Turn on** ends when its card is closed, and says it is on its way. A failure is never
  followed by the done sound. A card taller than the screen loses its last parts.
- [x] [Spec, Standards] SPEC §11 says what the widgets send. SPEC §7.4, README, the debug flags and `timings.py` too.
- [x] [Standards] Unused code gone (`isKept`, two fields of the rate, a parameter). Comments corrected. One clock for the
  card and the spoken line. Tests no longer pass by returning early.

### Not fixing

- The place sent is the model's words, not checked against the owner's: "the capital of Peru" has to become Lima. It is 60
  characters at most, and goes only to the weather service.
- VoiceOver can't press a widget's buttons, as with notes: a press carries no real click to check. The same switches are
  in Settings, which works with VoiceOver.
- The currency slider doesn't tell the model its new amount. The note says it may have moved, and gives the rate.
- The turn's note gives only the title of a card the model wrote: the words are in its own conversation.
- The download's size is checked once it is in, not while it comes. Two named services, 4 s at most.
- `firstWidgetMs` can be up to 0.3 s early when the look for room is still running.
- A written card for a kind that is off is not read out: a table makes poor speech. The turn's note stops it arising.
- The remaining naming and small duplication points: judgement calls, no fault behind them.
- `talkingOverSpeechMidTaskStopsTheSpeechButNotTheWork`, an older test, failed once in ten full runs. It races a pretend
  speaker in real time.
