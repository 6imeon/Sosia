# Plan 06: eyes, hands and safety — see and act, safely

**Date:** 2026-12-17
**Status:** planned.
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
- [ ] `AXService` actor (its own queue, element map, timeouts, batched reads); `AXAttributes` decoding; `Geometry` conversions with tests (including a second display left of and above the primary)
- [ ] `SnapshotWalker` over a `NodeSource` protocol; pruning; `SnapshotFormatter`; unit tests on a fake tree
- [ ] `TreeEnabler` for Electron and Chrome apps (with restore)
- [ ] `sosia-axprobe` coverage tool (counts only, no content); run on the ten proposed apps once trusted (Phase 0 spike 4), with the results added to the research
- [ ] `FrameStream` (SCStream, latest frame, restart on error), `CaptureFilter` (own app plus exclusions), `ImageEncoder` (JPEG at model size), one-off and region `Screenshot`

### Fixture app
- [ ] `SosiaFixture` AppKit executable with the fixed `fx.*` ids, and a status label that echoes each action
- [ ] Integration test: the snapshot finds every `fx.*` id with the right role, in under 150 ms

### Safety
- [ ] `ProposedAction`, `TargetFacts`, `SafetyContext`, `RiskVerdict` types
- [ ] `RiskRules` and `RiskTables`, with a table-driven test for every row in research §7.2
- [ ] `ConfirmBroker` (one action hash, Return or Esc only, timeout) with tests
- [ ] `InputWatcher` (listen-only tap, marker check, pause, Esc-Esc), and a test that our own events are never seen as the user's
- [ ] `StopController` (cuts audio, interrupts the brain, halts the queue, all locally)
- [ ] `ActionLog` JSON Lines with redaction, with tests; `Exclusions` (defaults: password managers, plus the user's list)

### Hands
- [ ] `AXActions` (press, confirm, show menu, pick, set value, focus, select, raise, menu path), verified after each action, against the fixture
- [ ] `EventSynth` (marked source, click, drag, scroll, type, key, pointer save and restore) and `KeyMap` with parsing tests
- [ ] `AppLauncher` (name index, open app or URL, bring to front)
- [ ] `Hands` actor: step queue, pause on user input, cancel on stop, stale-id handling

### Tools and wiring
- [ ] The 12 tool schemas and argument parsing; result text, plus a snapshot, plus a frame when the tree is thin
- [ ] `SosiaToolHost`, with every acting tool passing through `RiskRules`, then `ConfirmBroker`, then `Hands`, then `ActionLog`
- [ ] Plain overlay hooks: pointer dot, highlight boxes, confirm row (`↩ Send` / `esc Cancel`) in the island
- [ ] Permissions asked when first needed, with reason lines
- [ ] System prompt updated: the tools, the `because` field, and confirming before anything irreversible

### End to end
- [ ] Fixture integration tests (`SOSIA_UI_TESTS=1`): press Save; Send needs confirm; typing into the password field is blocked; set value reads back; pop-up pick; table select; synthetic click by frame; marker check; stale id
- [ ] "What's this?" with pointing (Phase 2's done bar)
- [ ] The email-reply story in Mail, stopping before Send (Phase 3's done bar)
- [ ] The five tasks from research §10.2, timed, by hand
- [ ] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push (no snapshots, screenshots, logs or personal data staged)
