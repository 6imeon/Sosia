# Plan 01: foundation — package, app bundle, menu bar, shortcuts, plain overlay

**Date:** 2026-12-17
**Status:** planned.
**Based on:** `docs/research/app-shell.md` (all sections) and `docs/research/edge-look.md` §2.3 and §5 (panels
and placement). SPEC §4, §5, §10 and §13 (Phase 0 spike 5).

## Goal

Sosia runs as a real, signed menu-bar app with no Dock icon. ⌃Space wakes it and shows a plain overlay: a
click-through panel on each screen, and an island under the notch with a Stop button. Esc twice, or Stop, puts
it back to sleep. It knows which permissions it has. Everything later plugs into this.

**Done means:**

- `swift build` and `swift test` pass, with every module target present.
- `scripts/run.sh` builds, signs and launches `Sosia.app`. The menu bar item appears, with no Dock icon.
- ⌃Space shows the island and the stage panels. Esc-Esc or Stop hides them.
- `Sosia --diagnose` prints the permission states as JSON.
- Phase 0 spike 5 is recorded: the panel stays above a full-screen app and is absent from capture.

## Design

### Package

One `Package.swift` at the root. It uses tools 6.2, `.macOS(.v26)` and Swift 6 language mode. Strict
settings: `NonisolatedNonsendingByDefault`, `InferIsolatedConformances`, and warnings as errors.

| Target | Kind | Isolation | Notes |
|---|---|---|---|
| `AudioIO`, `SpeechModels`, `Listener`, `Speaker`, `Brain`, `Eyes`, `Safety` | library | nonisolated (strict) | Empty, with a `Module.swift` placeholder until their plans |
| `Hands`, `Overlay`, `SosiaApp` | library | `defaultIsolation(MainActor.self)` | |
| `Sosia` | executable | main actor | `main.swift` only: starts `SosiaApp` |
| `<Name>Tests` | test, one per library | | Swift Testing |

The dependencies run one way, as the sketch in `app-shell.md` shows. Model files and ONNX Runtime arrive in
plan 03.

### App bundle and signing

- `Resources/app/Info.plist`: bundle id `app.sosia.Sosia`, `LSUIElement`, `LSMinimumSystemVersion` 26.0,
  `NSMicrophoneUsageDescription`, and `NSSpeechRecognitionUsageDescription` (for the plan 03 benchmark).
- `Resources/app/Sosia.entitlements`: `com.apple.security.device.audio-input`, plus
  `com.apple.security.cs.disable-library-validation` (needed for ONNX Runtime's dylib when the signature has no
  Team ID). No sandbox.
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
- **`Settings`:** UserDefaults behind a small typed struct (shortcut, model id, voice). Defaults live in one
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

## Risks

- **No signing identity yet.** Ad-hoc builds lose their permissions at every rebuild. Nothing in this plan
  needs a permission except the Esc-Esc monitor, which falls back to the Carbon key.
- **⌃Space can be taken by the system** if input-source switching is on. It's configurable, and the log
  warns.

## Checklist

### Package and tooling
- [ ] `Package.swift` with every target in the table, the strict settings, and one test target per library
- [ ] A placeholder source file in each empty module, with one passing Swift Testing test in each test target
- [ ] `.swift-format` config (2-space indent, 120 columns) and `scripts/lint.sh` (`swift format lint --strict -r Sources Tests`)
- [ ] `swift build` and `swift test` pass from a clean checkout
- [ ] `.gitignore` covers `.build/`, `build/` and `.swiftpm/` (check)

### Bundle, signing, run
- [ ] `Resources/app/Info.plist` with the keys above, passing `plutil -lint`
- [ ] `Resources/app/Sosia.entitlements` with audio input and library validation off; no sandbox
- [ ] `scripts/build-app.sh`: build, assemble, copy bundles, stamp version, pick identity, sign inside out, verify, print requirement
- [ ] `scripts/run.sh` and `scripts/quit.sh` (by pid, via `open`)
- [ ] Built and launched: no Dock icon, the menu bar item shows, and Quit works

### Shell
- [ ] `AppDelegate` and the status item menu (Wake, Settings… placeholder, Quit)
- [ ] `HotKey` (Carbon) with a configurable combination, and a log warning when symbolic hot key 60 is on
- [ ] `StopKeys`: the double-Esc detector (pure, tested), the NSEvent monitors while awake, and the Carbon Esc fallback
- [ ] `Permissions`: checks, one-at-a-time asks, Settings pane links, a `Codable` report
- [ ] `--diagnose` / `--diagnose-out` prints JSON and exits; checked through `open --args`
- [ ] `Settings` (typed UserDefaults) with tested defaults
- [ ] `Log` categories and the `~/Library/Logs/Sosia/` folder created on demand
- [ ] `Session` state machine (asleep ↔ awake), tested

### Overlay (plain)
- [ ] `OverlayPanel` with the exact settings from research §5.1, and the `SOSIA_OVERLAY_CAPTURABLE` debug switch
- [ ] `StagePanel` per screen, click-through, rebuilt on screen changes
- [ ] `IslandPanel` placement (notch or menu bar, on the screen under the mouse), as a pure function with tests
- [ ] `IslandView` (pill, state word, Stop), with `acceptsFirstMouse`
- [ ] `Overlay` API subset (`wake`, `sleep`, `setPhase`, `onStop`) with the fades
- [ ] ⌃Space wakes it; Stop and Esc-Esc put it to sleep (checked on the running app)

### Phase 0 spike 5
- [ ] Capture check with ScreenCaptureKit: the island is absent with `.none`, and absent with the app excluded (helper script in `scripts/measure/overlay/`)
- [ ] Click-through and focus checks
- [ ] Record the results, and the manual checks left for the owner (full-screen app), in this plan

### Close
- [ ] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push (no secrets, models or personal data staged)
