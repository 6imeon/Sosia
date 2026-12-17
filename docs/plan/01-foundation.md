# Plan 01: foundation — package, app bundle, menu bar, shortcuts, plain overlay

**Date:** 2026-12-17
**Status:** built; owner checks pending (see "Owner checks" below).
**Based on:** `docs/research/app-shell.md` (all sections) and `docs/research/edge-look.md` §2.3 and §5 (panels
and placement). SPEC §4, §5, §10 and §13 (Phase 0 spike 5).

## Goal

Sosia runs as a real, signed menu-bar app with no Dock icon. ⌃Space wakes it and shows a plain overlay: a
click-through panel on each screen, and an island under the notch with a Stop button. Esc twice, or Stop, puts
it back to sleep. It knows which permissions it has. Everything later plugs into this.

**Done means:**

- `swift build` and `swift test` pass, with every module target present.
- `scripts/run.sh` builds, signs and launches `Sosia.app`. The menu bar item appears, with no Dock icon.
  *(Launch checked; the menu bar look is an owner check.)*
- ⌃Space shows the island and the stage panels. Esc-Esc or Stop hides them. ⌃Space pressed again also hides
  them. *(Owner check; the wake path is checked with `--wake`.)*
- `Sosia --diagnose` prints the permission states as JSON.
- Phase 0 spike 5 is recorded: the panel is absent from capture *(done)* and stays above a full-screen app
  *(owner check)*.

## Design

### Package

One `Package.swift` at the root. It uses tools 6.2, `.macOS(.v26)` and Swift 6 language mode. Strict
settings: `NonisolatedNonsendingByDefault`, `InferIsolatedConformances`, and warnings as errors.

| Target | Kind | Isolation | Notes |
|---|---|---|---|
| `AudioIO`, `SpeechModels`, `Listener`, `Speaker`, `Brain`, `Eyes`, `Safety`, `Hands` | library | nonisolated (strict) | Empty, with a `<Name>.swift` placeholder until their plans |
| `Overlay`, `SosiaApp` | library | `defaultIsolation(MainActor.self)` | |
| `Sosia` | executable | main actor | `main.swift` only: starts `SosiaApp` |
| `<Name>Tests` | test, one per library | | Swift Testing |

The dependencies run one way, as the sketch in `app-shell.md` shows. Model files and ONNX Runtime arrive in
plan 03.

> **Changed while building:**
>
> - `Hands` is nonisolated, not main actor. Its work (AX calls through the `AXService` actor, `CGEvent`
>   posting) is off the main thread in `eyes-hands-safety.md`, and a main-actor default would force hops for
>   every action. Plan 06 sets its isolation per type.
> - `Brain` has no module dependencies, where the `app-shell.md` sketch gave it `Eyes`, `Hands` and
>   `Safety`. Plan 02 puts a `ToolHost` protocol in `Brain`, and the app supplies the real host, so `Brain`
>   never needs to import them.
> - `disable-library-validation` waits for plan 03, which brings the dylib that needs it (review finding).

### App bundle and signing

- `Resources/app/Info.plist`: bundle id `app.sosia.Sosia`, `LSUIElement`, `LSMinimumSystemVersion` 26.0,
  `NSMicrophoneUsageDescription`, and `NSSpeechRecognitionUsageDescription` (for the plan 03 benchmark).
- `Resources/app/Sosia.entitlements`: `com.apple.security.device.audio-input`. No sandbox. Plan 03 adds
  `com.apple.security.cs.disable-library-validation` (needed for ONNX Runtime's dylib when the signature has no
  Team ID).
- `scripts/build-app.sh`, step by step:
  1. Run `swift build -c release`, then find the bin path with `--show-bin-path`.
  2. Assemble `build/Sosia.app`, copying every `*.bundle`.
  3. Stamp `CFBundleVersion` with the git short hash and run `plutil -lint`.
  4. Pick the signing identity: `$SOSIA_SIGN_IDENTITY`, else "Sosia Development", else "Sosia Local
     Signing", else ad hoc with a loud warning.
  5. Sign inside out with the hardened runtime, then `codesign --verify --strict` and print the requirement.
- `scripts/run.sh`: build, quit the old copy by its pid, `open` the app (never run the binary directly), and
  print the new pid. `scripts/quit.sh` quits by pid.

### Shell (`SosiaApp`)

- **`AppDelegate`:** the accessory policy and an `NSStatusItem` with Wake, Settings… (a placeholder for now)
  and Quit.
- **`HotKey`:** Carbon `RegisterEventHotKey`, ⌃Space by default, the combination read from settings.
  - Warn in the log if the system's "previous input source" binding (symbolic hot key 60) is on.
- **`StopKeys`:** while awake, an `NSEvent` global monitor plus a local one watches for Esc.
  - Two presses within 1.0 s mean stop. The detector is a pure function over timestamps, so it can be tested.
  - Without Accessibility, fall back to a Carbon hot key on Esc while awake.
- **`Permissions`:** checks with no prompt (microphone, screen recording, accessibility, input monitoring),
  asks for one at a time, and opens the right System Settings pane. It produces a `Codable` report.
- **`--diagnose`:** prints the report and settings as JSON on stdout, then exits. The app is launched with
  `open --args --diagnose`, so the output goes to a file named by `--diagnose-out`.
- **`Settings`:** UserDefaults behind a small typed struct (shortcut, model id, effort, voice). Defaults live in one
  place.
- **`Log`:** `os.Logger`, subsystem `app.sosia`, one category per module. The action-log folder is
  `~/Library/Logs/Sosia/`.
- **`Session`:** the awake/asleep state machine (`asleep`, `awake`), so later plans have one place to hang
  wake and sleep.

### Plain overlay (`Overlay`)

- **`OverlayPanel`:** an `NSPanel` subclass with the settings from `app-shell.md` §5.1:
  - `.screenSaver` level and all Spaces;
  - `sharingType = .none`, unless `SOSIA_OVERLAY_CAPTURABLE=1` is set (a debug switch for visual checks);
  - it can never become key or main.
- **`StagePanel`:** one per screen, full frame, click-through. It holds a 2 pt test border for now; plan 07
  draws the edge light there.
- **`IslandPanel`:** a small, clickable panel on the screen under the mouse. It sits centred under the notch
  (`safeAreaInsets.top`), or under the menu bar on screens without one. It hosts a SwiftUI `IslandView`: a
  rounded pill with a state word and a Stop button, and `acceptsFirstMouse` returns true.
- **`Overlay`** (the `@MainActor` API from `edge-look.md` §8.3, plan 01 subset): `wake(on:)`, `sleep()`,
  `setPhase(_:step:)`, `onStop`. Wake fades in over 180 ms and sleep fades out over 240 ms.
- The panels are rebuilt when the screen parameters change.

## Phase 0 spike 5 (recorded in this plan)

- Wake while a full-screen app is in front: is the island visible above it?
- Capture the screen with `SCScreenshotManager` while awake, with Sosia not excluded: is the island absent?
- Capture again with Sosia's app excluded: is the island absent?
- Clicks on the stage area reach the app beneath. Clicking Stop doesn't take focus from the frontmost app.

These need Screen Recording granted to the capture helper, and the owner's eyes for the full-screen check. Run
what the agent can, and list the rest as manual checks.

## Spike 5 results (2026-12-17)

Run with `scripts/measure/overlay/spike5.sh`. It builds a debug app and wakes it with the debug-only `--wake`
argument, because this shell may not post key events. For each case it then captures the main display twice,
once with `SCScreenshotManager` and once as one `SCStream` frame (the path Eyes uses), and compares the
island's rect against a capture taken before launch (mean absolute difference per channel, 0–255).

| Case | Screenshot | Screenshot, Sosia excluded | Stream | Stream, Sosia excluded |
|---|---|---|---|---|
| Default (`sharingType = .none`) | 0 (absent) | 0 | 0.27 (absent) | 0.27 |
| Positive control (`SOSIA_OVERLAY_CAPTURABLE=1`, debug builds only) | 49.8 (visible) | 0 | 49.8 (visible) | 0.27 |

The stream's 0.27 floor is colour conversion, not the island.

Other findings:

- `SCShareableContent` still **lists** Sosia's windows when `sharingType = .none`; only their pixels are
  blank. Eyes must keep excluding Sosia's app in every filter (plan 06), as planned.
- On macOS 26 the status item's window is hosted outside the app: `CGWindowList` shows no window for Sosia's
  pid, and the button's `windowNumber` is `0x100000000`. The log line "ready; status item window …" confirms
  that the item was made.
- `OverlayPanelTests` check the panel settings that click-through and focus rest on: the stage ignores the
  mouse, no panel can become key or main, and every panel is `.nonactivatingPanel`, `.screenSaver` level,
  `.canJoinAllSpaces` and `.fullScreenAuxiliary`. These are settings, not behaviour (`hitTest` returning nil
  doesn't pass clicks to other apps, edge-look.md §2.3); the real clicks are an owner check.
- The island sat at the expected place (centred, 10 pt under the menu bar) on the 2294 × 1432 screen without
  a notch.

## Owner checks

These need a person at the Mac. The agent can't press keys, click, or see the menu bar from here.

- [ ] The menu bar item shows (a waveform), with no Dock icon. Quit works.
- [ ] ⌃Space wakes it (island and blue edge border). Stop, and Esc twice, put it to sleep.
- [ ] Clicking Stop doesn't take focus from the front app. Clicks on the stage reach the app beneath.
- [ ] Full-screen check: put an app in full screen, press ⌃Space, and the island shows above it.

## Risks

- **No signing identity yet.** Ad-hoc builds lose their permissions at every rebuild. Nothing in this plan
  needs a permission except the Esc-Esc monitor, which falls back to the Carbon key.
- **⌃Space can be taken by the system** if input-source switching is on. It's configurable, and the log
  warns.

## Checklist

### Package and tooling
- [x] `Package.swift` with every target in the table, the strict settings, and one test target per library
- [x] A placeholder source file in each empty module, with one passing Swift Testing test in each test target
- [x] `.swift-format` config (2-space indent, 120 columns) and `scripts/lint.sh` (`swift format lint --strict -r Sources Tests`)
- [x] `swift build` and `swift test` pass from a clean checkout
- [x] `.gitignore` covers `.build/`, `build/` and `.swiftpm/` (check)

### Bundle, signing, run
- [x] `Resources/app/Info.plist` with the keys above, passing `plutil -lint`
- [x] `Resources/app/Sosia.entitlements` with audio input; no sandbox (library validation off moves to plan 03)
- [x] `scripts/build-app.sh`: build, assemble, copy bundles, stamp version, pick identity, sign inside out, verify, print requirement
- [x] `scripts/run.sh` and `scripts/quit.sh` (by pid, via `open`)
- [x] Built and launched through `open`; the status item is made (log) and `quit.sh` ends it. The menu bar look is an owner check

### Shell
- [x] `AppDelegate` and the status item menu (Wake, Settings… placeholder, Quit)
- [x] `HotKey` (Carbon) with a configurable combination, and a log warning when symbolic hot key 60 is on
- [x] `StopKeys`: the double-Esc detector (pure, tested), the NSEvent monitors while awake, and the Carbon Esc fallback
- [x] `Permissions`: checks, one-at-a-time asks, Settings pane links, a `Codable` report
- [x] `--diagnose` / `--diagnose-out` prints JSON and exits; checked through `open --args`
- [x] `Settings` (typed UserDefaults) with tested defaults
- [x] `Log` categories and the `~/Library/Logs/Sosia/` folder created on demand
- [x] `Session` state machine (asleep ↔ awake), tested

### Overlay (plain)
- [x] `OverlayPanel` with the exact settings from research §5.1, and the `SOSIA_OVERLAY_CAPTURABLE` debug switch
- [x] `StagePanel` per screen, click-through, rebuilt on screen changes
- [x] `IslandPanel` placement (notch or menu bar, on the screen under the mouse), as a pure function with tests
- [x] `IslandView` (pill, state word, Stop), with `acceptsFirstMouse`
- [x] `Overlay` API subset (`wake`, `sleep`, `setPhase`, `onStop`) with the fades
- [x] Wake path checked on the running app with `--wake` (session awake, panels on screen). The keys themselves are an owner check

### Phase 0 spike 5
- [x] Capture check with ScreenCaptureKit, by screenshot and by `SCStream`: the island is absent with `.none`, and absent with the app excluded (helper script in `scripts/measure/overlay/`)
- [x] Click-through and focus settings checked (`OverlayPanelTests`); the real clicks are an owner check
- [x] Record the results, and the manual checks left for the owner (full-screen app), in this plan

### Close
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [x] Commit and push (no secrets, models or personal data staged)

## Code review — 2026-12-17, against `59bab1f`

The fixed point is `HEAD`: no plan 01 code had been committed, so the diff is the working tree.

### Fixes
- [x] [Correctness] A held Esc counted as "Esc twice" (`StopKeys.swift`): key repeats are ignored
- [x] [Correctness] Esc-Esc was silently dead if the global monitor didn't install: both monitors or neither, else the Carbon Esc fallback, with an error log
- [x] [Correctness] `InstallEventHandler`'s status was ignored (`HotKey.swift`): checked, and `register` throws
- [x] [Correctness] `register` dropped the old shortcut before the new one registered: the new one registers first; re-registering the same combination keeps its ref
- [x] [Correctness] The menu could show a shortcut that doesn't work: the title shows it only when registered and not taken by the system (`updateWakeTitle`)
- [x] [Correctness] The ⌃Space clash check misread a missing or rebound entry: `SystemShortcuts.clash` checks the binding, returns nil when unrecorded, and is tested
- [x] [Correctness, Standards] `SOSIA_OVERLAY_CAPTURABLE` worked in release builds, against SPEC §11: debug builds only
- [x] [Correctness] `disable-library-validation` came before anything needed it: moved to plan 03, with the rpath it also needs
- [x] [Correctness] An old fade-out could order out panels during a newer one: a generation counter
- [x] [Correctness, Spec] Session awake with no screen, so no Stop on screen: `wake` returns false and the session goes back to sleep
- [x] [Spec] The island followed the mouse on screen changes: it stays on its screen while that screen exists
- [x] [Correctness] One new setting would have reset all stored settings: missing keys take defaults, failures are logged, and a test covers it
- [x] [Correctness] `spike5.sh` stopped silently if Sosia was slow to start: it waits up to 5 s and says which case failed
- [x] [Correctness] `run.sh` could bring forward another copy: `open -n`
- [x] [Spec] The island was misplaced under a hidden menu bar: placement falls back to `NSStatusBar.system.thickness` (edge-look.md §5.2), with a test
- [x] [Spec] Capture was only checked with `SCScreenshotManager`: the spike now checks one `SCStream` frame too
- [x] [Spec] "Done means" still claimed the owner checks: marked
- [x] [Spec] The click-through tick overstated what the tests show: reworded
- [x] [Spec] No overlay log category: `Overlay.log` (category `overlay`)
- [x] [Spec] `becomesKeyOnlyIfNeeded` was missing (edge-look.md §2.3): set
- [x] [Spec] `Brain`'s dependencies differed from the sketch without a note: recorded under "Changed while building"
- [x] [Spec] No `NSPrincipalClass`; `--diagnose` lacked the signing requirement: both added
- [x] [Spec] An explicit `SOSIA_SIGN_IDENTITY` could be ignored: it must exist, or the build fails; the doc reference is §2
- [x] [Spec, Standards] The blockquote swallowed the plan 03 sentence: fixed
- [x] [Spec] The roadmap still said "Planned": updated
- [x] [Standards] Untested pure logic: tests for Settings URLs, the diagnose round trip, the clash parsing, Cocoa modifiers and key names
- [x] [Standards] `assumeIsolated` without a reason: comments added in `Overlay.swift`
- [x] [Standards] Duplicated panel list, phase state and menu titles: `allPanels`, one phase on the model, `updateWakeTitle`
- [x] [Standards] Duplicated `pgrep` in the scripts: `scripts/lib.sh`
- [x] [Standards] The spike found the island by a hard-coded height: it takes the smallest Sosia window
- [x] [Standards] Test results named `r1`…`r9`; single-letter names in the spike helper: renamed
- [x] [Standards] Public API nothing outside its module uses: `internal` in `SosiaApp` (bar the entry point), and `OverlayPanel` and `IslandPlacement`
- [x] [Standards] `inputMonitoring` looked unused: commented as diagnose-only
- [x] [Standards] Placeholder comment said "used in logs": corrected
- [x] [Standards] The input-source check sat in `HotKey.swift`: moved to `SystemShortcuts.swift`

### Not fixing
- Esc-Esc under Secure Input (password fields): global monitors get no keys there. The island's Stop still works. Recorded in `StopKeys.arm` for plan 08, which owns the feel of stopping.
- `effort` and `voice` as strings: their values are settled in plans 02 and 04, which can make them enums.
- `DiagnoseReport` uses strings and arrays: it is a JSON output format, read by scripts.
- `.swift-format` has `NeverForceUnwrap` off: tests may force-unwrap (CLAUDE.md), and the lint can't tell compile-time constants. The rule is kept by review.
- `run.sh` can't pass `--env`: only the spike needs it, and it calls `open` itself.
- `Log.folder()` is not called yet: plan 06's action log is its first user.
- `Permissions.request` isn't called yet: plan 05's onboarding asks, one at a time.
- `SosiaApp` lists modules it doesn't import yet: the plan sets up the graph on purpose.
- Four switches on `PermissionKind`: idiomatic for a four-case enum.
- The island is 280 × 40, not 268: plan 07 sizes the real island.
- The stage border repeats the listening colour: plan 07 replaces both.
