# Plan 20: draw a diagram in Excalidraw while the user explains

**Date:** 2026-12-19
**Status:** planned.
**Based on:** `docs/research/live-diagrams.md`; the owner's frame of Skydive's Excalidraw demo.

## Goal

"Open Excalidraw and draw what I explain." While the user talks, boxes, labels and arrows appear in excalidraw.com,
in its hand-drawn look. Each box can be changed on its own afterwards ("make Speed yellow", "join Network to
Client", "remove Video").

**Done means:**

- a `diagram` tool: add boxes by name, label, colour and shape, placed by Sosia relative to another box, or at a
  point; link boxes; change a box's label or colour; remove a box;
- boxes are pasted as Excalidraw skeleton JSON at the pointer, so labels and joined arrows are Excalidraw's own;
- changes edit the box in place (picker keys, typing, Delete), so its arrows stay joined;
- the user's clipboard is put back after every paste or read-back;
- a panned or zoomed canvas is found again by reading the scene back;
- with steering (plan 17), each sentence the user says adds to the drawing while the task runs.

## Left out

- **Other whiteboards** (tldraw, Miro, FigJam). The tool is shaped so another backend could follow.
- **Freehand drawing in Excalidraw.**
- **Mermaid.** Possible later for "draw it all at once" (research §2.4).

## Browser gate (first)

Research §4, by hand with the owner:

1. Does a skeleton paste work in Safari and in Chrome?
2. Where does the group land relative to the pointer?
3. Do the picker keys recolour a box?
4. Does Sosia's synthetic ⌘V count as a paste?

Record the answers in the research. If skeleton paste fails, fall back to `excalidraw/clipboard` with full
elements, and say why here.

## Dependencies

Plan 17 (steering) for drawing while the user talks. The tool itself works without it, one request at a time.

## Steps

1. **`DiagramLayout`** (pure):
   - boxes 200×70, a 60-point gap;
   - placement by `below`, `above`, `right_of`, `left_of` a named box, or `at`;
   - siblings under one parent spread and centred;
   - returns each box's rect in screen space and the arrows' end points.
2. **`ExcalidrawScene`** (pure):
   - builds the `excalidraw-api/clipboard` JSON for new boxes and links;
   - the colour map to Excalidraw's palette and its picker keys;
   - parses a read-back (`excalidraw/clipboard` JSON) into labels and positions.
3. **`DiagramBoard`** (the state):
   - name → rect, label, colour; the canvas offset;
   - kept while the Excalidraw window is the one drawn in;
   - cleared on sleep.
4. **The `diagram` tool in `SosiaToolHost`:**
   - check that Excalidraw is in front (a browser window titled Excalidraw, or an excalidraw.com address in the
     snapshot), else answer `not_excalidraw`;
   - add: save the clipboard, write the JSON as plain text, move the pointer to the group's spot, ⌘V, restore the
     clipboard;
   - link: paste arrows whose ends are bound to boxes, read back to learn the live ids;
   - change colour: click the centre, S or G, the picker key, Esc;
   - change label: double-click, ⌘A, type, Esc;
   - remove: click, Delete;
   - every step goes through the gate as a `because` step;
   - returns the board's names and a settled frame (plan 16).
5. **Re-finding the canvas:** if a click lands on nothing that was expected (the frame differs), read the scene
   back with ⌘A ⌘C, match boxes by label, and work out the offset. Then deselect with Esc.
6. **The prompt:**
   - in Excalidraw, use `diagram`, not `draw`; one or two boxes per sentence the user says; names are short and
     lower case;
   - changes by name; never clear and redraw.
7. **Tests:**
   - layout: siblings, the four directions, a collision moved aside;
   - skeleton JSON shape, labels, bindings, colours;
   - read-back parsing;
   - clipboard saved and restored around a paste (with a fake pasteboard);
   - `not_excalidraw`;
   - a change to a missing name changes nothing.
8. **By hand:** the owner's Skydive tree. "Draw Skydive at the top with Speed, Audio understanding and Video
   understanding under it", then add boxes by talking, then "make Speed yellow" and "remove Video understanding".

## Checklist

- [ ] Browser gate: paste, landing point, picker keys, synthetic ⌘V; research §4 updated
- [ ] `DiagramLayout` with tests
- [ ] `ExcalidrawScene`: skeleton JSON, colours and picker keys, read-back parsing; tests
- [ ] `DiagramBoard` state, cleared on sleep
- [ ] `diagram` tool: add, link, change colour, change label, remove; clipboard saved and restored; gate on every
      step; `not_excalidraw`; tests
- [ ] Re-finding a panned canvas by read-back
- [ ] Prompt: `diagram` in Excalidraw, small additions per sentence, change by name
- [ ] By hand: the Skydive tree drawn by talking, then two changes
- [ ] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [ ] Code review (`sosia-code-review`), fixes, commit, push, roadmap row
