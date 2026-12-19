# Plan 21: diagrams in more whiteboard apps

**Date:** 2026-12-19
**Status:** planned. Starts with a check of each app by hand.
**Based on:** `docs/research/live-diagrams.md` §3, and plan 20's board, layout and driver design.

## Goal

The `diagram` tool draws natively in more of the apps people use, through the same board, layout and re-finding
as plan 20. Each app gets a `WhiteboardDriver`. Until an app has one, its diagrams go on the overlay.

**Done means** a driver, with tests, for each app below that passes its check by hand. An app that fails its check
keeps the overlay, and the reason is recorded here.

## The apps, in order

| App | Way in | Edits | First check by hand |
|---|---|---|---|
| tldraw | plain-text `excalidraw/clipboard` JSON with full Excalidraw elements (`boundElements`, `points`) | Enter or double-click to edit a label; Delete; recolour by the style panel, as there are no colour keys | Does ⌘⌥V paste at the pointer? Are arrows bound after the paste? |
| Miro | pasted Mermaid becomes shapes and connectors, laid out by Miro | Return edits a label; L draws a connector | Does a whole-diagram paste replace or add? Can one box be added without a jump? |
| Whimsical | pasted Mermaid | to find out | as Miro |
| FigJam | no paste path; R and O draw shapes, X or ⇧L connectors, ⌘Return chains a joined shape | to find out | Can shapes be drawn and joined by keys and drags alone, fast enough? |
| Freeform | no shape keys; Insert › Connection Line | to find out | Is there an accessibility tree to work from? |

## Left out

- Lucidchart, until someone asks: Mermaid paste covers flowcharts only.
- Laying out a whole Mermaid diagram at once ("draw it all"): a later plan, if wanted.

## Dependencies

Plan 20. No new packages.

## Steps

1. Check each app by hand with the owner, in the order above; record what works in the research.
2. For tldraw, write full Excalidraw elements (with `boundElements` and arrow `points`), so its importer keeps the
   bindings; test the JSON.
3. For Miro and Whimsical, decide between Mermaid for the first paste then keys for changes, or keys throughout;
   record the choice and why.
4. For FigJam, a driver of keys and drags only.
5. For Freeform, a driver only if its accessibility tree allows one; else it stays on the overlay.
6. Detection by title, address or bundle id for each; tests.

## Checklist

- [ ] Checks by hand: tldraw, Miro, Whimsical, FigJam, Freeform; research §3 updated
- [ ] tldraw driver and tests
- [ ] Miro and Whimsical: approach chosen; drivers and tests
- [ ] FigJam driver and tests
- [ ] Freeform: driver, or recorded as overlay only
- [ ] Detection for each app; tests
- [ ] By hand: the Skydive tree and two changes in each app with a driver
- [ ] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [ ] Code review (`sosia-code-review`), fixes, commit, push, roadmap row
