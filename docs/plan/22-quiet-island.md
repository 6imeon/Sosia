# Plan 22: a quiet island, replies in a card, and the orb's colour

**Date:** 2026-12-19
**Status:** done.
**Based on:** `docs/research/quiet-island.md`.

## Goal

With replies on screen, Sosia is quiet and small, as Skydive is:

- the island is only the orb, Mute and Stop;
- replies, questions and notices show in a card under it;
- "Still pressing keys" lines stop while something is visibly happening.

The owner can choose the orb's colour.

**Done means:**

- progress lines are said only with replies spoken, and only while no tool runs;
- with replies on screen, the island is the orb, Mute and Stop; the ask row still opens for a question that waits
  for Return;
- the island's words show in a card under it: up to 8 lines, as wide as needed up to 380 pt;
- a reply ending in "?" gets a "?" badge and stays until the user speaks or Sosia sleeps;
- the on-screen note per turn speaks of a card and of asking one short question;
- an orb colour setting with eight choices, applied at once to the orb, the edge light, the pointer, the keys and the
  menu bar icon.

## Left out

- A colour wheel, a colour by voice, and the user's words in the card (research §5).

## Dependencies

None added.

## Steps

1. **Progress lines (`Conversation`):**
   - `toolRunning` is true from `.toolStarted` to `.toolFinished`;
   - `progressTick` waits while a tool runs, and gives up with replies on screen;
   - `quietSince` restarts when a tool finishes.
2. **The quiet island (`Overlay`, `IslandModel`, `IslandView`):**
   - `Overlay.setQuiet(_:)` sets `model.quiet`;
   - quiet, the row is the orb and the buttons, and the island is 125 pt wide unless the ask row shows;
   - the caption moves to a card under the island;
   - the island's frame on screen is the group: the island and the card, centred;
   - the transcript box goes under the group.
3. **The card's size (`IslandMetrics.card`):** the text measured at 15 pt medium in at most 380 − 32 pt (less the
   badge), at most 8 lines.
4. **Questions:** `Caption.isQuestion` when the text ends in "?". `Conversation.holdCaption` doesn't time a question
   out.
5. **Talk:** tells the overlay the mode at wake and when the `replies` tool changes it.
6. **`TalkWords.screenNote`:** a card of a few lines; one short question when the user must choose.
7. **The orb's colour:**
   - `OrbColour` in Overlay, eight cases, each with a hue shift and a saturation factor;
   - `Theme.of(dark:colour:)` turns the four orb colours;
   - `Overlay.setOrbColour(_:)` applies it, and `menuBarOrb` draws in it;
   - `SosiaSettings.orbColour`, decoded with a default;
   - Settings → Look shows the eight as swatches;
   - AppDelegate applies a change and redraws the menu bar icon.
8. **Tests:**
   - progress lines: quiet while a tool runs, none on screen;
   - quiet width, card size and the group's size;
   - a question isn't timed out;
   - hue turning keeps brightness and is identity for Blue;
   - settings decode the colour with a default.

## What changed from the plan, and why

| Plan said | Done instead | Why |
|---|---|---|
| `Theme.of(dark:colour:)` | `Theme.of(dark:).tinted(colour)` | One small step on top of the existing themes; the menu bar icon reuses it on the day theme. |
| Questions found by `Caption.isQuestion` | Also `Caption.looksLikeQuestion(_:)`, public | `Conversation.holdCaption` needs the same test before a caption exists. It skips closing quotes and brackets. |
| A visual check before review | Left to the owner's checks by hand | The overlay is hidden from capture, so a screenshot from here can't show it. |
| Screen note: a card, and one short question | Also "one to three short sentences" (was one or two) | A card holds up to 8 lines; three short sentences fit and answer more questions in one go. |
| A tool keeps progress lines away | For up to 30 s (`toolQuiet`) | Review: a slow step that shows nothing (a long read or a retry) still needs a line. |
| The island's panel takes clicks | Only with the pointer over the island or the card | Review: the card made the panel much bigger, and a panel that takes clicks takes them over its whole frame. |
| Graphite keeps the blue's brightness | Darker by day (× 0.62) | Review: pale grey hid the pointer on white pages. |

## Checklist

- [x] Progress lines only with replies spoken and no tool running; tests
- [x] Quiet island: orb, Mute and Stop; ask row kept
- [x] Reply card under the island, sized to its text; group placement; transcript under it
- [x] Question badge, and no time-out for a question; tests
- [x] Talk tells the overlay the mode at wake and on change
- [x] Screen note updated
- [x] Orb colour: `OrbColour`, the themes, overlay, menu bar icon, setting, Settings swatches; tests
- [x] `swift format`, lint, `swift test` twice, `build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit, push
- [x] Owner checks by hand: quiet island in 2048, a question, each orb colour on light and dark
      (20 December 2026: all three passed, with the island as plan 24 left it)

## Code review — 2026-12-19, against e8798f9

Standards: 0 hard violations, 9 smells (worst: the orb column's 40 pt in three places). Spec: 2 gaps (worst: SPEC.md
not updated). Correctness: 6 findings (worst: white text on a light body for some colours, on the Return key).

### Fixes

- [x] [Correctness] White on `theme.body` is hard to read for Teal, Green, Graphite and at night
  (`IslandView` KeyCap and badge) — `Theme.onBody`: white at contrast 3 or more, else dark ink; tested for each
  colour.
- [x] [Correctness] Graphite's pointer is pale grey on white pages — Graphite is darker by day; the highlight
  stays bright.
- [x] [Correctness] A tool silences progress lines for as long as it runs (`Conversation.progressTick`) — a tool
  keeps the quiet for up to 30 s; tested.
- [x] [Correctness] With replies on screen the progress loop ends, so a switch back to speech mid-turn has no
  lines — the loop waits instead.
- [x] [Correctness] `toolRunning` is one flag; a call cancelled before it starts ends another's quiet — running
  tools are kept by call id; tested.
- [x] [Correctness, Spec] The quiet island draws at 131 pt, not 125: the stack's gap counts twice round the
  spacer (`IslandView.row`) — no spacer when quiet.
- [x] [Correctness] The island's panel takes clicks over its whole frame, now up to about 452 × 300 pt
  (`Overlay.placeIsland`) — the panel takes clicks only while the pointer is over the island or the card
  (`IslandModel.hitRects`, pointer monitors while awake); tested.
- [x] [Correctness] A question vanishes if the speech that took it away comes to nothing — it comes back; tested.
- [x] [Spec] SPEC.md not updated — §6.3 progress lines, §7 `replies`, §9.11 replies on screen, §10 states and the
  orb colour.
- [x] [Standards] The orb column's 40 pt three times; the badge room twice; "the caption row shows" twice —
  `Tokens.Island.orbColumn`, `Tokens.Card.badgeGap`, `IslandMetrics.badgeRoom`, `IslandModel.captionRow`,
  shared `rowPadding` and `buttonsWidth`.
- [x] [Standards] Unused `HSB.init(hue:saturation:brightness:)` — deleted.
- [x] [Standards] `Caption.looksLikeQuestion` has no doc comment — added.
- [x] [Standards] `OrbColour.swatch` reaches into `Theme.day` — now `Theme.day.tinted(self).body`, the same path
  the overlay uses.
- [x] [Standards] The colour setting's save isn't tested — `anOrbColourSavesOnceAndShowsAtOnce`.

### Not fixing

- [Standards] The settings callbacks (`shortcut`, `changed`, `transcript`, `colour`) travel as separate closures,
  and `SettingsWindow` only passes them on — the pattern predates this plan; worth one "effects" type when the
  next setting needs a callback (plan 23 adds Approvals, which saves only).
- [Standards] `setQuiet(mode == .onScreen)` written twice in `Talk` — two short lines; a helper would hide more
  than it saves.
- [Spec] The card cuts at its end, where the old caption cut at its start — the screen note asks for one to three
  sentences, so 8 lines is rarely reached, and a question's end must show. Plan 24's notes revisit long replies.
- [Correctness] With the transparent part let through, Accessibility's hit test at a point under the card may
  still find Sosia's own element (`Hands.facts(at:)`) — pre-existing for every overlay panel; the confirm rules
  for the model's `ask_confirm` and provenance still apply. Recorded for plan 24, whose notes cover more of the
  screen.
- [Spec] A notice ending in "?" would get the badge — no such notice exists.
- [Spec] The card's height cap leaves up to 3 pt spare at 8 lines — cosmetic.
