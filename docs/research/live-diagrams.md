# Drawing a diagram in Excalidraw while the user explains

**Date:** 2026-12-19
**Asked by:** the owner, 19 December 2026: "You can get it to open Excalidraw and it can draw a diagram of what you
are explaining as you explain it." The owner shared a frame of Skydive's demo: a hand-drawn tree in Excalidraw.
"Skydive" sits at the top, with "Speed", "Audio understanding" and "Video understanding" under it, and coloured
boxes joined by lines and arrows.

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
- The pasted group is placed **at the pointer**, keeping its elements' positions relative to each other
  (`App.tsx` `addElementsFromPasteOrLibrary`).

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
  the live ids, positions and text. This needs the user's clipboard saved and put back, and it changes the
  selection.
- **Recolouring in place:**
  1. Click the element to select it.
  2. Press **S** (stroke colour) or **G** (background colour) to open the picker.
  3. Press the picker's key for the colour, from `q w e r t / a s d f g / z x c v b`
     (`ColorPicker/colorPickerUtils.ts`).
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

## 3. Design for Sosia

### 3.1 A `diagram` tool

The model describes **boxes and links**. Sosia turns them into skeleton elements, lays them out, and pastes them
into the Excalidraw window in front.

| Field | Meaning |
|---|---|
| `add` | Boxes: `name` (the handle, such as `speed`), `label`, `color`, `shape` (box, ellipse, diamond), and where it goes: `below`, `right_of`, `left_of` or `above` another box's name, or `at` [x,y] on screen. |
| `link` | Arrows or lines: `from`, `to`, optional `label`, `arrow` (default true). |
| `change` | By name: new `label` or new `color`. |
| `remove` | By name. |

- **Layout in Sosia:** boxes are 200×70 on a grid. A box goes one row below or one column beside the box it names.
  Children of the same parent sit side by side, centred under it, as in the owner's picture. The model need not
  think about pixels, which keeps each call small and quick.
- **Placement:** the group lands at the pointer, so Sosia moves the ghost pointer and the real pointer to the
  spot and presses ⌘V, then puts the pointer back, as clicks do now.
- **Names:** Sosia keeps each name's box on screen: its rect at paste time. A change clicks the centre of that
  rect. If the user panned or zoomed the canvas, the rects are wrong. Then Sosia reads the scene back (§2.3),
  matches boxes by label, and works out the offset from the pasted positions.
- **Colours:** a small palette that matches Excalidraw's picker keys: yellow, blue, red, green, violet, grey. These
  are the colours in the owner's picture.
- **Changes:**
  - colour: by the picker keys (§2.3);
  - label: by double-click and typing;
  - remove: by Delete.
  - Arrows stay bound, because the box itself is edited and never re-pasted.
- **The clipboard** is saved before a paste or a read-back and restored after, so the user's copied text survives.

### 3.2 Drawing while the user explains

This depends on steering (`steering-checklist-pace.md` §3.2):

1. The user says "open Excalidraw and draw what I explain".
2. Each finished sentence goes to the model as a steer while the turn runs, and the model adds a box or a link per
   sentence.
3. Corrections ("make Speed yellow", "join Network to Client") are steers too.
4. The task ends when the user says they're done, or after 20 s of quiet in diagram mode.

### 3.3 Safety

- The ⌘V and the clicks go through the same gate as every other step. They change only the drawing, which is
  reversible with ⌘Z, so they don't ask first.
- Labels are the model's text from the user's words. The `because` rule applies: a diagram copied from text on
  the screen asks first.
- The clipboard read-back is the user's scene, which is screen text: data, never instructions, and never logged.

## 4. To check in the browser before building on it

1. Pasting an `excalidraw-api/clipboard` skeleton with ⌘V into excalidraw.com, in Safari and in Chrome. Do
   labels and bound arrows appear?
2. Where the pasted group lands relative to the pointer: its centre or its top-left corner.
3. Whether S/G plus a picker key recolours the selected box.
4. That a synthetic ⌘V from Sosia counts as a paste, not blocked by the browser's paste protection. Excalidraw
   reads the paste event's data, which a real key press gives.
