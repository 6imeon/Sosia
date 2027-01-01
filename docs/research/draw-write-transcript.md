# Research: drawing and writing on screen, the transcript, and Stop as an icon

**Date:** 2026-12-18
**Asked for by the owner:**

- Sosia should draw on the screen as Skydive does, and write text on it when that helps.
- The transcript should be off by default. Saying "can you show the transcription" opens a separate box beside
  or below the island with everything said.
- Stop doesn't fit inside its button: use a stop icon instead of words.

## Summary

- **Drawing.** Add two tools beside `point` and `highlight`. `draw` makes arrows, circles, underlines, ticks,
  crosses and free lines. `write` puts short text on the screen. Both draw on the existing click-through stage,
  so nothing new can take a click or appear in a screenshot. Strokes draw themselves on with Core Animation's
  `strokeEnd`, which runs in the render server with no work per frame. Each stroke has a light halo under it so
  it reads on any background. `clear_marks` clears everything.
- **Transcript.** The island stops showing what is said; it keeps notices such as permission reasons. A new
  panel under the island lists the conversation: your lines and Sosia's, newest at the bottom. It is hidden by
  default. The model opens and closes it with a `transcript` tool, so "show me the transcription" works however
  it is phrased. It can also be switched from the menu or in Settings. The setting is saved, and the lines are
  kept in memory only.
- **Stop.** A 32 pt round button like Mute, filled with ink, with a `stop.fill` glyph. Its accessibility label
  stays "Stop", with the hint "Esc twice" and a tooltip saying the same. The narrow island gets about 50 pt
  narrower.

## 1. What Skydive does

OpenAI's help page says Skydive "can show text, add annotations, and draw directly on your screen".
Engadget's launch story says it talks "using text, drawings and annotations that can appear overlaid on top of
your computer screen", for example when teaching Photoshop. Community clips show:

- arrows pointing at a tool;
- a box that changed colour when the user asked;
- a circle where it clicked;
- ○ and × marks for success and failure;
- labels and scores written over a live image.

No public page gives the style, animation, lifetime or colours. So the look below is ours, built from the Edge
look's colours and timings. SPEC §14: take behaviours, not looks.

## 2. What we have

| Part | Where | Notes |
|---|---|---|
| `point`, `highlight`, `clear_marks` | `ToolSchemas.swift`, `SosiaToolHost.swift` | Read-only: they run before the turn is confirmed (early start). |
| Marks | `Overlay/Views/Drawings.swift` | `Mark` (pointer or box) in AppKit global coordinates, split per screen, drawn as `CALayer`s, faded in over 200 ms, gone after 8 s unless sticky. |
| Stage | `StageView` in a click-through `OverlayPanel` | Never takes clicks. `sharingType = .none`, and Eyes' capture filter leaves out Sosia's whole app. |
| Island words | `Conversation.Update.caption`, `IslandView.captionText` | Your words and Sosia's, two lines, cleared after 800 ms and 1,100 ms. |
| Recap | `Talk/Transcript.swift` | A 4,000-character memory of the conversation for a restarted brain. Not shown to anyone. |

## 3. Drawing natively

- **One `CAShapeLayer` per stroke**, with `lineCap` and `lineJoin` round. Drawing on is a `strokeEnd` animation
  from 0 to 1. The strokes of one drawing run one after another, using `beginTime`. Core Animation runs this in
  the render server, so the frame clock does nothing for it. This is the same reason the ghost pointer uses
  layer animations (edge-look.md §8).
- **Pace.** Each stroke takes `clamp(0.16 s, 0.6 s, length / 1,400 pt/s)` with the ease-out curve, so a circle
  draws in about half a second and a tick in under a fifth.
- **Contrast.** Under each stroke sits a halo: the same path 3 pt wider, white in day and near-black at night, at
  85 %. A soft glow in the ink's own colour sits under the line as a shadow (the theme's glow colour suits only blue). The stroke is 4 pt.
- **Reduce Motion.** The drawing appears at once and fades in over 200 ms, like the other marks.
- **A hand-drawn feel, kept small.** Circles start at about 200° and run 380°, so the ends overlap as a pen's
  would. Their radius drifts by ±3 % along the way. Arrows bend gently, by a quadratic curve lifted 10 % of
  their length. The drift comes from the mark's serial, so a redraw draws the same thing.

### 3.1 Shapes and their geometry

All in AppKit global points, as `Mark` already is. Pure functions, so they are tested without a display.

| Shape | Needs | Strokes |
|---|---|---|
| `arrow` | A head (an element, a rect, or a point `x`,`y`) and, optionally, a tail (`from`). Without a tail, the arrow comes from 110 pt left and 90 pt up of the head (about 140 pt away). If that is off the screen, it comes from the other side. | A curved shaft ending at the head, then two 16 pt barbs at ±28°. |
| `circle` | A target rect | An ellipse 10 pt outside the rect, 380°, with drift. |
| `underline` | A target rect | A slightly curved line 4 pt under the rect, from its left to its right edge. |
| `tick` | A target rect, or a point | Two strokes, short then long, sized to the target (20–48 pt). |
| `cross` | A target rect, or a point | Two crossing strokes, sized the same way. |
| `line` | 2 to 50 points | One stroke through the points, smoothed with Catmull–Rom. |

### 3.2 Colours

The model may name a colour: `blue` (the default, the orb's body), `red`, `orange`, `yellow`, `green`,
`purple`, `white` or `black`. Apart from blue, these are macOS's system colours in their dark-mode values,
which are bright enough on light and dark backgrounds. Skydive changed a box's colour on request. ○ and × marks
want green and red, and the prompt says to pair colour with shape (a tick or a cross), never colour alone.

## 4. Writing text

- **Placement.** At a model-space point (the text's top-left corner), or next to an element. Next to an element
  means 8 pt under it, left-aligned, or above it if there is no room below.
- **Look.** SF Pro Rounded semibold in the chosen colour, with the same halo as strokes, drawn by a
  `CATextLayer` with a halo-coloured shadow of radius 3. It is plain text, so it reads like a note on the
  screen, not a window. Sizes: small 15, medium 20 (default), large 28 pt. Text wraps at 360 pt and is at most
  200 characters.
- **Why not a handwriting font.** Marker Felt and Noteworthy ship with macOS but read poorly at small sizes and
  look playful next to the island. Rounded system type matches the island and stays legible.
- **Lifetime.** Marks fade after 8 s. Written text needs reading time, so it stays 15 s. `sticky` keeps any of
  them until `clear_marks` or sleep.

## 5. The tools

| Tool | Arguments | Notes |
|---|---|---|
| `draw` | `shape`, `id`, `rect` or `x`,`y` (the target), `from` (arrow), `points` (line), `display`, `color`, `label`, `sticky` | `label` writes text at an arrow's tail, by a line (plan 122), or under other shapes. |
| `write` | `text`, `x`,`y` or `id`, `display`, `color`, `size`, `sticky` | Up to 200 characters. |
| `transcript` | `show` (true or false) | Opens or closes the transcript box and saves the choice. |

All three only change Sosia's own overlay, so they join `point`, `highlight` and `clear_marks` as read-only
tools. They may run before the turn is confirmed, never wait on the confirm gate, and never need a `because`
field. The step label is "Showing you", or "Opening the transcript" and "Closing the transcript".

Safety (SPEC §11):

- Nothing here sends input to any app. Nothing can take a click: the stage is click-through and the transcript
  panel ignores the mouse.
- The overlay stays invisible to capture. The new panel is an `OverlayPanel`, and Eyes leaves out Sosia's whole
  app anyway.
- Text on screen stays data. A note the model writes may quote the screen, but writing it acts on nothing.
- The prompt adds: never write passwords, codes or card details on the screen.

## 6. The transcript

- **Off by default.** `SosiaSettings.transcript = false`, decoded with a default so older settings keep working.
- **The island.** It no longer shows what was said. Notices stay there, because they are seen and not spoken: a
  permission's reason, "Getting ready to listen…", a usage warning. The user's next words still clear a notice,
  as they did before.
- **Turning it on and off.** The model's `transcript` tool, so "can you show the transcription", "show me what
  you heard" and "hide that" all work. Because the tool is read-only, the box opens while the reply is still
  being thought about. It is also a menu item ("Show Transcript" with a tick) and a switch in Settings. All
  three save the same setting.
- **Why not match the phrase locally.** A fixed phrase list misses natural phrasing, and catches the words when
  they are part of a real request, such as "show the transcription of this video". The model costs one turn and
  understands both.
- **The panel.** Under the island, centred on it and 8 pt below, 420 pt wide. It grows with its lines up to
  280 pt, then the oldest lines scroll off the top. It uses the island's glass and type: "You" lines in 62 %
  ink, as the island's prefix was, and Sosia's in full ink. The words still being heard are 50 % ink. It ignores
  the mouse and follows the island when the ask row opens. A confirm card with no target sits under it, not
  over it.
- **The lines.** Each line has an id, so the box updates in place:
  - your words as they are heard, then final when the turn ends;
  - Sosia's reply growing as it is spoken.

  Speech that comes to nothing (a cough) removes its line. The overlay keeps the last 200 lines in memory for
  the app's life. They are never logged and never written to disk, which matches `Transcript`'s rule.
- **While asleep.** The panel hides with the island and comes back on wake if the setting is on.

## 7. Stop as an icon

- The mockup's pill ("Stop" and "esc esc") is too wide for its 32 pt height in some fonts and sizes. The owner
  saw the text spill out.
- It becomes a 32 pt circle like Mute: filled with ink, with `stop.fill` at 12 pt in the window colour. Its
  accessibility label stays "Stop", with the hint "Esc twice". A `.help` tooltip says "Stop (Esc twice)".
- `IslandMetrics.stopWidth` becomes the button size, so the narrow island's sums still hold.
- edge-look.md §1.3 describes the pill. The plan notes the owner's change.

## Sources

- [OpenAI: Skydive (ChatGPT help)](https://learn.chatgpt.com/docs/features/skydive)
- [Engadget: ChatGPT can now use your computer while you tell it what to do](https://www.engadget.com/2345641/chatgpt-can-now-use-your-computer-while-you-tell-it-what-to-do/)
- [awesome-skydive (community collection)](https://github.com/cnych/awesome-skydive)
- [Apple: CAShapeLayer `strokeEnd`](https://developer.apple.com/documentation/quartzcore/cashapelayer/strokeend)
