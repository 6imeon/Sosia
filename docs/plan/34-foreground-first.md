# Plan 34: Foreground first

**Date:** 2026-12-20
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/foreground-first.md`. From the owner: a background task "really quickly switches back
to Claude every so often" while another job runs in front.

## Goal

A background task never breaks up what the owner is watching. It looks at its app without bringing it forward,
and it switches apps only when nobody is working in front.

**Done means:**

- a task's `screenshot`, and the picture a task's `ui_snapshot` adds when the tree is thin, show only the task's
  app's windows, in place, without the hands and without bringing the app forward;
- the picture's caption says only that app is in it, and that the app may be behind others on the real screen;
- a task's step that brings its app forward waits while the conductor's turn is under way, for 10 s after it ends,
  and while another task's turn runs in the app in front, and for 10 s after it ends;
- a task whose app is already in front keeps plan 30's rule: owner idle 4 s, no turn of the conductor's under way.

## Left out

| What | Why |
|---|---|
| Acting in a window without bringing it forward | Clicks and keys by position go to the app on top. Plan 30's owner choice: wait until idle. |
| A setting for the 10 s | Not asked for. One number in `Foreground.conductorQuiet`, easy to change after the owner's check. |
| The Dock | The owner's check showed it working with Sosia awake and asleep (research, The Dock). |

## Design

| Part | Where | What it does |
|---|---|---|
| `Foreground` | SosiaApp/Jobs | The conductor's busy flag, when its last turn ended, and the tasks whose turns run, with their apps. `mayBringForward(job, over: front)` says whether a task may switch. Replaces `ConductorBusy`. |
| `Foreground.TaskApp` | SosiaApp/Jobs | A task's app by bundle id, else by name. `SosiaToolHost.isOwnApp` uses it too. |
| `HandsSharing.foreground` | SosiaApp/Tools | The hands lock's `ready` check for a task: owner idle and no conductor turn, and, when the step brings the task's app forward, `mayBringForward`. |
| `JobSession` | SosiaApp/Jobs | Tells `Foreground` when each of its turns starts and ends. A research session has no app, so it doesn't. |
| `ScreenCapture.capture(display:region:only:)` | Eyes | With `only`, a one-off capture of just that app's windows on the display. Never Sosia, never an excluded app. |
| `ScreenFrame.onlyApp` | Eyes | Adds to the caption: only that app's windows, where they are; others are left out. |
| A task's looks | SosiaApp/Tools | `screenshot` runs without the hands, like `ui_snapshot`. A task's frames outside a step are of its app only; after a step its app is in front, so the stream's frame is used. |

## Checklist

- [x] `Foreground` with the conductor's turn, the quiet after it, and tasks' turns in the front app
- [x] The hands lock's ready check uses it for a step that brings a task's app forward
- [x] `JobSession` marks its turns; research sessions don't
- [x] One-app capture in `ScreenCapture`, never Sosia or an excluded app
- [x] A task's `screenshot` and thin-look frames are of its app only, without the hands
- [x] The caption says what is left out
- [x] Tests: the foreground rules, a switch waiting after the conductor and for a task in front, a task's look
      without the hands, the caption
- [x] SPEC's background-task bullet updated
- [x] Format, lint, test twice, build the app
- [ ] Owner check by hand: a Claude app task in the background and a job in front; the Claude app no longer flashes
      forward while Sosia works in front

## What changed from the plan, and why

| Change | Why |
|---|---|
| The 10 s quiet follows a front task's turn too, not only the conductor's. (Review.) | A task working in front has gaps between its turns while its app works; a task in another app switched in those gaps. |
| A step whose task app isn't running counts as a switch. (Review.) | It opens the app, which brings it forward just the same. |
| A task's screenshot picks the display its app's window is on, and fails with clear words when the app has no window on screen there. (Review.) | Otherwise the picture could be of an empty display, and the model might think the app has no window. |
| A task's thin look at another app pictures that app, not the task's. (Review.) | The tree and the picture should show the same app. |
| The hands lock asks `ready` outside its mutex, and only when the hands could be granted. (Review.) | `ready` now asks which app is in front, which can wait on Accessibility. |
| The ready check reads the front app through `HandsSharing.front`. (Review.) | The switching tests give their own front app, so they never pass without checking. |

## Code review — 2026-12-20, against bc73997

### Fixes

- [x] [Correctness] A cancelled turn that ends late clears the turn mark of a new task with the same id
      (`JobSession.turnEnded`) — tell `Foreground` only while the session isn't over; `end()` already clears it.
- [x] [Correctness] A task's `screenshot` can picture a display its app isn't on, and is then blank; the error
      "has no window on that display" fires only when the app isn't listed (`ScreenCapture.setup`) — pick the
      display the app's window is on when the task names none, and fail with clear words when the app has no window
      on screen there (minimised, hidden or on another Space).
- [x] [Correctness] The hands lock asks `ready` inside its mutex, and `ready` now asks which app is in front
      (`HandsLock.take`) — ask it outside the lock, and only when the hands could be granted.
- [x] [Correctness] A task's thin look at another app gets a picture of the task's app (`frame(of:after:)`) —
      picture the app that was looked at.
- [x] [Spec] A task's step when its app isn't running (an `open`) skips the foreground check, yet brings the app
      forward — a step with no running app counts as a switch.
- [x] [Spec] Between two turns of a task working in front, a task in another app can switch at once — the 10 s
      quiet follows a front task's turn too.
- [x] [Spec, Standards] SPEC's new sentence splits the pause sentence from its switch and isn't wrapped — move it
      after the pause sentence and wrap it.
- [x] [Standards] `ConductorBusy`'s doc comment is left behind, and `ToolKit.foreground`'s comment is stale — remove
      and rewrite.
- [x] [Standards] The task's app pair is built in two places — `JobSpec.foregroundApp`, like `TaskRole`'s.
- [x] [Standards] `only` names three things — `ScreenFrame.onlyWords`, `CaptureFilter.app(_:in:excluded:)`.
- [x] [Standards] The switching tests read the real front app and pass silently without one — the ready check reads
      the front app through `HandsSharing.front`, and the tests give their own.

### Not fixing

- `isOwnApp` only forwards to `TaskApp.matches` — kept as a named seam for its callers.
- One helper for the screenshot's app and the look's picture — they differ on purpose: a screenshot without the
  task's app fails and says to open it; a look's picture is extra and is left off when it can't be taken.
- `ScreenFrame.onlyApp` is a name, not an app — only the caption uses it.
- No test for `CaptureFilter.app` — an `SCRunningApplication` can't be made in a test; checked by hand (research).
- A task's question keeps its app in front until answered, voice doesn't pause a step under way, and the card's
  Show brings the app forward — plan 30's design, and Show is the owner's own click.
- Stop and sleep start the 10 s quiet too — harmless: tasks end with sleep, and after Stop a short wait is right.
