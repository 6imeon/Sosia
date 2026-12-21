# Drawing a diagram while the user explains

**Date:** 2026-12-19, widened the same day.
**Asked by:** the owner, 19 December 2026: "You can get it to open Excalidraw and it can draw a diagram of what you
are explaining as you explain it." The owner shared a frame of Skydive's demo: a hand-drawn tree in Excalidraw.
"Skydive" sits at the top, with "Speed", "Audio understanding" and "Video understanding" under it, and coloured
boxes joined by lines and arrows. Later the same day: "Excalidraw was an example; it should be a capability, not
limited to Excalidraw."

So this is about **diagrams in general**: in whichever whiteboard app is in front, and on Sosia's own overlay when
there is none. Excalidraw (§2) is the first app; §3 covers the others.

## 1. What Skydive does

From write-ups of the launch video (ayautomate.com, kingy.ai) and a voice-commands guide (voiceos.com):

- It opened excalidraw.com and drew a diagram of how Skydive works **while the presenters kept talking**. The team
  said it can tell background talk from instructions meant for it.
- How it draws (tool shortcuts, pointer drags or pasting) is **not documented**.
- For corrections, one guide advises "name both ends of the arrow".
- This is separate from Skydive's own overlay drawings, which Sosia already has (plans 11 and 14).

## 2. How Excalidraw takes content from outside

Read from the source, github.com/excalidraw/excalidraw at master (commit 9743fa54, 19 December 2026). Paths are
under `packages/`. Not yet tested in a browser.

### 2.1 Paste

- `excalidraw/clipboard.ts` `parseClipboard` parses the **plain-text** value as JSON. If its `type` is
  `excalidraw/clipboard`, `excalidraw` or **`excalidraw-api/clipboard`**, the `elements` are pasted. The custom
  MIME type it writes on copy is not read on paste.
- So Sosia puts the JSON on the pasteboard as `public.utf8-plain-text` only. HTML on the pasteboard would be
  parsed first.
- `App.clipboard.ts` `pasteFromClipboard` ignores a paste unless focus is inside Excalidraw **and the last pointer
  position is over the canvas**. Sosia moves the pointer onto the canvas first.
- The pasted group is placed with **its centre at the pointer**, snapped to the grid when the grid is on, keeping
  its elements' positions relative to each other (`App.tsx` `addElementsFromPasteOrLibrary`,
  `duplicateAtSceneCoords`).

### 2.2 The skeleton format

With `type: "excalidraw-api/clipboard"`, elements go through `convertToExcalidrawElements`, Excalidraw's public
"element skeleton" API (`element/src/transform.ts`).

- **A labelled box:** `label: {text}` on a rectangle, ellipse or diamond creates bound text, measured and centred
  automatically.
- **A joined arrow:** `start: {id}` and `end: {id}` bind an arrow to two shapes. An arrow can carry a `label` too.
- **The look:** anything left out gets Excalidraw's defaults: hand-drawn roughness 1 and the Excalifont font. That
  is the look in the owner's picture.

```json
{"type": "excalidraw-api/clipboard", "elements": [
  {"type": "rectangle", "id": "speed", "x": 0, "y": 0, "width": 200, "height": 70,
   "backgroundColor": "#ffec99", "fillStyle": "solid", "label": {"text": "Speed"}},
  {"type": "rectangle", "id": "net", "x": 0, "y": 160, "width": 200, "height": 70,
   "backgroundColor": "#ffec99", "fillStyle": "solid", "label": {"text": "Network"}},
  {"type": "arrow", "x": 100, "y": 70, "width": 0, "height": 90, "start": {"id": "speed"}, "end": {"id": "net"}}
]}
```

### 2.3 Ids, reading back and editing

- **Ids are regenerated on every paste** (`duplicate.ts`, `transform.ts`). Bindings are remapped to the new ids, so
  labels and joined arrows survive. Sosia can't edit an element by the id it gave it.
- **Reading back:** ⌘A then ⌘C puts the whole scene on the pasteboard as the same JSON (`copyToClipboard`), with
  the live ids, positions and text. **It can't find a panned canvas:** the positions are scene coordinates, which
  don't change when the user pans, and the view's scroll and zoom aren't in it. So Sosia finds boxes again by
  reading their labels on screen instead (§4.4).
- **Recolouring in place:**
  1. Click the element to select it.
  2. Press **S** (stroke colour) or **G** (background colour) to open the picker. G works only when something is
     selected (`App.tsx`).
  3. Press the picker's key for the colour, from `q w e r t / a s d f g / z x c v b`
     (`ColorPicker/colorPickerUtils.ts`), in palette order: transparent, white, grey, black, bronze, cyan, blue,
     violet, grape, pink, green, teal, yellow, orange, red. The picker starts on the light shade (index 1).
- **Removing:** select it, then Delete.
- **Renaming a box:** double-click opens its text. Then ⌘A, type the new label, and Esc.

### 2.4 Mermaid

Plain text that starts with a Mermaid diagram type (`flowchart`, `graph`, …) is turned into a diagram on paste
(`excalidraw/mermaid.ts`).

- **Good:** the model writes a few lines, and the layout is automatic.
- **Bad:** each paste is a whole new diagram, so adding a box means replacing everything and the drawing jumps.
- **Use:** "draw the whole thing" in one go. Not for drawing live.

### 2.5 Existing tools

| Project | How | Drives excalidraw.com? |
|---|---|---|
| `excalidraw/excalidraw-mcp` (official) | the model sends skeleton elements with explicit coordinates and labels, streamed one by one; `delete` by ids | No: its own widget |
| `yctimlin/mcp_excalidraw` | its own local canvas over REST and WebSocket; `create_element`, `update_element`, `describe_scene` | No |

Both let the model give the coordinates, and the official one draws the background, then the shape, its label and
its arrows, so the diagram grows piece by piece.

## 3. Other whiteboards

Gathered on 19 December 2026 from each app's source where it is open (tldraw, draw.io), and from its help pages
otherwise. H, M and L are how sure the finding is.

| App | A way in that makes native shapes | Where a paste lands | Editing in place | Sure |
|---|---|---|---|---|
| Excalidraw | plain-text `excalidraw-api/clipboard` skeleton JSON (§2) | group centre at the pointer | G + picker key; double-click to type; Delete | H |
| tldraw | plain-text JSON with `type: "excalidraw/clipboard"` and **full** Excalidraw elements (`boundElements`, `points`) | re-centred on the view; ⌘⌥V pastes at the pointer | R rectangle, O ellipse, A arrow, no diamond key; Enter or double-click edits a label; no colour keys | H |
| draw.io (diagrams.net) | plain-text `<mxGraphModel>` or `<mxfile>` XML | top-left of the paste at the pointer (§3.1) | F2 edits a label; ⌘E edits the style; ⌘⌫ deletes with links | H |
| Miro | pasted Mermaid becomes native shapes and connectors, laid out | its own layout | S shapes, R rectangle, O oval, L connector, T text; Return edits | M |
| Whimsical | pasted Mermaid becomes editable shapes | its own layout | not checked | H for the paste |
| Lucidchart | Mermaid paste for flowcharts | its own layout | not checked | M |
| FigJam | no paste that gives native shapes | — | R, O, X or ⇧L elbow connector, L straight; ⌘Return chains a new joined shape | M |
| Freeform | none found; no shape keys; Insert › Connection Line | — | its accessibility tree is unknown | L |

What other agents do: the Excalidraw MCP servers (§2.5) draw in their own canvas, not in a running app. None of the
voice assistants we found draws in a running whiteboard app other than Skydive's Excalidraw demo.

**The pattern:** one model of the diagram (boxes, links, names), written out for each app as its own paste format,
then edited with each app's own keys. Where there is no app, Sosia draws on its overlay (§4.3).

### 3.1 draw.io in detail

Read from github.com/jgraph/drawio (branch `dev`, 19 December 2026). Paths are under `src/main/webapp/js/`.

- **Paste:** `EditorUi.pasteXml` takes plain text that is draw.io XML. With `Editor.pasteAtMousePointer` (on by
  default) and a mouse position over the canvas, the cells are moved so **the top-left of their bounding box is at
  the pointer**, snapped to the grid. The mouse position is the last `mousemove` or `mouseenter` on the canvas
  (`Diagramly-Editor.js`), so Sosia clicks there first.
- **Ids are new on paste:** pasted cells are clones, so an edge in a paste can join only cells in the same paste.
- **Labels:** with `html=1` a label is HTML, so Sosia escapes it as HTML, then as XML for the attribute.
- **Editing a label:** F2 starts editing the selected cell (`EditorUi.js`). Esc **keeps** the new words, because
  draw.io sets `mxCellEditor.escapeCancelsEditing = false` (`Graph.js`).
- **Recolouring:** ⌘E opens Edit Style (`Actions.js` `editStyle`), a text box with the cell's whole style; its
  Apply button answers to Ctrl+Return (`Dialogs.js` `TextareaDialog`). Sosia types the box's whole style with the
  new `fillColor`. Any other style the user gave that box by hand is lost.
- **Removing:** Delete leaves the box's links behind; Ctrl or ⌘ with Backspace is "delete all", which takes the
  links too (`EditorUi.js` key bindings).
- **Joining two boxes already drawn:** hovering a shape shows a blue arrow on each side (`HoverIcons`, shown after
  `updateDelay` 500 ms). Dragging one onto another shape joins them. The arrow sits just outside the shape: the
  graph's tolerance, a 2-point gap, then the arrow (`HoverIcons.repaint`). Sosia drags from 16 points out; this
  needs checking by hand.

## 4. Design for Sosia

### 4.1 A `diagram` tool

The model describes **boxes and links**. Sosia lays them out and draws them in the whiteboard app in front, or on
its overlay.

| Field | Meaning |
|---|---|
| `add` | Boxes: `name` (the handle, such as `speed`), `label`, `color`, `shape` (box, ellipse, diamond), and where it goes: `below`, `right_of`, `left_of` or `above` another box's name, or `at` [x,y] on screen. |
| `link` | Arrows: `from`, `to`, optional `label`. |
| `change` | By name: new `label` or new `color`. |
| `remove` | By name. |

- **Layout in Sosia:** boxes are 200×70 on a grid. A box goes one row below or one column beside the box it names.
  Children of the same parent sit side by side, centred under it, as in the owner's picture. The model need not
  think about pixels, which keeps each call small and quick.
- **Placement:** a paste lands at the pointer, so Sosia moves the ghost pointer and the real pointer to the
  spot and presses ⌘V, then puts the pointer back, as clicks do now.
- **Names:** Sosia keeps each name's box on screen: its rect when it was drawn. A change clicks the centre of that
  rect. Spacing assumes the canvas is at 100% zoom.
- **Colours:** none, white, grey, yellow, orange, red, pink, violet, blue, cyan, teal and green: the colours
  Excalidraw's picker has keys for, mapped to the nearest in each other app.
- **Changes** edit the box in place with the app's own keys (Excalidraw §2.3, draw.io §3.1), so its arrows stay
  joined: the box is never pasted again.
- **The clipboard** is saved before a paste and put back after, unless the user copied something in between, so
  the user's copied text survives.

### 4.2 One driver per app

The board (names, labels, colours, rects), the layout and finding boxes again are the same for every app. A
**driver** turns each edit (add, link, recolour, relabel, remove) into that app's gestures: clicks, drags, keys,
typing and pastes. Excalidraw and draw.io have drivers in plan 20; the others in §3 follow in plan 21, each after
a check by hand. A driver is chosen only by the app's bundle id, or by the host of a browser's address bar
(`excalidraw.com`, `app.diagrams.net`). Window titles and page text are left out: they are screen text, and a page
that names Excalidraw would otherwise make Sosia press draw.io's delete keys in it.

Each driver also says how far in from the canvas's edges boxes may go, clear of its toolbars and panels. draw.io's
shape library and format panel take about 230 and 260 points at the sides.

### 4.3 The overlay when no whiteboard is in front

With no driver for what is in front, the diagram is drawn on Sosia's overlay, as `draw` and `write` mark the
screen (plans 11 and 14):

- each box is a sketched outline (rectangle, ellipse or diamond) with its label in the middle, in the nearest pen
  colour (the overlay has no fills);
- each link is an arrow from the edge of one box to the other;
- every mark carries its box's or link's name (`diagram:speed`, `diagram:speed→video`), so a change takes away and
  draws again only what it touches;
- the marks are sticky, and `clear_marks` takes them away; a box whose marks are gone is gone from the diagram too;
- it isn't saved anywhere, and the assistant's own screen capture never sees it, so the model works from the list
  of boxes the tool returns.

### 4.4 Finding boxes again

If the user panned the canvas, the stored rects are wrong. Before a call that touches boxes already drawn, Sosia
reads the canvas with Vision text recognition and looks for each box's label, allowing small misreadings. Boxes it
finds move to where their labels are; the rest move by the same amount (the median). With nothing found, or without
Screen Recording, the rects stay as they were. (Since plan 39 every box is looked for on every call, and a drawing
that is plainly gone is forgotten: §6.3.)

A false match would send a click to the wrong box, so matching is strict:

- labels of three letters or fewer must be read exactly;
- a label is looked for only within 600 points of where the box was;
- an exact reading beats a close one, then the nearer of two wins.

Before a step starts, every point it will press must be inside the canvas, clear of the panels, with no other
window over it. Before each gesture the points are checked again; if the user moved a window or the canvas went
away, the step stops there.

### 4.5 Drawing while the user explains

This depends on steering (`steering-checklist-pace.md` §3.2):

1. The user says "open Excalidraw and draw what I explain".
2. Each finished sentence goes to the model as a steer while the turn runs, and the model adds a box or a link per
   sentence. (Since plan 39: one call for each thing described, with all its boxes and arrows; §6.3.)
3. Corrections ("make Speed yellow", "join Network to Client") are steers too.
4. The task ends when the user says they're done, or when the turn ends. (A 20-second quiet timer was considered
   and left out: steering already ends with the turn, and the next sentence starts a new one that adds to the same
   board.)

### 4.6 Safety

- In an app, the ⌘V and the clicks go through the same gate as every other step. They change only the drawing,
  which is reversible with ⌘Z, so they don't ask first. On the overlay nothing acts on an app, so there is no gate,
  as with `draw`.
- Labels are the model's text from the user's words. The `because` rule applies: a diagram copied from text on
  the screen asks first.
- Labels are checked as typed text is: never into a secure field, never a card number.
- A paste never goes over a password: if the clipboard is marked as concealed by a password manager, the paste is
  refused and the clipboard isn't read. Otherwise the user's clipboard is saved with every type in order and put
  back 500 ms after ⌘V, even if Stop comes in between.
- A step stopped part-way keeps what it drew: the board is saved after each finished edit, so a retry doesn't draw
  a box twice.
- The labels read back with Vision are screen text: data, never instructions, and never logged.
- The model's own plain clicks and drags on the drawing (moving a box, bending an arrow) read only the element's
  own label for risky words (plan 39's owner test). A browser names a canvas after the page around it, so those
  inherited words say nothing about the drawing. This holds only for a press at a point on the drawable part of
  the canvas, in the app's own window, and not on a control such as a menu item or a panel's button.

## 5. To check by hand

1. Excalidraw, in Safari and in Chrome: a skeleton paste gives labelled boxes and joined arrows; the group's centre
   lands at the pointer; Sosia's synthetic ⌘V counts as a paste.
2. Excalidraw: G then a picker key recolours the selected box; the arrow tool dragged from box to box binds to both.
3. Vision reads labels in Excalidraw's hand-drawn font well enough to find the boxes after a pan.
4. draw.io, on the web and in the desktop app: a pasted `mxGraphModel` gives boxes and joined edges, top-left at
   the pointer; F2, ⌘E with Ctrl+Return, and ⌘⌫ behave as §3.1 says; dragging from 16 points outside a box catches
   its blue arrow.
5. The overlay: a tree of five boxes is readable on a light and a dark screen.

## 6. A diagram that came apart, and Skydive drawing a piece at a time (20 December 2026)

### 6.1 What went wrong

The owner asked for a diagram of the US government in Excalidraw. The arrows ended on real boxes but started in
empty canvas, and their labels floated loose. Sosia then said drawing piece by piece wasn't working and offered to
draw it all in one go.

Sosia's action log for those eight minutes shows why:

| When | What the model did |
|---|---|
| 23:14 | One `diagram` call with the whole diagram: drawn cleanly in under a second |
| 23:15 | ⌘A then Delete with the `key` tool, to start again |
| 23:15 | `diagram` refused: the names were still on Sosia's board, so "already drawn" |
| 23:16 | Six drags with `click`, trying to fix it by hand |
| 23:17–23:22 | ⌘A and Delete three more times, each followed by small `diagram` calls; some refused |

⌘A and Delete emptied the canvas, but not Sosia's board, its memory of what it drew. Links to the boxes on the board
were dragged from where the deleted boxes used to be, so each arrow started on nothing and ended on a real box.
Finding boxes again by their labels (§4.4) only looked for the boxes a call named, and when it found none it kept
the board as it was.

It was slow too. The turn timings show 40 to 104 seconds a turn. Tools took 1 to 20 seconds of that; the rest was
the model, about 6 seconds for each round trip. One turn made 14 tool calls.

### 6.2 How Skydive draws

The owner shared four frames of Skydive drawing in excalidraw.com:

1. A text element, "Work together at the same time", placed and still selected: the text tool.
2. A yellow box "Model", just made and selected, with the colour panel open on the left: the rectangle tool, its
   colour picked from the panel.
3. "Model" and "Network" done, and a third box empty with a text cursor in it: the box is drawn first and its label
   typed into it.
4. "Client" labelled, and the line tool selected, drawing connectors from "Speed" down and across to the row below.

So Skydive draws **one piece at a time with Excalidraw's own tools**, as a person would, and it works because it
always knows where each piece is: it just put it there. Its connectors are lines placed between known points, not
arrows bound to boxes.

### 6.3 What Sosia does now (plan 39)

- **One call, drawn a piece at a time.** The model sends everything it knows in one call. In Excalidraw Sosia
  pastes each box on its own, centred where the layout put it, and drags each arrow with the arrow tool as soon as
  both its boxes are there. That is Skydive's look, with no model round trip between pieces. A paste centres on the
  pointer whatever the zoom, so every box is where Sosia put it and every arrow starts and ends inside its boxes.
- **The board is checked against the screen.** Before each call every box is looked for, not just those the call
  names. The drawing counts as gone when text was read but none of it is a label, anywhere on the canvas. Sosia
  then starts afresh and says so. An empty reading proves nothing, because labels too small to read give one too.
- **⌘A then Delete**, pressed by Sosia one straight after the other in the app it is drawing in, makes the next call
  count the drawing as gone, even on an empty reading, unless it reads a label.
- **`clear`** takes away only what Sosia drew (each arrow, then each box) and can come with the new diagram in the
  same call. It clicks only boxes whose labels were read just now; the rest are forgotten, not clicked, so a click
  never lands on the owner's own work where a box used to be. The model is told never to select all and delete.
- **Limits.** A pan of more than 600 points leaves the stored places as they were until the boxes come back in
  reach. Layout assumes 100% zoom (§4.1), so a large diagram may not fit the visible canvas: the call is refused
  with `no_room`.
- **Bigger calls:** up to 30 boxes and 40 arrows in one call, so a whole diagram fits.
- draw.io keeps one paste for new boxes: its own links inside a paste join for certain, and its hover arrows wait
  650 ms each.

### 6.4 The pointer is a window (owner test, 20 December 2026)

`CGWindowListCopyWindowInfo` lists the pointer as a window owned by the window server, in the layer
`CGWindowLevelForKey(.cursorWindow)`, about 28 × 40 points around the pointer and in front of every other window.
A check of "which app's window is on top here" must skip it. Otherwise any point the pointer rests on looks
covered, and drawing a piece at a time always puts the pointer where the next arrow starts.

### 6.5 Why the model only mended the arrows when told how (owner test, 21 December 2026)

The owner saw arrows that ran into the boxes and over the labels. Sosia said it couldn't fix them, until the
owner told it to select each arrow and shorten it. Then it dragged each end to its box's edge, and that worked.
Nothing in Sosia stopped it; three things steered it away:

| Cause | Where |
| --- | --- |
| The prompt described diagram as the way to change a drawing (add, link, change, remove), with "never redraw", and never said the whiteboard can be edited by hand like any app | `system.md`, the diagram line |
| The diagram result listed the boxes and links and nothing else. The screenshot came with it, but nothing asked the model to look | `whiteboardStep` |
| The prompt asks for as few steps as possible and silence when done, and the brain runs at low effort for speed, so it doesn't check its own work unasked | `system.md`, Settings → Effort |

The changes: the prompt says a step that went through can still be wrong, and the model then fixes the part it
made, once, by hand; that never covers a step that was blocked, fenced, stopped, declined or asked about. The
diagram line says the whiteboard can be edited by hand, and that an arrow's end moves by clicking the arrow first
and then dragging the end's handle (pressing an unselected arrow drags the whole arrow). The diagram result ends
with a line asking the model to check the screenshot, but only with Screen Recording on, as there is none without.

**The arrows themselves.** In Excalidraw's source (commit 9743fa54, `binding.ts` and `App.tsx`), an arrow
dragged from inside one shape to inside another "orbits" both: its ends sit on the outlines. An end becomes
"inside", kept where the pointer is, only with Alt held, or once the pointer has rested on a shape for
`BIND_MODE_TIMEOUT` (700 ms) during the drag. Sosia's drag takes about 250 ms. So the long arrows were more likely
straight links between distant boxes crossing other boxes than ends left at the centres. Starting each drag near
the box's edge was tried and dropped in review: Sosia knows each box's size only at 100% zoom, so at 50% the ends
would fall outside the boxes and not bind.

### 6.6 Research for websites (21 December 2026)

Research (plan 32) keys a guide by the app's bundle id or name, and the turn's note carries the guide for the app
in front. A website in a browser has the browser as its app, so a guide saved for "Excalidraw" never reached the
model while Excalidraw was open in Chrome. Now research takes a website by its address (`excalidraw.com`), keyed
by its host without "www.", and the turn's note looks for the host in the address bar of the latest look at the
app in front, using the same rule as the whiteboards: only fields outside the page count, so the page can't name
itself. The question still names no web address.
