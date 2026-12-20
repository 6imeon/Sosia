# Foreground first: background tasks that switch apps

**Date:** 2026-12-20
**Asked by the owner:** with a task running in the background (the Claude app) and another job given in front,
Sosia "really quickly switches back to Claude every so often, which is highly annoying". Also: the Dock stayed
hidden.

## What happens now (plan 30)

| Step | What it does |
|---|---|
| Watcher | Wakes the task each time its app's window stops changing for 2 s. The Claude app changes all the time while it writes a reply, so the task wakes often. |
| A wake | One turn: "Look, then act, or report waiting again." |
| `ui_snapshot` | Reads the app's accessibility tree, in front or not. No switch. |
| `screenshot` | Takes the hands, brings the task's app forward, captures the display, puts the owner's app back. A switch and a switch back for a look. |
| Acting steps | Take the hands and switch, as above. |
| When a task may take the hands | The owner has used nothing for 4 s, and the conductor isn't hearing, working, speaking or waiting. |

So while the owner watches Sosia work in front, a task's look flashes its app forward and back. Between two of
the conductor's turns, a task acts the moment the owner has been still for 4 s, which they usually are while
they talk or read. A second task working in the front app doesn't hold a task in another app back at all.

## Looking without switching

ScreenCaptureKit can capture one app's windows, in place on the display, whatever covers them:
`SCContentFilter(display:including:[app], exceptingWindows: [])`. Tried on this Mac with Finder covered by
another app: the picture showed Finder's window whole, at its place on a display-sized image, with the rest left
out. The image has the display's size, so its pixels map to the screen exactly as a full screenshot's do, and a
click by position aimed from it lands in the same place once the app is brought forward for the step.

A minimised window, or one on another Space, isn't in the picture. The task then sees nothing of it and can
bring it forward for a step, as before.

## Who is "in front"

| Who | Is in front when |
|---|---|
| The conductor | Its turn is under way (the phase is hearing, working, speaking or waiting), and for a short while after: the owner has just seen what it did and often speaks again. 10 s is a few seconds past the 4 s idle rule. |
| A task | Its turn runs and its app is the app in front: it works where the owner looks, without switching. |

A task's step that would bring another app forward waits until nobody is in front. A task whose app is already in
front needs no switch, so it keeps plan 30's rule.

## The Dock

The Dock's auto-hide setting was on. Sosia has no shell (the CLI's own tools are off), and its action logs
show no ⌥⌘D, the system shortcut that turns auto-hide on and off. Sosia's edge light is a click-through panel the
size of the screen, above the Dock, while Sosia is awake. The owner checked by hand: the Dock now shows with Sosia
awake and asleep. Not a Sosia problem; nothing to change.
