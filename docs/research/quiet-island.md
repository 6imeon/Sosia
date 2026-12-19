# A quiet island, replies in a card, and the orb's colour

**Date:** 2026-12-19
**Asked by:** the owner, 19 December 2026, after playing 2048 with speech off:

- "It keeps talking." The island and the transcript showed "Still pressing keys." three times in a game.
- "If it wants to ask a question and we have speech off, it should do it like Skydive, where it creates text on
  screen, not in the transcript."
- "When speech is off we don't need the whole bar, maybe just the moon with the stop and mute buttons."
- "Let's make it so we can choose the colour of the orb in settings."

The owner looked at three designs on a canvas ("Sosia on-screen mode designs") and chose **A: just the orb, with
the reply in a card under it**.

## 1. Why it kept talking

`Conversation.progressTick` says `TalkWords.progress(step:)` ("Still pressing keys.") after 12 s with nothing
said, up to three times a turn. It treats a long tool run as silence. In a game, one `keys` step can run for
many seconds, and the user is watching it work. The line came from Spark, where a voice call has nothing else to
show.

| Case | What the user sees | Is a line useful? |
|---|---|---|
| A tool is running (keys, clicks, a drawing) | the pointer, the keys, the screen changing | No |
| The brain is thinking, no tool running, replies spoken | the orb only | Yes, after 12 s |
| Replies on screen | the orb's working motion | No: Skydive shows nothing either |

So a line is said only while no tool is running, and only with replies spoken. The 12 s count starts again when
a tool finishes.

## 2. The quiet island (design A)

With replies on screen, the island holds only the orb, Mute and Stop:

- no state word, no timer and no caption row;
- the orb's own motion shows listening, thinking and working, as it does now;
- VoiceOver still hears each state change, as now;
- a question waiting for Return still opens the ask row, so the confirm keys keep their place.

Its width is the padding, the orb's 40 pt column, one gap and the two buttons: 125 pt.

## 3. The reply card

What the island's caption showed now shows in a card 8 pt under the island:

- the reply's current message, Sosia's own lines and notices, as plan 19's caption did;
- 15 pt medium text, up to 8 lines, as wide as the text needs up to 380 pt, with 12 × 16 pt padding;
- the same glass, hairline and shadow as the island;
- it fades and drops in over 260 ms, and fades out when cleared.

**Questions.** A reply that ends with "?" is a question, and it gets a small round "?" badge. It stays until the
user speaks or Sosia sleeps, instead of going after its reading time, because the user may still be deciding. Other
replies keep plan 19's reading time: 4 s plus 60 ms a character, at most 15 s.

The transcript box is unchanged. It shows only when the user asks for it.

The note on each turn (`TalkWords.screenNote`) changes from "a small caption of about two lines" to "a small card
of a few lines". It also says: "If you need the user to choose, ask one short question."

## 4. The orb's colour

The orb, the edge light, the ghost pointer and the Return key all use the theme's four orb colours: `deep`, `body`,
`light` and `glow` (`Tokens.swift`). Turning their hue round, and keeping their saturation and brightness, keeps
the day and night themes' contrast as tuned.

| Choice | Hue shift from blue | Notes |
|---|---|---|
| Blue | 0° | today's, the default |
| Violet | +50° | |
| Pink | +110° | |
| Coral | +150° | |
| Amber | +180° | |
| Green | −76° | |
| Teal | −36° | |
| Graphite | 0°, saturation × 0.12 | almost grey |

The setting is saved with the others, in Settings → Look, as a row of swatches. It applies at once. The menu bar orb
is drawn again in the new colour. The app's icon file stays blue, because it is a fixed file in the bundle.

## 5. Not doing

- **A colour wheel.** Eight tuned choices keep the contrast right; any hue would not.
- **Changing the colour by voice.** Not asked for.
- **Showing the user's words in quiet mode.** Skydive doesn't. The transcript box shows them when it is on.
