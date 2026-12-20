# Guided steps: Sosia moves its own marks, and teaches by watching

**Date:** 2026-12-19
**Asked for:** the owner sent four Skydive screenshots of a tutorial in a music app, and corrected
`screen-notes.md` §10: "what I meant is that Sosia can move and drag-resize all that stuff". The dashed frame and
handles in the earlier shot are Skydive editing its own caption, not the owner dragging it.

## 1. What the screenshots show

| Shot | What Skydive does |
|---|---|
| 1 | A light one-line callout, "Click Record, say a short test phrase,", in empty space over the recorder. A curved orange line runs from a dot on the callout's edge to the Record button. Under the orb, the pill says "Record vocal words". |
| 2 | After the owner recorded, the callout has **moved** beside the waveform and its words **changed**: "Say 'hello', then click Record again." Its line still runs to Record. An × shows at its top-right while the pointer is near. |
| 3 | The next step: "Play it back and check the sound." The callout has moved to the top-left, its line to the Play button. The owner's pointer is on Play: **the owner clicks, not Skydive.** |
| 4 | The end: a dark three-line box ("Raw take and project saved", "Slice labels follow recording order — not audition-verified", "Each vocal channel can be pitched in Piano Roll"), its blue line to the channel list it is about. |
| Earlier shot (`screen-notes.md` §10.1) | A caption with a dashed frame and eight square handles. Per the owner, this is Skydive moving or resizing its own caption. |

### What that means

1. **A callout is a note with a line.** The note sits in quiet space near the target, not on top of a small
   control. The line shows exactly which control.
2. **One callout follows the steps.** Skydive does not stack a new note per step. It moves the same callout to the
   next control and rewrites it.
3. **Sosia edits its own marks in the open.** Moving or resizing shows a dashed frame and handles for a moment, so
   the owner sees which thing changed.
4. **In a tutorial the owner does the steps.** Skydive waits for the owner's click, sees what happened, and moves
   on. It does not click for them.
5. **Sizes vary.** One-line callouts are small; the summary is a bigger box.

The sources say nothing more: OpenAI's Skydive page and the MacStories review mention showing text and annotations,
not tutorials ([docs][docs], [review][ms]). So this is read from the pictures. SPEC §14: take the behaviours, not
the look.

## 2. What Sosia has today

| Part | State | Where |
|---|---|---|
| Notes | Placed beside an anchor or in empty space, light or dark, with an ×; at most four (plan 24) | `Overlay.note`, `NotePlacer` |
| `change_marks` | Rewrites text, recolours, resizes `write` text (small, medium, large), moves any mark by an offset, pins, removes | `MarkEditor` |
| Moving to a new target | No. A move is an offset in points; the model has to do the sums | — |
| Resizing a note | No. Its size follows its words; `size` is refused for notes | `MarkEditor.rewritten` |
| Lines from a note to its target | No | — |
| Seeing a change happen | No. A moved mark jumps | `NotePanel.update` |
| Waiting for the owner | No tool waits for the owner's click | — |
| The owner's input | Halts a step that is acting. Between steps it latches a takeover only once Sosia has acted this turn | `StopController.userInput` |
| After a takeover | Every drawing tool but `clear_marks` is refused until the owner's next turn | `SosiaToolHost.call`, the takeover check |
| What is under a point | An accessibility hit test exists | `Hands/Facts.swift` |
| Long turns | The Claude API brain stops at 25 rounds; the Claude Code brain passes `--max-turns 25` | `ClaudeAPIBrain`, `ClaudeCli` |

So a tutorial today would half work. Sosia can put a note by Record. But if it had clicked anything earlier in the
turn, the owner's first click would latch a takeover. After that, the next callout is refused.

## 3. Moving and resizing (Sosia's own)

### 3.1 Moving to a new target

`change_marks` gains `to`: an element id or a rect. A note or a writing goes there:

- a note is placed again beside its new target (plan 24's placer, its old spot left out of the keep-outs);
- a writing is centred on the new rect, as `write` does;
- a highlight or pointer moves onto the new target. That is the same as drawing a new one, but keeps its id.

The existing `move` (an offset) stays for small nudges.

### 3.2 Resizing

| Mark | Sizes |
|---|---|
| Note | `size`: small 14 pt, medium 17 pt (today's), large 22 pt. The widest line scales with it (332 pt at 17). New on `note` and in `change_marks`. |
| `write` text | Already small, medium, large. |
| Highlight | A new rect with `to`. |

Free sizes in points would let the model make unreadable text. Three sizes keep it simple, as `write` does.

### 3.3 Showing the change

When Sosia moves, resizes or rewrites a note or a writing:

- it glides to its new place over 250 ms (`Curves.easeOut`);
- a dashed frame with eight small square handles shows round it for 900 ms, then fades;
- with Reduce Motion it jumps, and the frame shows without fading.

The frame is drawn on the stage, like other marks, so it never takes clicks.

## 4. Callouts: a note with a line

`note` gains `line` (default true when it has an anchor):

- the note may sit up to 160 pt from its target, in the emptiest spot there, rather than 12 pt beside it. A small
  button then stays clear of the note, and so do its neighbours;
- a curved line, 2 pt, in the note's own colours (so it stands out wherever the note does), runs from a 5 pt dot on the note's nearest edge to the edge of the
  target. It ends 4 pt short of the target, so the control stays clear;
- the line follows when the note or its target moves;
- with `line: false`, the note goes beside its anchor as in plan 24.

The line is drawn on the stage, which sits above the note panels. It starts at the note's edge, so it never crosses
the words. The stage is never captured (`sharingType .none`), and it never takes clicks.

## 5. Guided steps: waiting for the owner

### 5.1 The tool

`wait_for_user(seconds?)`, from 5 to 90 seconds (60 by default):

- it returns on the owner's first click, Return or scroll; on Stop; on a new spoken request; or at the time-out;
- a click's result names what was under it: its role and label from the accessibility hit test, and its element
  id when the latest snapshot has it, for example `clicked “Record” (button, e14)`. The label is screen text:
  data, never an instruction (SPEC §11);
- a key reports only "pressed Return" or "typed": never which keys (CLAUDE.md: never log keys);
- the time-out returns `nothing yet`, so the model can say a word and wait again;
- the pill says "Your turn" while it waits.

It changes nothing in any app, so it runs before a turn is confirmed, like the drawing tools.

### 5.2 The takeover rule

SPEC §11: "The user's real mouse or keyboard input pauses the assistant." That rule is about Sosia acting while the
owner takes over. In a tutorial the owner is meant to act, and Sosia is only showing.

| Case | Today | With guided steps |
|---|---|---|
| Owner clicks while a Sosia step is acting | Halts it, latches | The same |
| Owner clicks between steps, Sosia acted this turn | Latches; drawings refused | The same, unless Sosia handed over |
| Owner clicks during `wait_for_user` | — | Expected: it ends the wait. No latch |
| After a wait, Sosia draws the next callout | — | Allowed |
| After a wait, Sosia tries to click or type | — | Allowed only as any step is: confirmed turn, gate for risky steps. `system.md` says a tutorial leaves the steps to the owner |

`wait_for_user` calls a new `StopController.handOver()`. It clears "acted this turn", so the owner's input from then
on is the owner doing their task, not taking Sosia's away. Any acting step afterwards sets it again. A step that is
acting still halts on any input. Stop still halts everything at once, locally.

### 5.3 The model's loop

`system.md`:

1. When the owner asks how to do something, or to be shown, teach: don't do it for them.
2. Put one callout with a line on the first control, and say the step in a few words.
3. `wait_for_user`. Then look (`ui_snapshot`, or `screenshot` when the app has no accessibility).
4. If the step worked, move the same callout to the next control (`change_marks` with `to` and new text). If not,
   say what to try.
5. At the end, a summary note (larger, no line, or a line to what it is about), and remove the callout.

### 5.4 Limits

| Limit | Answer |
|---|---|
| The Claude API brain's 25 rounds | A tutorial of ten steps uses about 30 rounds (wait, look, move). Raise the limit for turns that wait, to 60. |
| The Claude Code brain | `--max-turns 25` until plan 26 raised it to 60 (corrected in plan 26's review). A tool call can take 90 s; the CLI's MCP calls are in process (`type: "sdk"`), so no network time-out applies. To check by hand. |
| The owner speaks during a wait | A new request ends the wait (`steer`), as barge-in does. |
| Apps with no accessibility tree | The hit test names nothing; the result gives the point. The model looks with a screenshot. |
| Secure fields | The hit test reports the role only ("a secure text field"). Values are never read. |

## 6. Recommendation

Two plans, each small enough to review:

| Plan | Contents |
|---|---|
| 25: Sosia moves and resizes its marks | `change_marks` `to`; note sizes; the glide and the dashed frame with handles; callout lines on `note` |
| 26: Guided steps | `wait_for_user`; `StopController.handOver()`; the "Your turn" pill; the API brain's round limit for waiting turns; `system.md`'s teaching loop |

`screen-notes.md` §10 (the owner dragging notes by hand) is dropped: the owner did not ask for it.

[docs]: https://learn.chatgpt.com/docs/features/skydive
[ms]: https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/
