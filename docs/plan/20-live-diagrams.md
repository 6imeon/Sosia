# Plan 20: draw a diagram while the user explains

**Date:** 2026-12-19
**Status:** built and reviewed. The by-hand checks wait for the owner.
**Based on:** `docs/research/live-diagrams.md`; the owner's frame of Skydive's Excalidraw demo.

## Goal

"Draw what I explain." While the user talks, boxes, labels and arrows appear: in the whiteboard app in front when
Sosia knows it, else on Sosia's overlay. Each box can be changed on its own afterwards ("make Speed yellow", "join
Network to Client", "remove Video").

Excalidraw was the owner's example, not the limit: "it should be a capability, not limited to Excalidraw".

**Done means:**

- a `diagram` tool: add boxes by name, label, colour and shape, placed by Sosia beside another box or at a point;
  link boxes; change a box's label or colour; remove a box with its links;
- one board, layout and re-finding for every app, and a **driver** per app that turns each edit into that app's
  gestures;
- **Excalidraw:** boxes pasted as skeleton JSON at the pointer, so labels and joined arrows are Excalidraw's own
  (since plan 39, each box is pasted on its own and every arrow is dragged with the arrow tool);
- **draw.io:** boxes pasted as `mxGraphModel` XML, top-left at the pointer;
- **any other app:** the diagram drawn on the overlay with named, sticky marks;
- changes edit a box in place, so its links stay joined; on the overlay only the touched marks are drawn again;
- the user's clipboard is put back after every paste;
- a panned canvas is found again by reading the boxes' labels on screen;
- with steering (plan 17), each sentence the user says adds to the drawing while the task runs.

## Left out

- **tldraw, Miro, Whimsical, FigJam and Freeform:** plan 21, each after a check by hand (research §3).
- **Freehand drawing.**
- **Mermaid.** Possible later for "draw it all at once" (research §2.4).
- **Zoom.** Spacing assumes the canvas is at 100%.

## Gate (by hand, with the owner)

Research §5. Until these are checked, the drivers follow the apps' source, not a test in the app:

1. Excalidraw in Safari and Chrome: skeleton paste, the centre at the pointer, the synthetic ⌘V.
2. Excalidraw: G and a picker key; the arrow tool binding to both boxes.
3. Vision reading Excalifont labels after a pan.
4. draw.io on the web and in the desktop app: the paste and where it lands; F2, ⌘E with Ctrl+Return, ⌘⌫; the blue
   connection arrow 16 points out.
5. The overlay: a tree of five boxes is readable on light and dark screens.

## Dependencies

No new packages. Vision is an Apple framework. Plan 17 (steering) is what lets the drawing grow while the user
talks; the tool itself works without it, one request at a time.

## Steps

1. **`Pasteboard` and `PasteGuard`** (Hands): save the pasteboard, write the text, press ⌘V, wait, and put the
   user's contents back unless something else was copied meanwhile. Marked transient. A concealed (password)
   clipboard is refused.
2. **`Gesture`** (Hands): click, drag, keys, type, paste and pause, run in order through one `Hands.perform`, with
   the pointer brought home after. Every point is checked before its gesture; progress is reported as each one
   finishes.
3. **`DiagramBoard`**: boxes and links by name; `render` for the model; `refound` moves boxes to where their labels
   are seen.
4. **`DiagramLayout`**: 200×70 boxes, a 60-point gap; siblings added together spread and centred; siblings added
   one at a time go along the row in turn; nearest free slot; nothing off the canvas.
5. **`LabelSpotter`** and `ScreenCapture.readText` (Eyes): Vision text in a rect; fuzzy label matching across up to
   three lines.
6. **`DiagramRequest` and `DiagramPlanner`**: parse and check the call; `apply` turns it into edits and the board
   after, all or nothing; `plan` turns the edits into a driver's gestures.
7. **Drivers:** `WhiteboardDriver`, chosen by bundle id or address-bar host, each with its canvas insets;
   `ExcalidrawDriver`; `DrawioDriver`.
8. **`DiagramSketch`**: the overlay fallback. It compares the board before and after, then takes away and draws
   only the touched boxes and links. `Writing.Place.centred(in:)` puts a label in a box's middle.
9. **The tool in `SosiaToolHost`:** a known app goes through the gate as one step (`ActionKind.diagram`, labels
   checked as typed text); the overlay draws without the gate, as `draw` does; the boards are cleared on sleep.
10. **The prompt and the tool description**, app-neutral.
11. **Tests:** layout, spotting, board, request, planner, both drivers, the sketch, the paste guard, the gate, and
    the host's overlay path.

## What changed from the plan, and why

| Planned | Now | Why |
|---|---|---|
| Excalidraw only | A driver per app; Excalidraw and draw.io now, others in plan 21; the overlay for any other app | The owner: diagrams are a capability, not one app. |
| `not_excalidraw` when Excalidraw isn't in front | No error: the diagram goes on the overlay | Something useful happens in any app. |
| Re-find a panned canvas by reading the scene back with ⌘A ⌘C | Read the boxes' labels on screen with Vision | The read-back gives scene coordinates, which don't change on a pan (research §2.3). |
| Paste links to boxes already drawn, then read back their ids | Excalidraw: drag with the arrow tool; draw.io: drag from the blue connection arrow | Ids are new on every paste in both apps, so a pasted link can only join boxes in the same paste. |
| `ExcalidrawScene` parses a read-back | No read-back parsing | Not needed once re-finding uses Vision. |
| `link` takes `arrow: false` for plain lines | Links are always arrows | Kept the tool small; nothing asked for lines. |
| The group lands at the pointer | Excalidraw: the group's centre; draw.io: its top-left | Read from each app's source. |
| A recolour uses S or G | G (background) only | The owner's picture has filled boxes. |
| draw.io removes links one by one | ⌘⌫ removes a box with its links | Plain Delete leaves draw.io's links behind, and a dragged link is elbowed, so its middle can't be clicked reliably. |
| Driver chosen by title, page title or address | Bundle id or the address bar's host only | Review: page text could name a whiteboard and send draw.io's ⌘⌫ to another app (SPEC §11). |
| One margin for every canvas | Insets per driver | Review: draw.io's side panels sat inside the area boxes went in. |
| One board per app | One board per app and whiteboard | Review: a browser can show Excalidraw and then draw.io. |
| Children always centred under their parent | Centred when added together; one at a time, along the row in turn | Review: one per sentence, the old rule put them anywhere along the row. |
| `at` taken: no room | The nearest free place along that row | Review: boxes overlapped or failed. |
| Clipboard: text types, 300 ms, restored on cancel | Every type in order, 500 ms that Stop can't cut short, a concealed clipboard refused | Review: a slow paste read Sosia's text after the restore, and a copied password was read. |
| End after 20 s of quiet (research §4.5) | Ends with the turn | Steering already ends with the turn; a timer added state for no gain. |

## Checklist

- [x] `Pasteboard`, `PasteGuard`, transient marker; tests with a fake pasteboard
- [x] `Gesture` and `Hands.perform`
- [x] `DiagramBoard`, `render`, `refound`; tests
- [x] `DiagramLayout`; tests
- [x] `ScreenCapture.readText` (Vision) and `LabelSpotter`; tests
- [x] `DiagramRequest`, `DiagramPlanner.apply` and `plan`; tests
- [x] `WhiteboardDriver`, `Whiteboards.driver(for:)` by address-bar host or bundle id
- [x] `ExcalidrawDriver`: skeleton paste, arrow-tool links, G and picker keys, relabel, remove; tests
- [x] `DrawioDriver`: `mxGraphModel` paste, connection-arrow links, F2, Edit Style, ⌘⌫; tests
- [x] `DiagramSketch` on the overlay, named sticky marks, only touched marks redrawn; `Writing.Place.centred`; tests
- [x] `diagram` in `SosiaToolHost`: gate for apps (`ActionKind.diagram`), overlay without; boards cleared on sleep;
      host test of the overlay path
- [x] `RiskRules`: diagram labels checked as typing is; a screen-sourced diagram asks first; tests
- [x] Prompt and tool description, app-neutral
- [x] Research updated: other apps, draw.io from source, the overlay, re-finding by Vision
- [x] SPEC §7.4 and §9 updated
- [x] Plan 21 written for the other whiteboards
- [ ] By hand: the gate above, then the Skydive tree drawn by talking, then two changes, in Excalidraw, draw.io and
      on the overlay
- [x] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit, push, roadmap row

## Code review — 19 December 2026, against 0db38fb

### Fixes

- [x] [Correctness] Detection matched any text in any field, so a page naming Excalidraw sent draw.io's ⌘⌫ and
  Ctrl+Return there without asking (`Whiteboard.swift`) — only the bundle id or the address bar's host counts.
- [x] [Correctness] Only the first point of a step was checked for another window over it (`SosiaToolHost`) —
  every point is checked before the step, and again before each gesture (`Hands.perform(lands:)`); off the canvas
  or covered, it stops.
- [x] [Correctness] A step stopped part-way left the board as it was, so a retry drew boxes twice — the plan
  keeps the board after each edit, and the host saves it as each gesture finishes.
- [x] [Correctness] The clipboard was put back after 300 ms, early on Stop, and a concealed password was read
  (`Pasteboard.swift`) — 500 ms that Stop can't cut short, every type kept in order, a concealed clipboard refused
  unread; tests.
- [x] [Correctness] Short labels matched other text and matches could be anywhere on screen (`LabelSpotter`) —
  three letters or fewer must match exactly, 600 points at most from where the box was, the closest reading wins;
  tests.
- [x] [Correctness/Spec] draw.io's side panels were inside the area boxes went in — `CanvasInsets` per driver.
- [x] [Correctness] A child listed before its parent gave a misleading no-room — new boxes are ordered parents
  first; a loop is refused; tests.
- [x] [Correctness] `at` could overlap a box; a link repeated in one call gave draw.io duplicate ids; overlay
  links the user cleared stayed on the board — nearest free place; repeated or existing links refused
  (`already joined`); `DiagramSketch.stillShown` drops cleared links too; tests.
- [x] [Spec] The board was per pid only — per pid and whiteboard (`DiagramBoard.surface`).
- [x] [Spec] Children added one per sentence weren't ordered — they go along the row in turn; test.
- [x] [Spec] The 20 s quiet end (research §4.5) was neither built nor recorded — dropped and recorded above.
- [x] [Standards] `ToolSchemas.swift` header over 120 characters — wrapped; the label schema is one constant.
- [x] [Standards] Untested pure functions — tests for `host(of:)`, `window(in:)`, `canvas`, `drawable`,
  `existing`, `onScreen`, `labels`, the layout's `at` and `anywhere`, `Gesture.points`, checkpoints.
- [x] [Standards] Duplication: bounds, ids, midpoints, `SeenLine` and `SeenText`, the not-found message, enum
  choices — one each (`[DiagramBox].bounds`, `Whiteboards.elementID`, `halfway`, `SeenText`, `Refused.notFound`,
  `ToolArgs.choice(_:of:)`).
- [x] [Standards] Dead code: `DiagramBoard.frames`, `DiagramRequest.init(adds:…)` — removed.
- [x] [Standards] Names: `opening` → `openDelay`, `place` → `whereDrawn`, `Plan.first` → `aim`; the host's two
  `diagram` and `sketch` overloads → `whiteboardStep` and `drawOnOverlay`; pruning moved into `DiagramSketch`.

### Not fixing

- **The clipboard is read on the main actor.** `NSPasteboard` belongs there; promised data is rare and only slows
  that one paste.
- **The pointer isn't sent home after Stop or a failure.** On Stop the user's hand is on the mouse; moving it away
  from them would be worse.
- **The host test runs only without Accessibility.** With it trusted, the test would drive the real front app; it
  would need the AX layer injected, which no other host test has.
- **`removeLink` returns nothing in draw.io.** The protocol says so: ⌘⌫ takes a box's links with it.
- **pid 0 for the overlay's board, a `BoxName` type, the layout's parameter groups.** Small, local, and clear as
  they are.
- **Hands and ScreenCapture members made internal.** Internal to their module, used by the new files beside them.
- **Per-app switches (colours, styles).** They are tables, one per app, by design.
- **The overlay diagram waits for the turn to be confirmed.** The same tool acts in apps, so it waits like them.
- **`Place.anywhere` and rounded boxes.** Small, and the owner's picture has rounded boxes.
- **The per-key confirm rules are skipped for `diagram`.** The keys are pressed only on a strictly detected
  whiteboard, at points checked before each gesture, and every edit is undone with ⌘Z.
