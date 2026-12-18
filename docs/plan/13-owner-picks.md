# Plan 13: the owner's picks — captions, a full-bleed icon, a colour orb, the logo

**Date:** 2026-12-18
**Status:** done.
**Based on:** `docs/research/transcript-voice-icon.md` §4; the owner's choices on the design canvas, 18 December
2026.

## Goal

Build what the owner chose from the canvas, in place of plan 12's defaults.

**Done means:**

- the transcript shows as captions (design B): the newest two lines, each on its own glass pill under the island,
  Sosia's larger after the orb's dot, yours smaller after a ring; they rise in, the older one dims, and both
  fade after 6 s of quiet once nobody is talking or working; they come back when the box is shown again;
- the app icon is the orb full bleed (option 4): its clouds fill the rounded square, on deep navy;
- the menu bar shows a small colour orb (option a), with plan 12's template disc as the fallback;
- the logo is the orb with the word "Sosia", in a light and a dark version, and the README shows the one that
  suits the reader's theme.

## Left out

| What | Why |
|---|---|
| Designs A and C | Not chosen. A is replaced, not kept behind a switch |
| A live, animated orb in the menu bar | One still is enough; the island shows the live orb |
| A tinted or clear look for the icon | Needs Icon Composer layers; the orb is one picture |
| Scrolling back through the transcript | As in plan 11: the panel ignores the mouse (SPEC §11) |

## Dependencies

None added.

## Steps

1. `TranscriptLog.captions`: the last two lines. The full log stays, so nothing is lost when the box is off.
2. `TranscriptView` rewritten as captions, with one `CaptionStyle` per speaker and a line limit each (three
   and two). The panel keeps its place under the island and its pass-through hit test; it is sized for both
   captions at their limit (660 × 183 with margins).
3. The quiet clock: `.task(id:)` on the log, a count of times the box came on screen, and whether the island is
   busy (hearing, working, speaking or waiting). A new line or showing the box again brings the captions back;
   while busy they stay.
4. `OrbStill`: one settled frame of the orb, shared by the menu bar and the art test.
   `Overlay.menuBarOrb(points:)` renders it with the island's own renderer at four times its size.
5. `AppDelegate.buildStatusItem`: the template disc first, then the colour orb once the shader has loaded.
6. `AppIcon.icon`: the tight orb at scale 1.7 over `#173470`, glass and translucency off.
7. `OrbArtTests` (run by `scripts/render-orb.sh`): the orb, the app icon's orb, and the two lockups.
8. README: the lockup in a `<picture>` with a dark source.
9. Docs: research §4, `logo.md`, the roadmap.

## Checklist

- [x] `TranscriptLog.captions` returns the newest two lines, and a test covers it
- [x] Captions view: two pills, sizes and inks as in research §4.1, older line at 60 %
- [x] Rise-in and dim with a spring, the pushed-out line shrinks away; only fades with Reduce Motion
- [x] Fade after 6 s of quiet, never while busy; a new line or showing the box again brings them back
- [x] Long lines stop at their line limit with the newest words showing, inside the panel
- [x] Solid pills with Reduce Transparency or Increase Contrast, as the island does
- [x] "You: …" and "Sosia: …" for screen readers
- [x] The panel still lets every click through, and the confirm card still falls back below it
- [x] `OrbStill` and `Overlay.menuBarOrb(points:)`
- [x] The menu bar shows the colour orb; the template disc is the fallback
- [x] `AppIcon.icon` full bleed; `actool` compiles it
- [x] `scripts/render-orb.sh` writes `orb.png`, the icon's orb, `sosia-light.png` and `sosia-dark.png`
- [x] README shows the lockup for light and dark
- [x] Research §4, `logo.md` and the roadmap updated
- [x] `swift format`, `scripts/lint.sh`, `swift test` (twice) and `scripts/build-app.sh` pass
- [x] Look at the built app's icon
- [x] Code review against `5c2c071`; findings fixed or recorded
- [ ] Commit and push

## Code review — 2026-12-18, against 5c2c071

### Fixes

- [x] [Correctness] The captions faded while Sosia was still speaking: the words reach the log before they are
  said (`TranscriptView.swift`, the quiet clock). The island's phase now sets `TranscriptModel.busy`; the clock
  doesn't run while hearing, working, speaking or waiting.
- [x] [Correctness][Spec] Every relayout of the island bumped the show count, so faded captions popped back on
  each step (`Overlay.placeTranscript`). It now counts only when the panel was not on screen.
- [x] [Correctness][Spec] Long lines could grow past the fixed panel and be clipped. Each caption has a line
  limit with head truncation, and the panel's height is worked out from both limits.
- [x] [Correctness] `menuBarOrb` compiled the shaders a second time at launch. It is now an `Overlay` method
  that awaits the island's own renderer.
- [x] [Spec] Reduce Motion turned off every caption animation, not just the motion. It now fades lines in and
  out.
- [x] [Spec] Design B's older line "shrinks away": the removal now scales down as it fades.
- [x] [Spec] The research said the navy fill shows where the clouds thin out; at scale 1.7 the orb covers the
  tile. The doc now says so.
- [x] [Spec][Standards] Stale docs: README's transcript lines, research §3.1 and §4.1, `render-orb.sh`'s
  header, and `logo.md`'s template-mark advice.
- [x] [Standards] `icon.json` was reformatted; it is back in Icon Composer's style, with only the real changes.
- [x] [Standards] Duplicated caption branches and the size, weight, padding and width that travel with them:
  now one `CaptionStyle` per speaker, which also names the repeated 13.5 and 14.
- [x] [Standards] Names: `shown` (an `Int`) is now `reveals`; `maxHeight` is now `height`. The orb's menu bar
  size moved from `StatusIcon` to `AppDelegate`, which uses it.
- [x] [Standards] `OrbArtTests.lockup` built its font inline and read it back; it is now a local.
- [x] [Standards] Research lines widened by the "owner later chose" notes are rewrapped.

### Not fixing

- `renderOffscreen` waits on the GPU on the main actor — a 64 px frame once at launch, under a millisecond;
  Stop cannot be pending then.
- The colour orb is the day orb on a dark menu bar too, and is not tinted when pressed — the owner chose a
  colour orb; a round mark needs no pressed tint.
- Small unasked changes (the glass shadow 20 → 14, the provisional ink 0.5 → 0.55, `@MainActor` on
  `OrbArtTests`) — they match the captions' smaller pills and the Overlay target's main-actor default.
