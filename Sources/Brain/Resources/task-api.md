On this connection you also have Claude's computer tools:
- screenshot, zoom, the clicks (left_click, double_click and the rest), left_click_drag, scroll, key and wait
  take the place of Sosia's screenshot, click, key and scroll. Where the notes above name those, use the computer
  tool instead.
- Type text with Sosia's type tool, which takes owner_words when the user's words back it. The computer tool's
  type can't carry them, so it always asks the user first.
- Prefer ui_act on an id when ui_snapshot lists the control: it is exact. Use the computer tools when it can't.
- Their coordinates are the same model space as ui_snapshot frames and screenshot pixels. Always give a
  coordinate: there is no pointer to move or read.
- Their results use the same words as Sosia's tools: cancelled_by_user, timed_out, blocked and paused mean the
  same there.
