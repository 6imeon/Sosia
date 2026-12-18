# Research: a better transcript box, shorter replies, and the orb as the icon

**Date:** 2026-12-18
**For:** plan 12. **Asked for by the owner after trying plan 11:** the transcript box "isn't very nice"; Sosia
"still does very long explanations"; "for the logo we can just use the orb, and for the icon the orb as well".

## 1. The transcript box

### 1.1 What is wrong with it

| Problem | Cause |
|---|---|
| A tall, mostly empty box with two lines at the bottom | `.frame(maxHeight: 280, alignment: .bottom)` is a flexible frame. It takes the full height on offer, up to 280 pt, whatever its lines need. |
| Hard to tell who said what | Both speakers are plain text with a small grey "You" or "Sosia" in front. |
| Lines jump in | No transition: a new line appears at once and pushes the others up. |
| Reply segments run together ("roughly.I've") | The brain's text segments, one per message, are joined with no space (see §2). |

### 1.2 Three designs

They are on the design canvas "Sosia transcript and orb icon designs". Each plays the same short conversation
on a loop, by night or by day.

| | A · Thread | B · Captions | C · Side rail |
|---|---|---|---|
| Where | Under the island, 420 pt wide | Under the island, centred, no box | Docked to the right edge, full height |
| Shape | One glass card that fits its lines, up to 280 pt | One small glass pill per line | A slim glass panel with a header and a hint |
| Who said it | Your words in a tinted bubble on the right; Sosia's on the left after the orb's dot | Sosia larger with the dot; you smaller and fainter | A small "YOU" or "SOSIA" label and time |
| History | The newest lines; the top fades once full | Only the last two lines; they fade after a quiet spell | Everything, newest at the bottom |
| Motion | Lines rise in | Lines rise in; old ones shrink away | The panel slides in; lines rise in |
| Covers the screen | A little, near the top | Least | A strip down the right |

**Choice for now: A.** The owner later chose B (§4). A fixes the empty box directly and keeps the box where plan 11 put it, so placement and
the confirm card's rule (the box sits below the island's level) stay as they are. B or C can replace it later
without touching anything outside `TranscriptView`, except C's placement.

### 1.3 Measuring the lines in SwiftUI

The box must be as tall as its lines, and no taller than 280 pt. `onGeometryChange(for:of:action:)` (macOS 15
and later) reports the lines' own height after `fixedSize(vertical:)`; the frame then takes
`min(height, room)`, clipped, aligned to the bottom so the newest line shows. A mask fades the top 40 pt only
when the lines overflow.

Motion uses a spring keyed on the list of line ids, so a new line animates but a line growing word by word does
not. With Reduce Motion on, there is no animation.

## 2. Long explanations

### 2.1 Where they come from

The brain streams text as it writes it. Plan 08 made Sosia say words before a tool call at once, while the
tool runs (SPEC §9.5, "speak and act together"). That holds for every message, so the model's talk between
steps is said and shown too:

> Search box frame spans e41–e45 roughly. I've circled the search box in the middle of the page. The circle
> fades after a few seconds.

The prompt already says "Write nothing between tool calls", and the model still does it at times. A prompt
alone is not enough.

### 2.2 The fix

| Words | Before | After |
|---|---|---|
| Before the first tool call | Said at once | Said at once (unchanged: "Opening Notes." while it opens) |
| Between tool calls | Said at once | Held; dropped when the next tool starts |
| After the last tool call | Said at once | Held until the reply ends, then said |
| Held words longer than 160 characters | | Said from then on as they come: that is an answer, not talk between steps |

The 160-character limit keeps a long answer after a look ("What's on this page?") from waiting for the whole
reply. One or two short sentences of narration fit under it.

When a new message's words follow a tool, a space is put between them and the words before, if neither has
one.

The prompt gains one rule: never say control ids, coordinates, sizes or tool names, or how something was found;
after pointing, highlighting, drawing or writing, say "There." or "Done." and nothing more.

## 3. The orb as the logo and icon

### 3.1 The artwork

The orb is drawn by the island's own Metal shader. `OverlayRenderer.renderOffscreen` renders it to bytes. A
test that runs only when asked (`scripts/render-orb.sh`) renders the day orb at 1024 px, settled for two
seconds at a fixed time, so each run gives the same image:

| File | Use |
|---|---|
| `Resources/app/AppIcon.icon/Assets/orb.png` | The app icon's orb, with room for its glow (since plan 13, the tight orb) |
| `docs/design/logo/orb.png` | The logo: the orb filling its frame |

### 3.2 App icons on macOS 26

macOS 26 draws every app icon in its rounded-square shape. An icon that doesn't fit the shape is shrunk and put
on a grey tile. Icon Composer files (`.icon`: an `icon.json` and its images) are the native format. `actool`,
which comes with Xcode, compiles one into `Assets.car` for macOS 26 and an `AppIcon.icns` for older systems,
and the app names it with `CFBundleIconName` and `CFBundleIconFile`.

Tried here with Xcode 27's `actool`:

```
xcrun actool Resources/app/AppIcon.icon --compile <out> --platform macosx \
  --minimum-deployment-target 26.0 --app-icon AppIcon --output-partial-info-plist <out>/partial.plist
```

It wrote `Assets.car`, `AppIcon.icns` and both Info.plist keys. The icon came out as a proper rounded square.

Sources: [9to5Mac on grey-box icons](https://9to5mac.com/2025/08/08/macos-tahoe-fix-gray-box-icons/),
[Apple developer forums on Icon Composer and older systems](https://developer.apple.com/forums/thread/794485),
[Michael Tsai's round-up](https://mjtsai.com/blog/2025/08/08/separate-icons-for-macos-tahoe-vs-earlier/).

### 3.3 Options shown to the owner

| App icon | Menu bar |
|---|---|
| 1 Night sky: the day orb and its glow on deep navy | a Colour orb: a tiny real orb |
| 2 Daylight: the orb on a pale blue tile | b Solid orb: a disc with its highlight cut out |
| 3 Graphite: the night orb on graphite | c Outline orb: a ring with two cloud strokes |
| 4 Full bleed: the orb's clouds fill the tile | |

**Defaults built: 1 and b.** The owner later chose 4 and a (§4). The navy ground makes the orb's glow read in the Dock. The menu bar wants a
one-colour template image, which macOS tints for light and dark bars; b keeps the orb's shape and reads at
16 pt. Either is a small change if the owner picks another.

## 4. The owner's choice

On 18 December 2026 the owner chose from the canvas:

| What | Choice | What it means in the app |
|---|---|---|
| Transcript | B · Captions | The newest two lines as glass pills under the island; they fade after 6 s of quiet |
| App icon | 4 · Full bleed | The orb's clouds fill the rounded square |
| Menu bar | a · Colour orb | A 16 pt orb drawn once at launch by the island's shader, in colour, not a template |
| Logo | The orb and the word "Sosia" | Two lockups, dark ink for light pages and light ink for dark ones |

### 4.1 Captions in SwiftUI

Captions need no measuring: each pill is as tall as its text, and the stack sits at the top of a fixed panel.
The panel ignores the mouse, as before, so nothing under the empty part of it is blocked. Each caption has a
line limit (three for Sosia, two for you), and the panel is sized for both at their limit. Past it, SwiftUI's
head truncation cuts the middle of the text, so the first and the newest words show.

- **The last two lines.** `TranscriptLog` keeps the full log, so turning the box off and on again loses nothing;
  the view shows `captions`, its last two lines. The older one is at 60 % opacity.
- **Fading out.** A `.task(id:)` restarts when a line changes, when the box comes back on screen, or when the
  island's phase moves between busy and not. It shows the pills; then, unless someone is talking, Sosia is
  working or a question waits, it waits 6 s and fades them. A newer line cancels the wait. Sosia's words reach
  the log faster than they are spoken, so the busy check is what keeps a long answer up until it ends.
- **Who said it.** Sosia's line is larger (16 pt medium) after the orb's dot; yours is smaller (13.5 pt) and
  fainter, after a hollow ring. Screen readers hear "You: …" or "Sosia: …".
- **Motion.** A new line rises in with a spring, and the line it pushes out shrinks away. With Reduce Motion,
  lines only fade in and out.

### 4.2 A colour orb in the menu bar

Menu bar images are usually template images, which macOS tints. A colour image is allowed, and many apps use
one; it is not tinted when the item is pressed, which is fine for a round mark. The orb is rendered once by
`OverlayRenderer.renderOffscreen` at four times its point size, so it stays sharp on any display. It uses the
island's own renderer, so the shaders compile once. Loading them is async, so the template disc from plan 12
shows for a moment at launch and stays if Metal is missing.

### 4.3 The full-bleed icon

The `.icon` keeps one layer: the tight orb, scaled to 1.7 so its clouds pass the rounded square's edges, over a
deep navy fill (`#173470`). At that scale the orb covers the whole tile, so the fill shows only if the art
changes. Glass is off for the layer, so its clouds are not blurred, and translucency is off.
`actool` compiles it as before.

### 4.4 The logo lockup

`scripts/render-orb.sh` draws it with the orb: the orb 216 px tall, a 34 px gap, then "Sosia" in the system font
(168 pt semibold, kerned −3.4), centred on the orb by its cap height, on a clear ground 320 px tall. The ink is
the theme's: `#14171F` on light pages, `#F1F3F8` on dark ones. The README picks one with `<picture>` and
`prefers-color-scheme`.

| File | Use |
|---|---|
| `docs/design/logo/sosia-light.png` | The logo on light pages |
| `docs/design/logo/sosia-dark.png` | The logo on dark pages |
| `docs/design/logo/orb.png` | The orb alone, for square spaces |
