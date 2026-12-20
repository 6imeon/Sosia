# Remember across sleep

**Date:** 2026-12-20
**Asked by the owner:** "when it's doing a task and it goes to sleep and then I press the hotkey for it to come
back, it's forgotten what it was doing." Seen in Blender: woken again, Sosia said "I don't remember starting a
starship. Nothing of it is in this session and no task is running."

## 1. What Sosia does now

Every sleep is the end of the conversation. That was the rule from the start: "The next wake is a new conversation
(SPEC §7.2)".

| On sleep | Where | Effect |
|---|---|---|
| Hands halt, any confirm is cancelled | `Talk.sleep` | Nothing acts (SPEC §11). |
| Background task sessions end | `JobRunner.endAll` | Their own Claude processes shut down. |
| The task board is cleared | `JobDesk.clear` | The cards and their names (t1, t2) go. |
| The reply is cut, the brain interrupted | `Conversation.sleep` → `cutReply(.stopped)` | As Stop. |
| The recap is thrown away | `Conversation.sleep`: `transcript = Transcript()` | The 4,000-character memory a restarted brain gets. |
| Claude is shut down and a fresh one started | `LaunchingBrain.startOver` | Its whole conversation goes. The CLI runs with `--no-session-persistence`, so nothing is left to resume. |

What puts Sosia to sleep, and every path goes through `Session.sleep()`:

| Path | Code |
|---|---|
| The wake shortcut again, or Sleep in the menu | `Session.toggle()` |
| Esc twice | `StopKeys` |
| The Stop control on the island | `overlay.onStop` |
| 30 s quiet with no reply under way (open tasks hold it off for up to 10 min after their last change) | `Conversation.idleDue` → `.idle` |
| No screen to show the island on | `AppDelegate.sessionChanged` |

The app keeps no log a hand test can read here, so which path ended the Blender session isn't known. It doesn't
matter for the fix: all of them forget.

## 2. What Skydive does

From OpenAI's pages (help article "Using Skydive on your Mac", learn.chatgpt.com Skydive page, the launch post):

| Point | What the pages say |
|---|---|
| The shortcut | It hides Skydive: "To minimize it, press your shortcut again." On Mac, X "only minimizes Skydive"; quitting is from the Dock. The launch post says the shortcut also exits; the help article is newer and says minimize. |
| Stop | "Select Stop to end the current task without closing Skydive." Esc twice stops a task. |
| A pause | "Your task picks up where you left off, and your draft is still there." It needs Continue (or Return) to go on; a task never restarts by itself. |
| Memory between sessions | Not documented. Settings has "Memory" and "Reset Skydive's memory", with no description. Custom instructions are the documented lasting place. |
| Idle timeout | Not documented. |

So in Skydive, hiding and showing again keeps the conversation, and Stop ends the task, not the conversation.
Work that was stopped waits to be told to go on.

## 3. Options

| Option | For | Against |
|---|---|---|
| A. Keep the brain alive across sleep, for a while | The model has everything: its own turns, tool results, what it saw. No new storage. | A long-lived conversation grows; turns get slower and use more of the plan as it grows. Claude Code compacts on its own; a time limit bounds it too. |
| B. Start fresh and send the recap | Small, bounded. Already built for a crashed CLI. | 4,000 characters of who said what. No tool results, no screen, no task names. The model has to rebuild. |
| C. Resume with `--resume` | The CLI's own history. | Needs session persistence on disk (transcripts with screen text), against how Sosia runs the CLI (SPEC §7.2). |
| D. Keep acting while asleep | Matches "the task picks up" literally. | Breaks the rule that a visible Stop is always there while Sosia acts (SPEC §10, §11). |

**Chosen: A, with B as its fallback.** The same brain carries on after a wake. If it was replaced while asleep (a
setting changed, or the CLI died), the next turn carries the recap. Nothing acts while asleep (D is out), and
stopped work goes on only when the owner asks, as in Skydive.

## 4. Details

- **How long.** A setting: Off, 10 minutes, 1 hour (default), 8 hours. Off is today's behaviour. When the time
  runs out asleep, Sosia forgets: the brain starts over (warm for the next wake), the recap and the board go.
  `Task.sleep` runs on the continuous clock, which counts time the Mac is asleep, so the forget comes due on time
  even across a closed lid. The wake checks the gap too.
- **What the model is told.** The first turn after a wake gets a note: how long Sosia slept, how it went to
  sleep (Stop, the shortcut or menu, a quiet spell), and what sleeping stopped (its reply or step under way, a step
  waiting for Return, open tasks by name). Nothing ran while asleep, the screen may have changed, and stopped work
  goes on only if the owner asks.
- **What the owner sees.** When sleep stopped something, the island says so on wake: "I remember where we were.
  Say “carry on” to pick up."
- **Tasks.** Sessions still end on sleep: nothing acts while asleep. Their cards stay, marked stopped, with their
  last step (or "Stopped when Sosia slept" if they had none), so the board, the turn note and the model agree. Ids
  go on counting, so an old name never means a new task. A stopped task can't be restarted: "carry on" starts a
  new one for the same work.
- **The tool host.** The checklist, the mark count and the whiteboard diagram stay, so the model's references hold.
  The screen text the provenance rule reads stays too, so an address seen before the sleep still counts as from the
  screen after it (SPEC §11).
- **Path B.** Its history isn't trimmed and holds screenshots, so it starts over at every sleep and gets the
  recap.
- **Safety.** Unchanged: halt and cancel come first, locally (SPEC §11). Words the owner said count towards
  approvals only within the same session (`heard` is still cleared). The pace and the screen limit still go back
  to the saved ones at sleep, as documented ("until Sosia sleeps").
- **Privacy.** The recap stays in memory only, as now. Keeping it up to 8 hours asleep is new; nothing is written
  to disk.

## Sources

- help.openai.com/en/articles/20001745-using-skydive-on-your-mac
- learn.chatgpt.com/docs/features/skydive
- openai.com/index/meet-skydive (14 Dec 2026, updated 18 Dec)
- Sosia: `Talk.swift`, `Conversation.swift`, `LaunchingBrain.swift`, `ClaudeCodeBrain.swift` (recap), `JobBoard.swift`
