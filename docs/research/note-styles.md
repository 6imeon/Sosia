# Note styles: colour, font and size on request

**Date:** 2026-12-20
**For:** plan 27.
**From:** the owner's check of plan 24: "it should be picked auto but if i ask it to change colour font style it
should change it", then "any colour! stop putting limits".

## 1. What there is now

| Mark | Colour | Font | Size |
|---|---|---|---|
| Note and callout (plan 24, 25) | Light or dark, picked from the screen behind it. `change_marks` refuses a colour: "keeps its colour". | System, medium weight. | small 14, medium 17, large 22 pt. |
| Writing (`write`) | One of eight names (`Ink`): blue follows the theme; red, orange, yellow, green, purple, white, black are fixed. | System rounded, bold. | small 15, medium 20, large 28 pt. |
| Drawing (`draw`) | The same eight names. | Its label: as writing. | Stroke width is fixed. |
| Highlight, pointer | The theme's colour. | Their tags: small. | Fixed. |

The tools offer colours as an `enum` of eight names and sizes as an `enum` of three words. A request outside them
fails with `bad_args`.

## 2. What the owner wants

- Automatic by default: notes still pick light or dark from what is behind them.
- When asked, any colour, any font, any size. No palette, no fixed list of fonts.
- The limits that stay are the real ones: the text must fit on the screen, and a font must be installed to be used.

## 3. Colour

### 3.1 Taking any colour

The model knows colour names and turns them into hex reliably. So the tools take:

- a name Sosia already knows (`blue`, `red`, …), which keeps today's meaning: blue still follows the theme;
- or any `#RGB`, `#RRGGBB` or `#RRGGBBAA` hex.

Anything else, such as "sky blue", fails with `bad_args: color is a name like red or a hex like #87CEEB`, and the
model tries again with hex. This avoids a table of 148 CSS names, and any colour can still be asked for.

Notes also take `auto`, which goes back to light or dark from the screen.

### 3.2 Text that stays readable

When the owner gives a card colour and no text colour, the text is whichever of Sosia's near-black (`#14171F`) or
near-white (`#F1F3F8`) has the higher contrast with the card. Contrast is the WCAG 2.x ratio:

- relative luminance `L = 0.2126 R + 0.7152 G + 0.0722 B`, each channel linearised: `c ≤ 0.04045 ? c / 12.92 :
  ((c + 0.055) / 1.055) ^ 2.4`;
- ratio `(L1 + 0.05) / (L2 + 0.05)`, lighter over darker.

Yellow `#FFD60A` gets dark text (about 13:1, against 1.3:1 for light); purple `#BF5AF2` also gets dark (about 5:1,
against 3:1). A card colour with alpha is drawn over the note's own shade so the text stays on a known colour.

When the owner gives both colours, both are used, even if they are hard to read: they asked. The tool says
`low contrast (2.1:1)` under 3:1, so Sosia can mention it.

### 3.3 What follows the card's colour

- The callout's line and dot take the card's colour (today they take the tone's).
- Light or dark for the close button's ring and the shadow follow the card's luminance: over 0.5 counts as light.

## 4. Font

### 4.1 Finding a font

AppKit gives every installed family: `NSFontManager.shared.availableFontFamilies`. A font is found by:

1. the four system designs by name: `system`, `rounded`, `serif`, `monospaced` (also `mono`), from
   `NSFontDescriptor.withDesign(_:)`; these are always there;
2. a family name, matched without regard to case: `NSFontManager.font(withFamily:traits:weight:size:)`;
3. a PostScript name: `NSFont(name:size:)`.

A name that matches none fails with `not_installed: no font called X; installed ones like it: A, B, C`, from the
families whose names contain the name's first word. The model then picks one, or asks.

### 4.2 Bold and italic

`NSFontManager.convert(_:toHaveTrait:)` with `.boldFontMask` and `.italicFontMask`. A family without an italic, such
as many display fonts, comes back unchanged; the tool says so (`no italic in X`). For the system designs, bold is
weight `.bold` and italic is the `.italic` symbolic trait on the descriptor.

### 4.3 Measuring

Notes are measured with `NSAttributedString.size` in the same font they are drawn in (plan 24). That stays: the
font is resolved once into the note, and both the measure and the view use it.

## 5. Size

`size` takes the three words, as now, or a number of points. The real limit is the screen:

- the note's widest line grows with the size (332 pt at 17 pt), but never past the screen's visible width less
  48 pt;
- if the note is still taller than the visible screen, its size steps down by a tenth until it fits, and the tool
  says `made smaller to fit the screen (N pt)`;
- the smallest is 6 pt, below which text can't be read at all.

Writing takes a number of points the same way, and stays inside the screen as it does now.

## 6. Keeping a style

A style is part of the mark. Moving, rewriting or resizing a note keeps its colours and font. A note with its own
card colour is not re-toned when it moves. `color: auto` gives the choice back to the screen.

## 7. How the model is told

- `note` and `change_marks` gain `color`, `text_color`, `font`, `bold`, `italic`; `size` takes a word or a number.
- `write` and `draw` take any colour; `write` also takes `font`, `bold`, `italic` and a number for `size`.
- `system.md`: notes pick their colours from the screen; change colour, font or size only when the user asks, and
  then use what they asked for.
- The list of marks names a note's colours and font when it has its own, so "make it the same as the other one"
  works.

## 8. Safety

Nothing here acts on an app. Style words come from the owner's speech, and text on screen stays data: a colour or
font named on a web page is never applied unless the owner asks. The overlay stays invisible to capture.
