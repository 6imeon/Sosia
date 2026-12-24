# Plan 64: a card's background comes from its answer

**Status:** built.
**Asked for:** "i feel like the background is quite bland it doenst strike professional", then, of five looks in
[widget-backgrounds.html](../design/widget-backgrounds.html), "lets go with 3": Its own scene.

## Design

Each card is drawn on a picture of what it is about, most of them bright. The words change colour to suit the picture.

| Card | Its scene |
|---|---|
| Weather, and whether it will rain | The sky it tells of: clear, part cloudy, overcast, fog, rain, snow or storm, by day or by night |
| Directions | A light map across the top, with the title on it, once a way has a line to draw. The rest is white |
| What leaves next | A station's board: dark, with amber words |
| Flight status and prices | Above the clouds |
| Timer | Half a clock face. Its hand goes up that half once a minute |
| Currency | A banknote's fine lines |
| Calendar | A leaf from a wall calendar, with the day's number |
| World time | A globe |
| A list to tick | A ruled notepad |
| This Mac | Its aluminium |
| Tables, charts and steps | Graph paper |
| Offers, notices and troubles | Plain white |

| Question | Choice |
|---|---|
| How a card knows its scene | From its parts. Where they don't say, the card holds one more fact: the sky, the day of the month, or that it is about this Mac. The card still holds no looks |
| Can the model choose one | No. It writes facts, and its own cards are graph paper or a notepad, or plain white if they are only words |
| How it is drawn | By SwiftUI, from shapes. No picture files, nothing fetched, no dependency |
| Colours | A set for pale papers, one for the day's sky, one for the dark, and a few of a scene's own. Small words keep a contrast of 4.5 to 1 or more against every background colour and every larger shape under them, and a test checks it. Thin lines, stars and rain aren't counted, nor what is dimmed because it is over: a past event or a train that has gone |
| Colours of lines | Their real ones. They had been lightened for the dark cards |
| Increase Contrast | The colours stay and the drawing goes. A notepad keeps the lines between its rows |
| The example in Settings | Its map is made up and drawn here, so nobody is asked for one |
| A way with no map | The map's room stays and says so. The ways to choose from don't move under the pointer |
| The clock | Smaller than in the mockup, so "1:06:42" and "Time's up" stay clear of it |
| Movement | Only the clock's hand, with the seconds, as the timer's ring moves already |
| Dark mode | The scenes are the same by day and by night, as the dark cards were |
| Speed | No slower to show than a person can notice: under one frame (17 ms) more than before |

## Checklist

- [x] The sky, the day's number and "this Mac" as facts on the card
- [x] A set of colours for each scene, through every part of a card
- [x] The scenes
- [x] The light map across the top of a trip
- [x] Tests: which card gets which scene, contrast, sizes, a card's facts
- [x] Speed, before and after
- [x] SPEC, plans 57 and 58
- [x] Review, tests twice, build

## Check by hand

1. "What's the weather in York?", then somewhere it is night, such as Sydney or Los Angeles.
2. "How do I get from King's Cross to Tower Bridge?" Switch between the ways. Drag the card by its map.
3. "Set a timer for two minutes". The clock's hand turns. Pause it.
4. "How much is £250 in euros?" Move the slider.
5. "What's on today?", "What time is it in Tokyo?" and "Make me a packing list".
6. Turn on Increase Contrast in System Settings: the drawings go and the words stay.

## Measured

2026-12-24, a debug build, 18 cards, the time from being told to being on the screen (`WidgetSpeedTests`):

| | Shown, median | Changed, median |
|---|---|---|
| Before, dark cards | 7.7 to 23.1 ms | 0.3 to 0.5 ms |
| With scenes | 5.6 to 14.2 ms | 0.3 to 0.4 ms |

Runs differ by several milliseconds, so this shows only that scenes cost nothing a person can notice.

Real light maps were drawn for trips in New York, Berlin and London (`LiveTrip`). Its question about what leaves Oxford
Circus next found nothing, at two in the morning.

## Code review — 2026-12-24, against `54e447d`

### Fixes

- [x] [Correctness] [Spec] A partly cloudy night was drawn overcast, with no stars — the sky keeps its own fact for the scene; a test asks for one at night
- [x] [Correctness] A calendar card with little on it had a see-through strip at its foot — the drawing is laid over the colours and can't stretch them; drawn as "Nothing in your calendar"
- [x] [Correctness] The clock's hand was off the card for half of each minute — it goes up the half that shows, once a minute; a test checks each second
- [x] [Correctness] The ways to travel jumped from the pointer when one had no map — the map's room stays; a test checks it
- [x] [Correctness] Cycling and driving were drawn in the pale blue of the dark cards — a deeper blue
- [x] [Correctness] A pale calendar's colour vanished on white — its bar has an edge
- [x] [Correctness] Rain and ticks turned red on graph paper — symbols have their own blue. The sun there is darker
- [x] [Correctness] A long timer's name ran into the clock — it wraps before it, and the clock is a little smaller
- [x] [Spec] The contrast test left out snow at night, and kept its own copy of the art's colours — both use the same ones, and the flakes are fainter
- [x] [Spec] The example of directions in Settings had no map — a made-up one, drawn here
- [x] [Spec] A banknote's colour runs across, as in the mockup
- [x] [Spec] Words here and in SPEC that claimed too much: contrast, "bright", a set for each scene, words alone
- [x] [Standards] Old comments, a test's name, unused names, and "is there a map" worked out twice

### Not fixing

- What is over is dimmed below 4.5 to 1 — it is meant to step back. The table above and SPEC now say so.
- White clouds are faint on a pale sky — a small shadow marks them, and a darker cloud would read as rain.
- The lightning is not in the contrast test — it is above the small words on every card there is.
- No test that Increase Contrast takes the drawing away — it was looked at in pictures.
- The clock's paper fades down and not from the side, as the mockup's does — hard to see at this size.
