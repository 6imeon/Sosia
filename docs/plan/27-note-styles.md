# Plan 27: Note styles on request

**Date:** 2026-12-20
**Status:** done.
**Based on:** `docs/research/note-styles.md`, from the owner's check of plan 24: "it should be picked auto but if i
ask it to change colour font style it should change it", and "any colour! stop putting limits".

## Goal

Notes keep picking light or dark from the screen behind them. When the owner asks, Sosia gives a note, a callout,
written words or a drawing any colour, any installed font, bold or italic, and any size that fits on the screen.

**Done means:**

- `note` and `change_marks` take `color` (card), `text_color`, `font`, `bold`, `italic`, and `size` as a word or a
  number of points; `color: auto` goes back to the screen's choice;
- `write` and `draw` take any colour: a known name or a hex; `write` also takes `font`, `bold`, `italic` and a
  number for `size`;
- a card colour with no text colour gets whichever of Sosia's near-black or near-white reads better (WCAG ratio);
- a font is any installed family or PostScript name, or `system`, `rounded`, `serif`, `monospaced`; one that isn't
  installed fails and names installed ones like it;
- a size that won't fit on the screen steps down until it does, and the tool says so;
- a style stays with the mark when it is moved, rewritten or resized;
- the list of marks names a note's own colours and font.

## Left out

| What | Why |
|---|---|
| CSS colour names past the eight Sosia knows | The model turns names into hex; any colour can still be asked for. |
| Highlight and pointer colours | They follow the theme and were not asked about. They can come later the same way. |
| A default style in Settings | The owner asked for automatic by default and changes on request. |
| Stroke width for drawings | Not asked for. |

## Steps

1. **Any colour.** `Ink` becomes a struct: a name and an optional fixed colour. The eight names stay as static
   members, blue still follows the theme, and `Ink(rawValue:)` also takes `#RGB`, `#RRGGBB` and `#RRGGBBAA`.
   `rawValue` gives the name, or the hex. The schemas' colour `enum` becomes a string with a description.
2. **Contrast.** `RGBA.luminance` and `RGBA.contrast(with:)` (WCAG 2.x), and `NoteStyle.textColor(on:)` picking
   near-black or near-white.
3. **Fonts.** `FontChoice` in Overlay: resolves a name, bold and italic at a size into an `NSFont`, or says it isn't
   installed and lists families like it. System designs by name.
4. **Text style.** `TextStyle { font: String?, bold: Bool?, italic: Bool?, points: CGFloat? }`, shared by notes
   and writing. `NoteMetrics` and `NoteLayout` measure with the resolved font, and the views draw with it.
5. **Note colours.** `ScreenNote` gains `fill: RGBA?` and `ink: RGBA?`. With a fill, the tone follows its
   luminance, the view draws the fill and the text colour, and the callout's line takes the fill.
6. **Fit.** A note's widest line is capped at the screen's visible width less 48 pt; a note taller than the screen
   steps its size down by a tenth until it fits, down to 6 pt.
7. **Tools.** `note`, `change_marks`, `write`, `draw` take the new arguments. `change_marks` applies them to notes
   and writing, keeps them on moves and rewrites, and `color: auto` clears a note's fill and text colour. Results
   say `low contrast (N:1)` under 3:1, `made smaller to fit the screen (N pt)` and `no italic in X`.
8. **Marks list.** A note or writing with its own style lists it: `#FFD60A on #14171F, Georgia bold`.
9. **Prompt.** `system.md`: notes pick their colours from the screen; change colour, font or size only when the
   user asks, and use exactly what they asked for.

## Checklist

- [x] `Ink` takes any hex colour and keeps its eight names; blue follows the theme
- [x] `RGBA` luminance and contrast, with tests against known WCAG values
- [x] Text colour picked for a card colour, tested (yellow, purple, black, white)
- [x] `FontChoice` resolves system designs, families (any case), PostScript names, bold and italic; tested with
      fonts every Mac has
- [x] A missing font fails with names of installed ones like it
- [x] Notes measure and draw with their font; writing too
- [x] Note fill and text colour drawn; the tone follows the fill; the callout's line takes the fill
- [x] Size as a number; a note too big for the screen steps down and says so; tested
- [x] `note`, `change_marks`, `write`, `draw` take the new arguments; schemas and argument names updated
- [x] Styles kept on move, rewrite and resize; `color: auto` clears them; tested
- [x] Low contrast and missing italic reported
- [x] Marks list and the turn's note name a note's own style
- [x] `system.md` updated
- [x] SPEC §7 rows for `note`, `write`, `draw`, `change_marks` updated
- [x] format, lint, `swift test` twice, `build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit and push
- [x] Owner checks by hand: "make that note yellow"; "use Georgia, bold"; "make it 40 point"; "back to normal";
      written words in a hex colour (20 December 2026: all five passed on the Claude Code brain)

## What changed from the plan, and why

| Change | Why |
|---|---|
| "default" (also "normal", "sosia") as a font puts the mark's own font back | "Back to normal" needed a way to undo a font; a size word already undoes points and `color: auto` undoes colours |
| `ink(_:)` in the tool host is `@inline(never)` | Inlined into `draw`, the typed throw from `colour` crashed the Swift 6.4 release compiler while splitting the coroutine. Debug builds were fine |
| The old test "notes keep their colour" now checks that a note takes the colour asked | Plan 24 kept notes' colours fixed; this plan reverses that on purpose |
| `NoteLook.readable(on:)` picks the words' colour, not `NoteStyle.textColor(on:)` | The card, words and tone travel together as `NoteLook`, which the callout's line uses too |
| `ScreenNote.fill` and `ink` are `Ink?`, not `RGBA?` | An `Ink` keeps the owner's own words (yellow, #87CEEB) for the marks list; it turns into a colour when drawn |
| Results say "its words are hard to read on its card (contrast N:1)", not "low contrast (N:1)" | Plain words tell the model what to say to the owner. `NotePlaced` writes them, for the tools and for `change_marks` |
| The marks list says "card #FFD60A, words #14171F, Georgia bold" | "on" was unclear when only one of the two colours is the owner's |
| `size` also takes "40pt" or "12 pt" as text, and spaces round a word | Models write sizes both ways; refusing them would only cost a retry |
| A size past 10,000 pt is taken as 10,000, and one that isn't a finite number is refused | Code review: "inf" looped for ever on the main thread. Nothing bigger can be drawn; the mark still steps down to fit and says so |
| Notes keep 8 pt plus 24 pt clear of the visible screen each side, not 48 pt in all | The 8 pt margin is where every note is placed; the 24 pt is `Tokens.ScreenNote.screenMargin` for sized notes |
| Writing steps down to fit its screen too, and says so | Code review: very large writing had no limit at all and could not be drawn |
| A shrink is kept apart from the owner's size (`shrunk`), and fitting starts again from the owner's size | Code review: a shrunk note never grew back and was listed as the owner's choice |
| The size-word helpers `NoteMetrics.size(of: String)` and `NoteLayout.size(of: String)` stay | Drawing labels and many older tests use them; the unused font and width helpers went |
| `TextStyle` is now `MarkTextStyle`, and the app's alias is gone | Carbon has its own `TextStyle` |

## Code review — 20 December 2026, against e832d8a

### Fixes

- [x] [Correctness] A size of "inf" as a string passes `ToolArgs.points`, and `NoteMetrics.fitted` loops for ever on
      the main thread, so Stop is dead — reject sizes that aren't finite, and cap sizes at 10,000 pt; fitting
      stops on a size that isn't finite
- [x] [Correctness] Writing is never fitted: at "inf" the layer frame is NaN, at 1e9 it can't be drawn — fit
      writing to its screen like a note, and say so
- [x] [Correctness] `FontChoice.families()` costs about 10 ms and runs on every measure — resolve a font name once,
      cache the family list, and skip the lookup when drawing
- [x] [Correctness] `rewritten` fits a note to the whole screen, not the visible frame — fit to the visible frame
- [x] [Correctness] A shrink is stored as the owner's size and never grows back; only some shrinks are reported —
      keep the fitted size apart from the asked size, and report every shrink
- [x] [Correctness] The contrast check ignores see-through words — composite the words on the card first
- [x] [Correctness] `Ink` accepts "#+FFFFF" — accept hex digits only
- [x] [Correctness/Spec] `color: auto` on writing or a drawing says "keeps its colour" — say it has no auto colour
- [x] [Correctness] "large " and "12 pt" are refused — trim before and after taking off "pt"
- [x] [Spec] Large writing wraps wider than before — grow the wrap width only for sizes in points
- [x] [Spec] The colour description doesn't mention `#RRGGBBAA` — add it
- [x] [Spec] The purple test doesn't check that its words are dark — check it
- [x] [Spec/Standards] Plan differences not recorded: `NoteLook.readable(on:)`; `Ink?` fields; "hard to read
      (contrast N:1)" wording; marks list "card …, words …"; "40pt" accepted; the margin — add rows
- [x] [Standards] `FontChoice.font` repeats its fallback three times, and `has` repeats the base lookup — one
      fallback and one `base(_:size:)`
- [x] [Standards] `placeNote` and `noteRoom` both work out the screen — work it out once
- [x] [Standards] The "made smaller" and "hard to read" phrases are built in two modules — build them in one place
- [x] [Standards] `TextStyle` clashes with Carbon's, needing an alias — rename it `MarkTextStyle`
- [x] [Standards] `let (dark, light) = (lightInk, darkInk)` reads backwards — name them for the card they suit
- [x] [Standards] The 48 pt screen margin is written twice — one token
- [x] [Standards] Size-only wrappers `NoteMetrics.font(_:)`, `textWidth(_:_:)`, `size(of:_:)` and
      `NoteLayout.font(_:)` are unused or pass straight through — remove or point callers at the note versions
- [x] [Standards] The size and font message sits in the apply loop — move it into `styleNotes`

### Not fixing

- Bundling card colour, word colour and font into one type (Data Clumps) — four uses, each clear; the change
  would touch a lot mid-testing.
- The "default" font name as a sentinel (Primitive Obsession) — handled in two places, both tested.
- `writeNow` switching on the place twice — a small saving in old code.
- A see-through card shifting when the note moves — it is drawn over the note's own shade, which follows the
  screen by design.
- The bad-colour error wording differs from the research — listing the names helps the model more.
