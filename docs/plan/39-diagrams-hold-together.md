# Plan 39: diagrams that hold together

**Status:** done; review fixed. Owner check by hand at the end.

Research: `docs/research/live-diagrams.md` §6. Builds on plans 20 and 21.

**Done means:** in Excalidraw a diagram grows a piece at a time, each box and then its arrows, as Skydive draws, from
one call. Every arrow starts and ends on its boxes. Clearing the canvas never leaves Sosia drawing arrows to boxes
that are gone.

## Why

On 20 December 2026 the owner's diagram came apart: arrows started in empty canvas and ended on real boxes. The
model had cleared the canvas with ⌘A and Delete, which left Sosia's board, its memory of what it drew, full of
boxes that were gone. Links were dragged from where those boxes used to be. The turns took 40 to 104 seconds,
mostly in model round trips between many small calls (research §6.1).

Skydive draws one piece at a time with Excalidraw's own tools, and it works because it always knows where each
piece is (research §6.2).

## Design

### Drawing a piece at a time

- `WhiteboardDriver.drawsOneAtATime`: Excalidraw yes, draw.io no.
- `DiagramPlanner.apply(…, oneAtATime:)`: each new box is its own `add` edit. After each box, every link whose two
  boxes are now on the board follows as a `link` edit (`drawReadyLinks`). Each edit has its own checkpoint, so a run
  stopped part-way keeps what it drew.
- Excalidraw pastes a lone box centred at the pointer, so it lands where the layout put it whatever the zoom. The
  arrow tool's drag from centre to centre binds to both boxes.
- draw.io keeps one paste with its links. Links in a paste join for certain, and its hover arrows take 650 ms each.

### Keeping the board true

- Before each call in a whiteboard app, every box on the board is looked for on screen, not just those the call
  names. New boxes then go clear of where the others are now.
- `DiagramBoard.presence(in:afterClearKeys:)` gives `shown(names)`, `gone` or `unknown`. It is `gone` when text was
  read but none of it is a label anywhere on the canvas. An empty reading is `unknown`, because labels too small to
  read give one too. A gone board is `emptied()`, and the result starts "The diagram drawn before is no longer on
  screen, so Sosia starts a new one."
- `Whiteboards.clearsAll(_:then:)`: ⌘A then Delete or forward delete, pressed by Sosia one straight after the other
  in the app the board is for. The next call then counts the drawing as gone, even on an empty reading, unless it
  reads a label. Any step that isn't a key breaks the pair.
- Labels Sosia wrote before aren't counted as words from the screen, so starting again with the same labels
  doesn't make the gate ask.

### `clear`

- `diagram {clear: true}` takes away every box on the board, each with its arrows, before anything else in the call.
  It is the remove path for every name, so it takes only what Sosia drew and never selects all.
- It clicks only boxes whose labels were read just now (`keeping`). The rest are forgotten, not clicked, so a click
  never lands on the owner's own work where one of Sosia's boxes used to be.
- It goes alone or with `add` and `link`; with `change` or `remove` it is refused. On a drawing already gone it
  does nothing and says the diagram is empty.

### The model

- The tool says to give everything known in one call: what the user just described, or the whole diagram. Sosia
  draws it a piece at a time in seconds, and several calls in a row are slower. It says to use `clear` to start
  again, never select all and delete.
- `system.md` says the same.
- Limits: 30 boxes, 40 links, 20 changes or removes in one call (from 8, 12 and 8), so a whole diagram fits.

## Checklist

- [x] `drawsOneAtATime` on the drivers; `apply(oneAtATime:)` and `linkReady`, tested (order, checkpoints)
- [x] draw.io still one paste, tested
- [x] Every box looked for before a call; `presence`, `emptied`, `keeping`, tested; the "no longer on screen"
      words (host, by hand)
- [x] `clearsAll` tested; the host's last key, from `key` and key sequences, broken by any other step (by hand)
- [x] `clear` in the request and the planner, tested (only Sosia's boxes, never ⌘A; refused with change or remove)
- [x] Limits raised, tested; tool words and `system.md`
- [x] Research §6
- [x] Code review, fixes, checks, commit and push

## What changed from the plan, and why

| Planned | Built | Why |
|---|---|---|
| First idea: redraw the whole diagram in one paste on every call, as one Excalidraw group | A piece at a time | The owner showed Skydive drawing a piece at a time and wants that look. The real fault was the stale board, not drawing in pieces |
| Skydive's way: the rectangle tool, then typing the label | A paste for each box | A paste gives the label, colour and centre in one step, lands where it's put whatever the zoom, and is quicker |

## Hand tests (at the end)

1. In excalidraw.com: "draw a diagram of how the US government works". One call; the boxes go on one at a time,
   each followed by its arrows, all joined, in a few seconds.
2. Explain something a part at a time; each part comes from one call and joins the boxes already there.
3. Press ⌘A and Delete yourself, then ask for a new box linked to an old one. Sosia says the old diagram is no
   longer on screen and draws afresh; no arrow starts in empty canvas.
4. "Start again": Sosia uses `clear` with the new diagram, and anything of yours on the canvas stays.
5. Pan the canvas, then ask for a new box beside an old one: it goes beside it where it is now.
6. draw.io: a new part with links pastes in one go, as before.

## Code review — 2026-12-20, against 73a288c

### Fixes

- [x] [Correctness] An empty reading emptied the board (labels too small to read, a big pan), and `clear` then
      clicked nothing. Now `presence`: gone only when text was read and no label is anywhere on the canvas, or after
      Sosia's own ⌘A then Delete.
- [x] [Correctness] `clear` clicked every remembered box, so a click could land on the owner's own shape. It now
      clicks only boxes read on screen just now; the rest are forgotten.
- [x] [Correctness] `clear` was refused when a box was off the visible canvas, which pushed the model towards ⌘A.
      Boxes off screen aren't read, so they are forgotten rather than clicked.
- [x] [Correctness, Spec] ⌘A then Delete counted however far apart they were. Any other step now breaks the pair, and
      the pair no longer forgets the board on its own: it only makes an empty reading count as gone.
- [x] [Correctness, Spec] `clear` alone on an empty board failed with "nothing to draw". It now says the diagram is
      empty.
- [x] [Correctness] Starting again with the same labels made the gate ask, as they were on the screen. Labels Sosia
      wrote before don't count.
- [x] [Spec] `remove` had no limit of its own beyond the schema. Now 20, tested; the 40-link limit is tested too.
- [x] [Spec] The host comment said nothing readable keeps the board; reworded.
- [x] [Spec] SPEC §9 item 12 and the tool table, plan 20 and research §4.4 and §4.5 now point to plan 39.
- [x] [Spec] Research §6.3 records the 600-point pan and the 100% zoom limits.
- [x] [Standards] `existing(on:)` was no longer called; removed with its test lines.
- [x] [Standards] The two ends of `apply` meet; `linkReady` is now `drawReadyLinks`; one `note` instead of
      `forgot` and `fresh`.
- [x] [Standards] `clearsAll` compares with `Whiteboards.delete` and `forwardDelete`; the limit test uses the
      constants.

### Not fixing

- [Correctness] Checkpoints come after an edit's last gesture, so a Stop in the 150 ms after a paste, or while an
  arrow's label is typed, leaves that piece on the canvas but off the board. The next call finds it by its label
  when it can. The window is short, and splitting each driver's gestures would change every driver.
- [Correctness] An arrow's label is typed by double-clicking halfway along it. A box lying under the middle of a long
  arrow could take the click, but the new arrow is on top there, and the paste had the same geometry before.
  Watch for it in hand test 1.
- [Correctness] Refinding every box could put two boxes with nearly the same label on one line read. Strict matching
  (§4.4) makes it rare, and the gain, new boxes clear of where the others are now, is worth it.
- [Spec] The host glue (the "no longer on screen" words, the key pair) has no unit test. The logic it calls is
  tested, and the glue is in the hand tests.
- [Standards] The key steps tell the diagram code about ⌘A then Delete (Divergent Change). It is one small call with
  a comment; a general hook would be more code for one listener.
- [Standards] `emptied()` is a thin wrapper and `apply` has a flag: both read clearly as they are.

## After the owner's first test — 20 December 2026

The boxes went on one at a time, but three calls stopped at the first arrow with `moved:`, and the model offered to
undo everything. Arrows it then dragged by hand worked.

| What happened | Why | Fix |
| --- | --- | --- |
| Drawing stopped before an arrow | The window server lists the pointer as a window of its own, above every other, with no app. Each box is pasted at the pointer, so the pointer rests in the box the next arrow starts or ends in, and the "is this point still on the whiteboard" check saw the pointer's window there. A drag by hand is checked through accessibility instead, so it worked | `WindowOwner` skips windows in the pointer's layer. The filter is a pure function, tested |
| The model offered to undo it all | The error said only that drawing stopped | The error now lists what is on the board and says to call again with only what isn't listed |
| Every click and drag on the canvas asked to confirm | The click and drag rules ask when a risky word is in the labels at either end. A browser names a canvas after the page around it, not what is drawn, so a word there ("share", "tip") made moving a box wait for Return | A plain left click at a point, or a plain drag with both ends, on a whiteboard's drawing reads only the element's own label and identifier for risky words, not the names inherited from the page. The drawing is the drawable part of the canvas the latest look saw, in the app's own window there, and not a control (button, menu item, link). A reason from the screen, excluded apps and secrets work as before |

- [x] The pointer's window is not a window over the canvas (`thePointerIsNotAWindowOverTheCanvas`).
- [x] A stopped drawing says what landed and how to finish (`aStoppedDrawingSaysWhatLandedAndHowToFinish`).
- [x] Clicks and drags on a whiteboard's drawing go ahead; both ends must be on it
      (`clicksAndDragsOnAWhiteboardsDrawingGoAhead`).
- [x] Only the address bar names the whiteboard: a field on the page holding its address doesn't
      (`aFieldOnThePageIsNotTheAddressBar`).
- [ ] Hand test 1 again: the US government diagram, with its arrows, in one call.
- [ ] Hand test: ask Sosia to move a box and bend an arrow in Excalidraw; nothing asks to confirm.

### Code review of the canvas rule — 21 December 2026

#### Fixes

- [x] [Correctness] A click by id reads the element alone, not the control around it, so a button's label inside
      the drawing counted as the drawing. Only clicks at a point count now.
- [x] [Correctness] Any text field in the snapshot named the whiteboard, so a page field holding "excalidraw.com"
      made the page count. Only fields outside the page, as the address bar is, count now; this also tightens
      which app the diagram tool draws in.
- [x] [Correctness] A stale look (another tab at the same place) could let a plain text "Buy now" through. The
      element's own label is still read for risky words; only the page's inherited names are dropped.
- [x] [Correctness] ⌘-click and right-click could open a link or a menu. Only plain left clicks (one or two) and
      plain drags count.

#### Not fixing

- [Correctness] Excalidraw draws an element's link icon on the canvas, so a plain click on it opens the link
  without asking. It went through before this change too, as the canvas has no risky name. Sosia doesn't add
  links to boxes.
- [Correctness] draw.io's own menus may show as plain text over the canvas. Their risky items ("Publish",
  "Share", "Delete") are the item's own label, which is still read.

## After the owner's second test — 21 December 2026

The arrows ran into the boxes and over their labels. Sosia said it couldn't fix them, and did so at once when the
owner said how. Nothing stopped it; the prompt and the tool steered it away (research live-diagrams.md §6.5). The
owner also asked that Sosia research an app or website it doesn't know rather than guess, and say so (§6.6).

| Found | Change |
| --- | --- |
| The prompt offered only diagram to change a drawing, and never said the whiteboard can be edited by hand | The diagram line says the whiteboard is an app like any other: look at the screenshot, drag a box, or click an arrow and drag its end's handle |
| Nothing asked the model to check a step that went through | A new line under "How you act": a step that went through can still be wrong; fix the part you made, once, by hand. Never for a step blocked, fenced, stopped, declined or asked about |
| The diagram result never mentioned the screenshot | It ends with `checkTheDrawing`, only when Screen Recording is on |
| Research was for apps only, and a website's guide never reached the model | Research takes a website by its address; the turn's note finds its guide by the host in the address bar (`siteGuide`). The prompt says: don't guess, research, and tell the user you're looking it up |

- [x] Prompt: check a step's result and fix one part by hand, once; the whiteboard can be edited by hand.
- [x] The diagram result asks the model to check the screenshot, when there is one.
- [x] Research for websites (`aWebsiteIsResearchedByItsHost`, `aWebsitesGuideIsFoundByTheAddressBar`).
- [ ] Hand test: ask for the US government diagram. If an arrow crosses a label, Sosia fixes it unasked.
- [ ] Hand test: ask Sosia to do something in a website it doesn't know. It says it's looking it up, researches,
      and the next turn uses the guide.

### Review — 21 December 2026, against e710213

#### Fixes

- [x] [Correctness] "Never tell the user you can't" was absolute and could push the model round a blocked, fenced
      or asked step. It now covers only what the model made, once, and names the rules it never overrides.
- [x] [Correctness] Arrows begun near the edge assumed 100% zoom, so at 50% their ends fell outside the boxes. The
      change is dropped; centre to centre orbits the outlines (§6.5).
- [x] [Correctness] "Check the screenshot" was said without Screen Recording, when there is no screenshot. Now only
      with it.
- [x] [Correctness] Dragging an unselected arrow moves the whole arrow. The prompt and the result say to click the
      arrow first, then drag its end's handle.

#### Not fixing

- [Correctness] Overlapping boxes reversed an edge-to-edge arrow, and rounded corners could leave its end outside.
  Gone with the edge change.
- [Correctness] Without Screen Recording, a box moved by hand isn't found again, so a later arrow goes to its old
  place. It was so before; and without Screen Recording the model isn't asked to check or mend by hand.
