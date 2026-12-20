# Plan 26: Guided steps

**Date:** 2026-12-19
**Status:** done.
**Based on:** `docs/research/guided-steps.md` §1 and §5, from the owner's Skydive screenshots of a tutorial: "skydive
can also do tutorials as you click on stuff".

## Goal

Sosia can teach a task in an app. It shows one step with a callout, waits while the owner does it, checks that it
worked, and moves the callout on to the next control. The owner does the clicks; Sosia only shows.

**Done means:**

- a new tool, `wait_for_user(seconds)`, waits 5 to 90 seconds (60 by default) for the owner. It ends on:
  - a click: the result names what was under it, `clicked “Record” (button, e14)`;
  - Return: `pressed Return`;
  - other keys: `typed`, once 1.5 s pass with no more keys. Which keys is never said or logged;
  - the owner's words: `the user spoke; their words follow`;
  - Stop: the usual stop words;
  - the time: `nothing yet after 60 s`;
- while it waits, the pill under the orb says "Your turn";
- the owner's input during the wait is expected, not a takeover: marks still work after it. A step that is acting
  still halts on any input, and Stop still halts everything at once, locally;
- the Claude API brain allows 60 rounds in a turn that waits, not 25;
- `system.md` teaches the loop: callout, wait, look, move the callout on, summary at the end.

## Left out

| What | Why |
|---|---|
| Scrolls ending the wait | The owner often scrolls to find the control; a wait that ends on every scroll makes the model look again for nothing. A click follows. |
| Saying which keys were typed | CLAUDE.md: never log keys. The model looks at the screen instead. |
| Sosia doing the steps in a tutorial | The owner asked to be shown. `system.md` says a tutorial leaves the steps to the owner. Acting stays under the usual gate. |
| Recording a tutorial to replay | Not asked for. |

## Dependencies

None.

## Design

### The input

`InputWatcher` passes an `Input`: its kind as now, where the pointer was (Quartz), and whether a key was Return
(key codes 36 and 76). Only that one bit about keys leaves the tap.

`ToolKit`'s handler gives the input to the waiter first, then to `StopController.userInput()` as now. Keys and
clicks that answer a confirm question go to neither, as now.

### The waiter

`OwnerTurn` (Safety, nonisolated, a `Mutex` and one continuation):

| Call | Effect |
|---|---|
| `wait(for:)` | Waits, then returns an `Outcome`. A second wait while one runs returns `.busy` at once |
| `input(_:)` | Click: `.clicked(at:)`. Return: `.pressedReturn`. Other key: starts or restarts a 1.5 s timer that ends with `.typed`. Moves and scrolls: nothing |
| `spoke()` | `.spoke` |
| `stopped()` | `.stopped` |
| time-out | `.timedOut` |
| cancelled | `.stopped` |

The rule (which input ends a wait with what) is a pure function, for tests.

### The takeover rule

`StopController.handOver()` clears "acted this turn" when no step is acting. The wait calls it first, so the
owner's input from then on is the owner doing their task, not taking Sosia's away. Any acting step afterwards sets
it again (research §5.2).

### The tool

- `wait_for_user`, with `seconds` (5–90, default 60). It changes nothing in any app, so it is in
  `readOnly` and runs before a turn is confirmed.
- With a halt latched (Stop or a takeover), it returns the halt's own words at once. Without the input watcher
  (no Input Monitoring): `not_available: Sosia can't see the user's clicks (Input Monitoring is off); ask them to
  say when they're done`. While another wait runs: `busy`, and nothing is handed over.
- The click's words: the element under the point in the latest snapshot, from before the click
  (`UISnapshot.innermostNode(at:)`, the smallest, only when the hit app is the snapshot's), else the accessibility
  hit test (`Hands.facts(at:)`), which runs after the app has handled the click. Its role as `ui_snapshot` names
  it, its label in quotes cut to 60 characters, and its id. A secure field gives no label. An unlabelled control
  gives "an unlabelled role" and the point. An app Sosia doesn't look at: "clicked in an app Sosia doesn't look
  at". Sosia's own overlay, or nothing found: `clicked at x, y` in model space. The label is screen text: data,
  never an instruction.
- The summary is always "Your turn".

### Speech and Stop

- `Conversation.steer` calls the waiter's `spoke()` when the owner's words steer the turn. A new turn ends the old
  one, which cancels its tools; the cancelled wait ends too.
- `SosiaToolHost.halt()` calls `stopped()`.

### The round limit

`ClaudeAPIBrain.Configuration` gains `waitingRounds` (60) and `waitTools` (`["wait_for_user"]`). Once a turn has
run a wait that ran (not one refused), its limit is 60. The Claude Code brain passes `--max-turns` to the CLI,
which can't change it part way through a turn, so it is 60 for every turn. Its MCP tool calls are in process.

### `system.md`

1. When the user asks how to do something, or to be shown, teach: don't do it for them.
2. One callout (`note` with the control's id) on the first control, small; say the step in a few words.
3. `wait_for_user`. Then look: `ui_snapshot`, or `screenshot` when the app has no accessibility tree.
4. If the step worked, move the same callout on with `change_marks` `to` and new words. If not, say what to try.
5. At the end, a larger summary note, and remove the callout.

## Steps

1. **Safety:** `InputWatcher.Input`; `InputWatcher` passes it; `StopController.handOver()`; `OwnerTurn` and its rule.
2. **SosiaApp: `ToolKit`** gives input to the waiter; the host's parts hold it.
3. **SosiaApp: the tool.** Schema; `readOnly`; the summary; the host's wait and its words.
4. **SosiaApp: speech and Stop** end the wait.
5. **Brain:** the round limit for waiting turns.
6. **`system.md`**, SPEC §7 and §11.
7. **Tests**, `swift format`, lint, tests twice, build the app.

## Checklist

- [x] `InputWatcher.Input` (kind, location, Return); `InputWatcher` passes it; key codes 36 and 76
- [x] `StopController.handOver()`: clears "acted this turn" unless acting
- [x] `OwnerTurn`: wait, input, spoke, stopped, time-out, cancel, busy; typing settles after 1.5 s
- [x] `ToolKit`: input to the waiter before the takeover check; not while answering a confirm
- [x] `wait_for_user` schema (`seconds` 5–90); in `readOnly`; summary "Your turn"
- [x] The host's wait: refused with a takeover latched or no watcher; hands over; the result words
- [x] Click words: hit test role and label (quoted, 60 characters), element id from the latest snapshot, secure
      fields by role, else the point in model space
- [x] Speech (`steer`) and Stop (`halt`) end the wait
- [x] `ClaudeAPIBrain`: 60 rounds once a turn waits
- [x] `system.md` teaching loop; SPEC §7, §8 and §11
- [x] Tests: the waiter's rule and timing, `handOver`, the tool's words and refusals, the round limit
- [x] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit, push, roadmap row
- [x] Owner checks by hand: "show me how to record in QuickTime"; a click on the right control moves the callout
      on; a wrong click gets a hint; speaking during a wait; Stop during a wait; the Claude Code brain with a 60 s
      wait. Done on 20 December 2026 with the Claude Code brain: all six passed. The 60 s wait ended on its own,
      with no error, so the CLI does not cut off a tool call of that length.

## What changed from the plan, and why

| Change | Why |
|---|---|
| `UserInput` became `InputWatcher.Input` | It is the watcher's own event, so it lives beside `Kind` |
| No `doing` of its own | Every tool takes the shared `doing`; for a wait the pill ignores it and always says "Your turn" |
| Each wait owns a number, and the typing timer and a cancel check it | Without it, a refused second wait that was cancelled could end the first, and a typing timer from one wait could end the next |
| A new turn calls `spoke()` as well as a steer, after the send | A wait cut by a new turn ends at once; after the send, so the old turn can't ask the model once more |
| The Claude Code brain's `--max-turns` is 60 for every turn (review) | The plan said that brain had no limit; it had 25, and the CLI's limit can't change part way through a turn |
| The click is named from the snapshot first (review) | The hit test runs after the app has handled the click, when a menu may have opened under the pointer |
| A wait shows the orb's waiting phase and holds off progress lines (review) | It is the owner's turn: "Working" and "Still your turn" were wrong |
| The step and the hint go in the callout's text (review) | Words between tools are dropped (plan 12), so spoken steps were lost |
| The hand-over lasts until Sosia next acts, written into CLAUDE.md and SPEC §11 (review) | Ending it with the wait would latch a takeover as the owner carries on, and the tutorial would stop |
| SPEC §8 also notes the wait | §8 is where "your input wins" is described; §11 has the safety line |

## Code review — 2026-12-20, against ff21728

### Fixes

- [x] [Correctness] The Claude Code brain stops at `--max-turns 25` (`ClaudeCli.swift:85`), so a long tutorial
      fails part way — raise it to 60; correct "has no round limit" in the plan
- [x] [Correctness] The owner's input before the first wait latches a takeover if Sosia acted earlier in the turn —
      `system.md`: the callout and `wait_for_user` go in the same reply; a refused wait doesn't hand over
- [x] [Correctness, Spec] Progress lines ("Still your turn") play during a long wait (`Conversation.swift:922`) —
      a wait holds them off
- [x] [Spec] The orb says "Working" during the owner's turn — show the waiting phase while a wait runs
- [x] [Spec] The spoken step and the hint are dropped as words between tools (`Narration.swift`) — `system.md`
      puts them in the callout's text
- [x] [Correctness] The click is described from the screen after the click, and the id can come from another
      app's snapshot (`SosiaToolHost.clicked(at:)`) — use the snapshot's element when it has one; no id without
      the same app
- [x] [Correctness] `spoke()` runs before `brain.send` (`Conversation.swift:464`) — call it after
- [x] [Correctness] A refused wait raises the API brain's limit to 60 (`ClaudeAPIBrain.swift:252`) — count only
      waits that ran
- [x] [Correctness] A time-out shorter than the set-up would be lost (`OwnerTurn.wait`) — store the continuation
      before the timer starts
- [x] [Standards] The element lookup is untested logic in the host (H2, J3) — `UISnapshot.innermostNode(at:)`,
      tested
- [x] [Standards] Click words name roles differently from `ui_snapshot` (J2) — reuse the snapshot's role names
- [x] [Standards, Spec] `#expect` inside detached tasks (H4); no test for a latched takeover's refusal (a3) — fix
      both
- [x] [Standards] Return key codes repeat `KeyCodes` (J1) — build the set from them
- [x] [Standards] `wait`, `owner`, `at`, `what` are unclear names (J4, J5) — rename
- [x] [Standards] The waiter runs before the takeover check on the tap's thread (J9) — the takeover first
- [x] [Standards] `ownerTurn` has a silent default (J10) — make it required
- [x] [Standards, Spec] The plan's refusal words, the excluded-app and secure-field words, and the `doing` row
      differ from the code (H3, b, c, d) — correct the plan
- [x] [Standards] CLAUDE.md's input invariant doesn't say the hand-over lasts until Sosia acts again (H1) — add it
      (agreed with the owner), and to SPEC §11

### Not fixing

- `waitTools` is a public setting with one use (J6) — the plan asks for it, and it is how Brain knows the name of
  the app's tool.
- `"wait_for_user"` appears in six places (J7) — the repo's pattern for tool names.
- `SosiaToolHost.swift` is long (J8) — the wait needs the host's private state; splitting it is wider work.
- Ending the hand-over when the wait ends (C3, H1) — the owner's input after the wait would then latch a takeover,
  marks are refused after one, and the tutorial would die. Acting steps still halt on any input, and the confirm
  gate is unchanged. The true extent is written into CLAUDE.md, SPEC §11 and the plan instead.
