# Plan 06: eyes, hands and safety — see and act, safely

**Date:** 2026-12-17
**Status:** built; owner checks pending (see "Owner checks" below). Reviewed: see "Code review".
**Based on:** `docs/research/eyes-hands-safety.md` (all: the module layout, key types, tool schemas, order of
work and tests are under "Recommendations for the plan"). SPEC §7.4, §8, §11 and §13 Phases 2 and 3.

## Goal

Sosia sees the front app (accessibility tree first, screen frames second). It acts through accessibility
actions first and synthetic events second, behind a confirm gate it can't bypass. Esc-Esc stops it, and your
own mouse or keyboard pauses it. Every action is logged. Once this plan is done, the prototype works: talk,
see, act, confirm.

**Done means:**

- Unit tests pass (geometry, formatting, pruning, key parsing, the risk rules table, approval binding, log
  encoding).
- With `SOSIA_UI_TESTS=1` and the signed app trusted, the fixture app integration tests pass.
- The email-reply story from the mockups runs in the real Mail and stops before Send, waiting for Return.

## Design (summary — details in the research)

- **Modules:** `AXKit` (a shared accessibility service actor, attributes, geometry), `Eyes` (snapshot walker,
  formatter, frame stream, encoder), `Hands` (accessibility actions, event synthesis, key map, app launcher),
  `Safety` (risk rules, confirm broker, input watcher, stop controller, action log, exclusions).
- **One coordinate space for the model:** screen points, scaled only when a display is wider than 1,568
  points (research §3).
- **Snapshot line format:** `id role "label" =value [x,y,w,h]`. Caps: 2,000 nodes seen, 200 lines, depth 30,
  50 children. Each read has a 0.3 s messaging timeout.
- **Frames:** an `SCStream` at 2–5 fps, latest frame only, with Sosia's own app excluded in the filter (as well
  as `sharingType = .none`). Encoded as JPEG at model size, never written to disk.
- **Acting:**
  - Accessibility actions are verified after each action.
  - Synthetic events come from a private, marked `CGEventSource` with local-event suppression off. The pointer
    is restored afterwards.
  - Typing is refused when secure input is on, or the target is a secure field.
- **Safety:**
  - `RiskRules.evaluate` is a pure rule table returning allow, confirm or block. It checks words, keys, the
    Return-sends apps, defaults and provenance (`because: user|screen`).
  - `ConfirmBroker` binds an approval to one action hash. The answer comes only from a real Return or Esc,
    never from voice.
  - `InputWatcher` is a listen-only tap that ignores our marker and pauses on real input.
  - `StopController` is local and instant.
  - `ActionLog` writes JSON Lines to `~/Library/Logs/Sosia/actions.jsonl`. Text typed into fields is redacted
    to a length.
- **Tools:** the 12 schemas from the research (`ui_snapshot`, `ui_act`, `open`, `point`, `highlight`,
  `clear_marks`, `ask_confirm`, `screenshot`, `click`, `type`, `key`, `scroll`). Each acting tool returns a
  result line plus a fresh snapshot, and a frame when the tree is thin. This is the real `ToolHost` given to
  the brain from plan 02.
- **Overlay hooks** (plain until plan 07): the ghost pointer as a small dot panel, highlight boxes, and a
  confirm row in the island with `↩ Send` and `esc Cancel`.
- **Permissions:** Accessibility on the first action, Screen Recording on the first look, each with a one-line
  reason.

## Checklist

### AXKit and Eyes
- [x] `AXService` actor (its own queue, element map, timeouts, batched reads); `AXAttributes` decoding; `Geometry` conversions with tests (including a second display left of and above the primary)
- [x] `SnapshotWalker` over a `NodeSource` protocol; pruning; `SnapshotFormatter`; unit tests on a fake tree
- [x] `TreeEnabler` for Electron and Chrome apps (with restore)
- [x] `sosia-axprobe` coverage tool (counts only, no content)
- [ ] Owner: run it on the ten proposed apps once trusted (Phase 0 spike 4), with the results added to the research
- [x] `FrameStream` (SCStream, latest frame, restart on error), `CaptureFilter` (own app plus exclusions), `ImageEncoder` (JPEG at model size), one-off and region `Screenshot`

### Fixture app
- [x] `SosiaFixture` AppKit executable with the fixed `fx.*` ids, and a status label that echoes each action
- [x] Integration test written: the snapshot finds every `fx.*` id with the right role, in under 150 ms (runs with `SOSIA_UI_TESTS=1`; owner check)

### Safety
- [x] `ProposedAction`, `TargetFacts`, `SafetyContext`, `RiskVerdict` types
- [x] `RiskRules` and `RiskTables`, with a table-driven test for every row in research §7.2
- [x] `ConfirmBroker` (one action hash, Return or Esc only, timeout) with tests
- [x] `InputWatcher` (listen-only tap, marker check, pause, Esc-Esc), and a test that our own events are never seen as the user's
- [x] `StopController` (cuts audio, interrupts the brain, halts the queue, all locally)
- [x] `ActionLog` JSON Lines with redaction, with tests; `Exclusions` (defaults: password managers, plus the user's list)

### Hands
- [x] `AXActions` (press, confirm, show menu, pick, set value, focus, select, raise, menu path), verified after each action, against the fixture
- [x] `EventSynth` (marked source, click, drag, scroll, type, key, pointer save and restore) and `KeyMap` with parsing tests
- [x] `AppLauncher` (name index, open app or URL, bring to front)
- [x] `Hands` actor: step queue, pause on user input, cancel on stop, stale-id handling

### Tools and wiring
- [x] The 12 tool schemas and argument parsing; result text, plus a snapshot, plus a frame when the tree is thin
- [x] `SosiaToolHost`, with every acting tool passing through `RiskRules`, then `ConfirmBroker`, then `Hands`, then `ActionLog`
- [x] Plain overlay hooks: pointer dot, highlight boxes, confirm row (`↩ Send` / `esc Cancel`) in the island
- [x] Permissions asked when first needed, with reason lines
- [x] System prompt updated: the tools, the `because` field, and confirming before anything irreversible

### End to end
- [x] Fixture integration tests written (`SOSIA_UI_TESTS=1`): press Save; Send needs confirm; typing into the password field is blocked; set value reads back; pop-up pick; table select; synthetic click by frame; marker check; stale id
- [ ] Owner: run them from a test runner that has Accessibility
- [ ] "What's this?" with pointing (Phase 2's done bar)
- [ ] The email-reply story in Mail, stopping before Send (Phase 3's done bar)
- [ ] The five tasks from research §10.2, timed, by hand
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [x] Commit and push (no snapshots, screenshots, logs or personal data staged)

## As built

What differs from the research and the design above, and why.

| Area | Research or design said | Built | Why |
|---|---|---|---|
| Shared types | `UINode`, `ElementID` in Eyes | `UINode`, `ElementID`, `UIFlags`, `AppInfo`, `DisplayInfo` in `AXKit` | Hands needs them too, and must not depend on Eyes |
| Element ids | `ElementID{snapshot,index}` | One counter that runs on across snapshots; the latest two snapshots' elements are kept; `reset()` on sleep | Ids stay short (`e12`) and an id never means two things while awake |
| Safety's dependencies | `ProposedAction` holds a `HandsStep` | Safety has its own `ActionKind` and `TargetFacts`; `KeyChord` lives in Safety | Safety must not depend on Hands; the rules stay pure |
| Verify after action | `AXObserver` hub, with a click fallback | Polls a fingerprint every 40 ms for up to 300 ms; no automatic click fallback | Simpler, no observer thread; a fallback click could press twice. The result says "no visible change" instead |
| Event source | `CGEventSource` is `Sendable` | It is not, in this SDK. `EventSynth` is a plain class owned by the `Hands` actor | Swift 6 checking |
| Input watcher | Any real input pauses | Key down, mouse down, scroll, and pointer moves adding up to 3 points or more; counted afresh as each step starts | The approving Return's key-up, and hand tremor, mustn't pause the step |
| Stop | Stop controller with a step queue | A generation counter in a mutex. Hands checks its ticket before each click, key or character. Stop also cancels a pending confirm. A halt is latched: no step starts until the user's next turn or the next wake | No actor hop on Stop; the model can't carry on with a task the user stopped |
| Takeover between steps | Input while acting pauses | Also input between steps, once Sosia has acted this turn. Keys and clicks while a confirm is up, and for a second after its answer, don't count | The model's next step mustn't fight the user |
| No input tap | — | Without Input Monitoring the acting tools refuse; looking still works | Takeover can't be noticed without it |
| Action log | `actions.jsonl`, text as length and prefix | `actions-YYYY-MM-DD.jsonl`, 0600, kept 14 days. Typed text is a length only. A control is kept by role, id and frame, never its label | Labels are screen text, which is never logged |
| ⌘Q | Confirms while the app has unsaved documents | Always confirms | Unsaved state isn't readable everywhere |
| System Settings | Any change confirms | Setting-type roles (checkbox, switch, slider, pop-up and similar), set value, typing and keys confirm; navigation presses don't | Moving between panes shouldn't ask |
| Confirm row | In the island | A separate key-capable, non-activating panel beside the target (or under the island), with a box round the target | The island never takes keys. Only real hardware events answer: `eventSourceStateID` is the HID state and the user data is not our marker, for keys and clicks |
| Voice while confirming | Words ignored | "Press Return to confirm, or Esc to cancel" is said with the first question since Sosia opened, then no more: a job of many steps made it tiring (changed 1 January 2027). The card shows the keys. A spoken turn is dropped and answered with the same words, locally. Talking over Sosia doesn't cut the reply. The island shows "Waiting for you" with the summary | SPEC §11 |
| Coordinate clicks | Resolve the element under the point | Done; a point over Sosia's own windows is blocked | Sosia never clicks itself |
| `ask_confirm` with an action | Runs the action on Return | Done. The rules are checked before asking (a blocked step is never offered), and the Return runs that exact step without a second question | One prompt per step |
| Overlay dependency | — | `Overlay` depends on `Safety` for the synthetic marker | One-way; Safety has no UI |
| Exclusions | Defaults plus the user's list | Defaults only; there is no settings field for the user's list yet | Settings window comes later |
| Stricter rules | §7.2 tables | Also: `file:` links confirm; ⇧⌘Q and ⌥⌘Esc confirm; "allow", "grant", "turn on" and "turn off" are risky everywhere, not only in System Settings; Return, newline or `confirm` in a browser's form field confirms (not search or address fields); Return with ⌘, ⌃ or ⌥, and ⌘ with Delete or Forward Delete, confirm; `show_menu`, `expand` and `collapse` count as activating; a drag checks both ends | Each closes a gap the review found or an obvious near-miss |
| Words checked | Label and identifier | Title, description, help, placeholder, a static text's value, and for a click at a point the labels of the control it sits in | A risky word can be in any of them |
| Not risky | — | "order" alone is not a risky word | Sort menus say "Order by"; "place order", "order now" and "checkout" cover buying |
| Secure fields | Typing blocked | Typing and every key but moving out (Tab, arrows, Esc) blocked in a secure field. While Secure Input is on anywhere, typing keys and ⌘V are blocked; other shortcuts are allowed | Some apps leave Secure Input on |
| `type` | Text and newlines | Refuses Tab | A Tab moves focus to a field nobody checked |
| Clicks by id | Click the element's middle | Refused when another app's window is on top there | The click would land on something the rules haven't seen |
| `ui_act` `id` | Required | Not required, so `action: menu` works without one | Schema |
| Frame filter | Built at wake | Rebuilt when the excluded apps running change (checked before each frame is used), and the stream restarts once per wake after an error | An excluded app opened after wake must stay out of frames |
| sosia-axprobe | — | Skips the excluded apps; turns tree switches on only with `--enable-trees`, and puts them back | A probe mustn't read password managers or leave Chrome changed |
| Turn confirmed | `turnConfirmed` from early start | Always true: the listener's early words never reach the brain yet | Plan 08 adds early start |

## Owner checks

These need you at the Mac. Nothing here can be done by the agent.

| Check | How |
|---|---|
| Signing identity | Create "Sosia Local Signing" in Keychain Access (Certificate Assistant → Create a Certificate → Self-Signed Root, Code Signing). Ad-hoc builds lose Accessibility on every build |
| Accessibility | Grant it to `build/Sosia.app` when asked on the first look |
| Coverage | `swift run sosia-axprobe` from a terminal with Accessibility, on the ten apps in research §10.1; add the table to the research |
| Fixture tests | `SOSIA_UI_TESTS=1 swift test --filter FixtureTests` from a terminal with Accessibility (and Input Monitoring for the marker check) |
| "What's this?" | Wake, point the mouse at something, ask "What's this?". Sosia should look, answer and point |
| Email reply | In Mail, ask Sosia to reply to an email. It should write the reply and stop with "↩ Send" waiting. Press Esc |
| Confirm keys | While the confirm row shows: Return confirms, Esc cancels, saying "yes" only gets "Press Return to confirm" |
| Take over | While Sosia types, move the mouse: it should stop and say "Paused — you took over" |
| Five tasks | The five tasks in research §10.2, timed |

## Code review — 2026-12-18, against 6292f5e

Three reviewers: Standards, Spec and Correctness. The owner was asleep, so the agent chose which findings to fix.
Those choices are listed under "Not fixing" for the owner to check.

### Fixes

- [x] [Correctness] `type` sends `\t` as a real Tab, so text can land in a password field after the first check (`EventSynth.swift`, `RiskRules.swift`). Refuse tabs in `type`. Look for card numbers in every run of digits, with `.` and `/` as separators too
- [x] [Correctness + Spec] Stop and the user's takeover are not latched: a new step can start after `stop()`, and input between steps is ignored (`StopController.swift`). Latch the halt until the user's next turn or wake. Count input between steps once the turn has acted. Check the latch in `perform` and in `Hands.run`
- [x] [Correctness] Without Input Monitoring, Sosia acts with no takeover detection (`Talk.swift`, `ToolKit.swift`). Refuse acting tools while the tap isn't running
- [x] [Correctness + Spec] Coordinate clicks check the deepest element only, a static text's value is never read, and a failed hit test skips the excluded-app rule (`Facts.swift`). Walk up to the nearest actionable ancestor, read the value of static text, and fall back to the window owner at the point
- [x] [Spec] The rules read only the first label (`Facts.swift`, `RiskRules.swift`). Check title, description, help, placeholder, a static text's value and ancestor labels
- [x] [Correctness] The confirm panel takes keys at once and accepts auto-repeat (`ConfirmPanel.swift`). Ignore repeats, and keys and clicks for 400 ms after it shows
- [x] [Correctness + Spec] `ask_confirm` with an action shows the model's words, not the bound step (`SosiaToolHost.swift`). Show the rules' summary of the bound step
- [x] [Correctness + Spec] Return that submits a web form, and `ui_act confirm` on a text field, are not gated (`RiskRules.swift`). Return or AXConfirm in a browser's text field confirms (not search or address fields), and `confirm` on a field goes through the Return rule
- [x] [Spec] `show_menu`, `expand` and `collapse` fall back to a press, but skip the word check (`ProposedAction.swift`). Treat them as activating
- [x] [Correctness] A click on an element id isn't checked against what is really under the point (`SosiaToolHost.swift`). Block it when another app's window covers the point
- [x] [Correctness] The provenance backstop sees only the latest snapshot (`SosiaToolHost.swift`). Keep the session's screen text, capped
- [x] [Correctness] Modified Returns and ⌘⌦ slip past the key table (`RiskRules.swift`). Return with ⌘, ⌃ or ⌥, and ⌘ with Delete or Forward Delete, confirm
- [x] [Correctness] A Stop just as a confirm appears is lost (`ConfirmBroker.swift`). Reserve the question before showing it, and keep an early answer
- [x] [Correctness] ⌘V can paste into a secure field (`RiskRules.swift`). Allow only navigation keys on a secure target
- [x] [Correctness] After `screenshot display=2`, coordinates default to the snapshot's display (`SosiaToolHost.swift`). Remember the last display looked at
- [x] [Correctness] `open` picks a random app on a shared prefix, and opens any app for an empty name (`AppLauncher.swift`). Refuse empty names, prefer the shortest match
- [x] [Correctness] The second walk for Chromium and Electron evicts the previous snapshot's ids (`Snapshotter.swift`). Drop the first walk's ids instead
- [x] [Correctness + Spec] `drag` is never checked (`RiskRules.swift`). Read the drop target too, and confirm when either end has a risky word
- [x] [Correctness] The input watcher's thread can outlive `stop()` (`InputWatcher.swift`). Run the loop in short slices and check a stop flag; invalidate the port
- [x] [Correctness + Standards] The action log keeps control labels, which are screen text (`ActionLog.swift`). Keep only role, id and frame
- [x] [Spec] Frame stream exclusions are built once, at wake (`ScreenCapture.swift`). Rebuild the filter when an app launches
- [x] [Spec] The frame stream never restarts after an error (`ScreenCapture.swift`). Restart it once per wake
- [x] [Spec] `sosia-axprobe` reads excluded apps and leaves Chrome's switch on (`sosia-axprobe/main.swift`). Pass the exclusions; turn tree switches on only with `--enable-trees`, and restore them
- [x] [Spec] No "using your pointer" warning (`ToolKit.swift`). Wire `usingPointer` to a notice
- [x] [Spec] Accessibility isn't asked for on the first action, and events can be silently dropped. Check trust before any acting tool, and ask
- [x] [Spec] No spoken line when a confirm appears (`Conversation.swift`). Say "Press Return to confirm, or Esc to cancel." once
- [x] [Spec] Stop, a pause and `ask_confirm` without an action are not logged. Log them
- [x] [Spec] Sosia's own synthetic Esc presses can trigger Esc-Esc (`StopKeys.swift`). Ignore events that carry the marker
- [x] [Spec] Any key is blocked while Secure Event Input is on (`RiskRules.swift`). Block only typing keys; allow shortcuts and navigation
- [x] [Standards] `@preconcurrency import ScreenCaptureKit` has no reason given. Remove it, or say why it is safe
- [x] [Standards] Secure-field detection is written three ways. One predicate in AXKit
- [x] [Standards] `Duration` to milliseconds is converted four ways. One extension in AXKit
- [x] [Standards] Hard-coded key codes 36, 48 and 76 duplicate `KeyCodes`. Use `KeyCodes`
- [x] [Standards] `RiskRules.evaluate` has two identical cases for element presses and clicks. Merge them
- [x] [Standards] `wouldConfirmPress` takes four loose fields. Take `TargetFacts`
- [x] [Standards] The display argument is read the same way four times. One `ToolArgs.display()` helper
- [x] [Standards] `StopController.isHalted` is unused. Remove it
- [x] [Spec] Rules stricter than the research are not recorded. Add them to "As built"

How some fixes were done:

- The frame filter is checked lazily: before a streamed frame is used, the excluded apps running now are compared
  with those the filter was made for. If they differ, the filter is rebuilt and a fresh one-off capture is used.
  No launch notification is needed.
- The one milliseconds conversion is `Duration.wholeMilliseconds` in AXKit. SpeechModels keeps its own
  `milliseconds` (a `Double`, for audio timing, from plan 03).
- The takeover notice and the pause log come from the watcher, once per latch, not once per event.

### Not fixing

- [Standards] `AXKit` is a library target not listed in CLAUDE.md or SPEC §5. It is recorded under "As built". **Owner:** add it to CLAUDE.md's target list and SPEC §5, or say otherwise. The agent doesn't change CLAUDE.md on its own
- [Standards] The `ui_act` verbs are listed in several places; `ActionKind` uses strings for verbs and buttons; the tool names and log outcomes are strings. Moving `UIAction` and `MouseButton` into Safety is a refactor across three modules for little gain now. Judgement call, declined for the prototype
- [Standards] `SosiaToolHost.liveFrame` duplicates `Hands.frame(of:)`. The host needs frames when Hands is unavailable (no event source). Kept
- [Standards] Role strings are scattered; `(facts, app, frame)` travels as a tuple; `ActionKind` is switched over in several places; the error-to-words cast chain; the repeated `entry` mapping in Hands; the Quartz flip copied in Overlay (Overlay doesn't depend on AXKit). Judgement calls, declined for now
- [Correctness] An element could be recycled during a 60 s confirm wait (table cells, web content). Plausible only; the step's id is checked again when it acts, and the confirm row shows the target. Revisit if it is seen
- [Spec] "order" alone is not a risky word, because sort menus say "Order by". "place order", "order now" and "checkout" cover buying. Recorded under "As built"
