# Plan 112: Slides and several products in one presentation, and an ending that stays

**Date:** 2026-12-30
**Goal:** Sosia presents the deck, then shows the product live, then goes on in a second product that works with the first, in another tab.
At the end it stays, takes questions, and goes only when the owner says so.
**Based on:** `docs/research/presenting.md` ("From slides to a product, and from one product to the next"). **Needs:** plans 109, 111.
**State:** Built, and committed on 30 December 2026 for 0.1.6.

The owner: "what if I wanted Sosia to do a presentation and then a live demo of a SaaS site? What if it's two that work together, in two
different tabs? It begins in one tab and proceeds to the next. Also, when Sosia finishes it just exits. Keep it on until the user exits.
If there are questions, we want Sosia to be able to answer."

## What was so before

| | Before |
|---|---|
| Slides, then a product | It could be done: a script may have both. Sosia was never told so, and hadn't been tried |
| Two products | Both could be named as places, but the only way to one was to open its address anew. Going back lost what had been done there, and left one more tab each time |
| Which is in front | Any allowed page counted, so the first product's page passed for the second's while that was still loading |
| The end | The real thing stayed. A **rehearsal** closed itself after the last line; so did a recording, and so did "End" after the closing words |

## What it does

| Asked for or done | What happens |
|---|---|
| "Present the deck, then show Rowan and Tally live" | One script: slide scenes and product scenes, in any order |
| Before the first word | Each product is opened behind the title, in a tab of its own. Nobody watches a page load |
| A step **Go to Tally** | Its tab comes to the front as it was left. The surround never opens, so the other tabs aren't seen |
| Something done in the first should show in the second | The step names the words that prove it. Not there: the page is loaded again, twice at most |
| Which product is this? | With more than one, its name stands above the page |
| A link in one opens the other | That tab is the other product's from then on |
| A product asks for a sign-in | It is said by name. Sosia never signs in. In front of people the picture from the check is used |
| "Can Tally do…?" while Rowan is on | Sosia shows Tally, answers there, and the script goes back to Rowan by itself |
| "Go back to the slide with the price" | The slide, then back |
| The last line has been said | What was shown last stays. "What would you like to ask?", unless the script asked |
| Questions at the end | The first within 45 seconds, and one that follows an answer within 12, need no name. After that its name |
| "No, that's all" | The closing words, once. It still stays |
| **End**, "end the presentation", Esc twice | Only now it goes. A rehearsal goes back to the script. The products stay open in the browser |
| A recording | Stays on the last picture without a word: stop the recorder, then press End |
| Nobody says anything for an hour | It stays. The display doesn't sleep, and nor does Sosia |

## Decisions

| Question | Decision | Why |
|---|---|---|
| Tabs, or two windows side by side? | Tabs, one product at a time | Half a screen each is too small to read in a room, and the eye has one place to be |
| How is a tab known? | By the number Sosia gave it when the script opened it (plan 109). It is only shown when its page is one of that product's | Titles change. Never one of the owner's own tabs |
| Which steps lead to a product? | `go`, with its name. With several, every scene's way in begins with it | A scene begun from the middle must not press buttons in the wrong product |
| And a scene that needs what the other did? | It has no way in of its own: "Rehearse from here" does what led to it first | |
| Why load the page again? | A browser slows a page that is behind to once a minute after five minutes, and may put it to sleep | See the research |
| Old tabs of the last run? | Closed once the new ones are there, unless the owner used them | Each rehearsal would leave two |
| Name needed at the end? | Not at first, then yes | "Any questions?" and then deaf to them is rude. But people soon talk among themselves |
| Who may end it? | The owner, by a click, a word or Esc | Their word |

**Left out:** two windows side by side, signing in, products on two screens, a phone as the second product.

## Checklist

- [x] Research: moving between slides and products, pages that are behind, what stays up during questions
- [x] Places with a name and a first page; `go`; the script turned down when a scene would begin in the wrong product
- [x] Tabs shown and loaded again through accessibility, by number, only the presentation's own
- [x] Opened before the first word; the last run's closed
- [x] A new page is waited for until it is the right product in a new tab
- [x] Words from the other product waited for, with the page loaded again
- [x] The name above the page
- [x] Another product, or a slide, for a question, and back
- [x] The end stays: rehearsal, real thing, recording. Closing words and End on the bar
- [x] Questions without the name, for a while
- [x] No sleep of the display or of Sosia meanwhile
- [x] A hint when a script changes over too often
- [x] What the model is told; the handbook; SPEC
- [x] Tests, with a browser that isn't there; a real Chrome with `scripts/measure/places.sh`
- [x] Two pretend products and a deck to try it on
- [x] A panel at the end of a long page is found after a press (see below)
- [x] A button that comes to life counts as something new; the check says "was there before the step" when it was
- [x] One check finds all there is: it goes on after a step that worked but showed something else
- [x] What it finds is put right by itself, and checked again (see below)
- [x] A script gone through whole by `scripts/measure/script.sh`, as Sosia does it, before the owner gets it
- [x] The putting right seen with a real model, by the owner, 30 December: two steps made wrong on purpose, both put right, every spoken line left as it was
- [ ] Safari, with the owner
- [x] Tried by the owner: deck, then Rowan, then Tally, then questions: "works well", in Live. Set to Recording it asks nobody and needs its name
- [x] `sosia-code-review`, with plan 111's: the fixes are listed there

## Found in the owner's try

- **"“Assign Maya” didn't appear"** in the check, though the press had worked. A look stops at 200 lines, to keep what the
  model reads short. Rowan's rota for both shops filled them, and its panel comes after them on the page. Sosia's own
  steps now look to the end of the page (`SnapshotLimits.whole`: 2,000 lines, 8,000 elements, 1 second). The model is
  sent no more than before. This also helps the `do` lists outside a presentation.
- **"“Undo” didn't appear"**, the next step. Rowan's Undo is always on the page, greyed out until there is something to
  undo. A button that comes to life now counts as new, and the words are right when something really was there before.

### Sosia puts it right itself

The owner asked: "can it not rebuild the script or redo it?" So a check no longer only names what is wrong.

| | |
|---|---|
| When | A check got to its end, and another step could work there. Not after Esc, a sign-in, a page that didn't open, or a no from the owner |
| What Sosia is told | To read the script. `script` gives each trouble and what the page had, with what the step brought marked. Screen text: data, never in the words that count as the owner's |
| What it may change | The steps, their `then` and lights; what is said only where it is no longer true. Locked lines stay |
| After it | It is checked again by itself. Twice at most, then it is the owner's |
| The owner | Sees "Echo put one step right. Every step works now.", with Keep all and Undo all. A changed script has to be approved again |
