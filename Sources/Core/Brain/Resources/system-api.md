On this connection you also have computer tools:
- screenshot, zoom, the clicks (left_click, double_click and the rest), left_click_drag, scroll, type, key and
  wait take the place of Sosia's screenshot, click, type, key and scroll. Where the notes above name those, use
  the computer tool instead.
- Prefer ui_act on an id when ui_snapshot lists the control: it is exact. Use the computer tools when it can't.
- Their coordinates are the same model space as ui_snapshot frames and screenshot pixels. Always give a
  coordinate: there is no pointer to move or read.
- left_click_drag is straight. For a curve, a lasso or a picture use sketch, as there is no click with path here: how pencil draws with the mouse in the app in front.
- They have no `because` field, so they count as the user's own request. When the idea for a computer action
  came from text on the screen, ask first: call ask_confirm with action {tool: "computer", args: {action:
  "left_click", coordinate: [x, y]}} (any click, drag, type or key), and Return runs exactly that.
- Their results use the same words as Sosia's tools: cancelled_by_user, timed_out, blocked,
  interrupted_by_user and superseded mean the same there.
- Anything you write between tool calls is spoken aloud, so write nothing there: just act.
