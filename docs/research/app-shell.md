# Research: the app shell, build and packaging

**Date:** 2026-12-17
**Status:** research done. A throwaway proof was built, signed, launched and quit from the terminal (§1). Needs the owner's choice of signing route (§2) before Phase 1.
**Covers:** package shape, `.app` assembly, signing and permissions, menu-bar agent, global shortcut and Esc-Esc, the overlay panel, permission onboarding, logging and settings, tooling. SPEC §4, §5, §10, §11, §13.

## Summary

- **One Swift package, one target per box, plus an executable.** No Xcode project. `swift build -c release`, then a shell script assembles `Sosia.app`, copies the resource bundles, and signs it. Proven on this Mac (§1).
- **`Bundle.module` works in a hand-assembled app** as long as the script copies every `<Package>_<Target>.bundle` into `Contents/Resources/`. In release builds there is no fallback to the build folder; a missing bundle is a crash at first use (§1.3).
- **Build output moved.** With Xcode 27's toolchain, release products are in `.build/out/Products/Release`, not `.build/release`. Scripts must ask `swift build --show-bin-path` (§1.2).
- **No code-signing identity on this Mac** (none at all, valid or not). Ad-hoc signing works, but the designated requirement is the cdhash, which changed on every rebuild in the proof. macOS then forgets Microphone, Screen Recording and Accessibility each build (§2).
- **Recommendation for signing:** a self-signed "Code Signing" certificate in the login keychain, made once by the owner. It gives a stable requirement, so permissions survive rebuilds. A free Apple Development certificate from Xcode is the alternative (§2.3).
- **Hardened runtime blocks our own dylibs** when there is no Team ID. Verified: an ad-hoc signed dylib failed to load ("different Team IDs"). It loaded once `com.apple.security.cs.disable-library-validation` was added. This matters for ONNX Runtime if it ships as a dylib (§2.4).
- **Launch with `open`, never by running the binary.** Run from the terminal, the app inherits the terminal's permissions; via `open` it is its own app. Verified: Screen Recording read `true` from the terminal and `false` for the app via `open` (§2.5).
- **Menu bar:** AppKit `NSStatusItem` and an `NSApplicationDelegate`, with `LSUIElement` plus `.accessory`. SwiftUI only inside views (§3).
- **⌃Space:** Carbon `RegisterEventHotKey`. No permission needed; registration returned `noErr` in the proof. On this Mac the input-source shortcuts are switched off, so ⌃Space is free (§4).
- **Esc twice:** an `NSEvent` global key monitor, installed only while awake. It needs Accessibility, which Sosia needs anyway, so no extra Input Monitoring prompt (§4.2).
- **Overlay:** borderless `.nonactivatingPanel` at `.screenSaver` level, joins all Spaces. Split into a click-through edge panel per screen and a separate small interactive island panel (§5).
- **Hidden from capture — verified on macOS 26.6.2.** A ScreenCaptureKit display capture did **not** contain a `sharingType = .none` panel; the same panel with `.readOnly` was captured. Excluding the app in `SCContentFilter` also hid it. Forum reports say `.none` is unreliable on macOS 15+, so use both (§5.4).
- **Monthly Screen Recording re-confirm** cannot be avoided by a personal app. The only escapes are an Apple-granted entitlement for screen-sharing products and an MDM key (§6.3).
- **Tooling:** `swift format` is bundled with the toolchain and works. Swift Testing works under plain `swift test` with Xcode 27. Swift 6.2 settings (`defaultIsolation(MainActor.self)` and friends) compile with Swift 6.4. No SwiftLint needed (§8).

## 1. Project shape

### 1.1 Package, not an Xcode project

An Xcode project (even generated with XcodeGen or Tuist) adds a tool and a file the agent cannot easily read or merge. `xcodebuild` works from the terminal, but nothing here needs it. Lathe already ships this way: a SwiftPM package plus a script that writes `Info.plist` and signs (`~/Downloads/lathe/scripts/bundle.mjs`).

SPEC §5 says "Swift packages, one per box". One package with one target per box meets the aim ("each can be built and tested alone"): `swift build --target Listener`, `swift test --filter ListenerTests`. Separate packages would add `Package.swift` files and local path dependencies for no gain.

The only things SwiftPM cannot do are the bundle wrapper, `Info.plist`, entitlements and signing. A 40-line script does those.

### 1.2 The proof

Built in `/private/tmp/claude-501/s/498792260002/scratchpad/shell/`:

- `Package.swift`: tools 6.2, `.macOS(.v26)`, Swift 6 language mode. Library `Overlay` with a processed resource, executable `SosiaProbe`, test target using Swift Testing.
- The app: `.accessory` policy, an `NSStatusItem`, an `OverlayPanel` (borderless, non-activating, `.screenSaver`, `sharingType = .none`) hosting a SwiftUI view, a Carbon hot key, and a report of permission states written to a file.
- `build-app.sh`: `swift build -c release`, assemble `build/SosiaProbe.app`, copy `Info.plist` and `*.bundle`, `plutil -lint`, `codesign --force --options runtime --entitlements … --sign -`, `codesign --verify --strict`.
- Launched with `open --env PROBE_OUT=… build/SosiaProbe.app`, found by `pgrep -f <full path to Contents/MacOS/SosiaProbe>`, quit with `kill <pid>`.

Results:

| Check | Result |
|---|---|
| `swift build -c release` | 7 s cold, under 1 s warm |
| `swift test` (Swift Testing) | passes, no extra flags |
| Bundle id seen by the app | `app.sosia.probe` |
| Activation policy | accessory (no Dock icon) |
| `Bundle.module` resource | loaded from `Contents/Resources/SosiaProbe_Overlay.bundle` |
| `codesign --verify --strict` | valid, satisfies its designated requirement |
| `RegisterEventHotKey` | `noErr` |
| Panel | window level 1000, sharing state 0 (none) |
| `os.Logger` | visible with `/usr/bin/log show --info --predicate 'subsystem == "app.sosia.probe"'` |
| Quit by pid | clean, nothing left running |

Release products land in `.build/out/Products/Release/` with this toolchain (the newer build engine). Always use `swift build -c release --show-bin-path`.

Note for scripts: in zsh, `log` is a shell builtin. Call `/usr/bin/log`.

### 1.3 `Bundle.module` in a hand-assembled bundle

The generated accessor looks in three places, in order: `Bundle.main.resourceURL`, the framework bundle containing the code, and `Bundle.main.bundleURL`. Only in debug builds does it also honour `PACKAGE_RESOURCE_BUNDLE_PATH`. If none has `<Package>_<Target>.bundle`, it calls `fatalError`.

So:

- The script must copy **every** `*.bundle` from the bin path into `Contents/Resources/`. Verified.
- `swift test` and `swift run` still work, because the bundles sit next to the binaries there.
- codesign seals the nested bundles as resources; `--verify --strict` passed.
- Use `.copy("Models")` rather than `.process` for model files, so they are not touched.
- Do not put Parakeet (about 670 MB) in a SwiftPM resource. Download it on first run to `~/Library/Application Support/Sosia/Models/`. Silero VAD (2 MB) and Smart Turn (8.7 MB) can be resources.

## 2. Signing so macOS keeps permissions

### 2.1 What is on this Mac

`security find-identity -v -p codesigning`: **0 valid identities**. Without `-v`, also none. So no Apple Development, Developer ID or self-signed identity exists today.

### 2.2 Ad hoc and TCC

With `--sign -`, the designated requirement is `cdhash H"…"`. In the proof it changed on each rebuild. TCC stores that requirement with each grant. A new build no longer matches, so:

- prompts come back after every build;
- System Settings may still show the old entry switched on while the app is refused. The fix is to remove the stale entry or run `tccutil reset <service> <bundle id>` (an owner action; the agent must not do it).

Ad hoc is fine for code that needs no permission (tests, the overlay alone). It is poor for the voice loop and useless for Accessibility, which must be re-granted by hand in System Settings each build.

### 2.3 Options for a stable identity

**A. Self-signed certificate (recommended for now).** No Apple account needed. The owner does this once (the agent must not):

1. Keychain Access → Certificate Assistant → Create a Certificate…
2. Name: `Sosia Local Signing`. Identity Type: Self-Signed Root. Certificate Type: Code Signing. Create.
3. Build with `scripts/build-app.sh` and the identity named by `SOSIA_SIGN_IDENTITY` (default `Sosia Local Signing`).
4. The first `codesign` shows a keychain prompt for the private key. Click **Always Allow**, or the agent's later builds will hang on a dialog no one sees.
5. If `codesign` refuses the certificate as untrusted, open it in Keychain Access and set Code Signing to Always Trust.

The requirement then reads like `identifier "app.sosia.Sosia" and certificate leaf = H"…"`. It is the same for every build, so grants survive. The certificate has no Team ID, so §2.4 applies.

**B. Free Apple Development certificate.** Sign in with an Apple ID in Xcode → Settings → Accounts → Manage Certificates → add Apple Development. It is valid for a year and has a (personal) Team ID, so our own dylibs pass library validation if signed with it too. Costs one GUI visit and an Apple ID in Xcode. No provisioning profile is needed for our entitlements.

**C. Paid Developer ID.** Needed only for notarisation and handing the app to others. SPEC §13 Phase 5 defers this.

The build script should pick, in order: `SOSIA_SIGN_IDENTITY` if set, else the self-signed name if present, else ad hoc with a loud warning that permissions will reset.

### 2.4 Hardened runtime and library validation (verified)

The hardened runtime turns on library validation. Tested in the proof:

| Signing of app and dylib | `dlopen` of `Contents/Frameworks/libx.dylib` |
|---|---|
| Both ad hoc, hardened runtime | refused: "mapping process and mapped file (non-platform) have different Team IDs" |
| Both ad hoc, hardened runtime + `com.apple.security.cs.disable-library-validation` | loaded |
| Both ad hoc, no hardened runtime | loaded |

A self-signed identity also has no Team ID, so the same rule applies. Therefore, if ONNX Runtime (or anything else) is a dylib, either sign with option B, or add `disable-library-validation`. For a personal prototype the entitlement is the simple answer. A static library avoids the question entirely.

Under the hardened runtime, the microphone also needs `com.apple.security.device.audio-input`. Without it, capture fails silently.

Sign inside out: helpers (Phonon), then `Contents/Frameworks/*`, then the app. Do not use `--deep`.

### 2.5 Who owns the permission

macOS gives the grant to the "responsible" process. Run as `build/Sosia.app/Contents/MacOS/Sosia` from a terminal, the app borrows the terminal's grants. In the proof, the terminal context read Screen Recording `true` and Input Monitoring `true`, while the same code launched with `open` read `false` for both. Always launch with `open` (pass test settings with `open --env KEY=VALUE`), so prompts and grants belong to Sosia and match what the owner will see.

## 3. Menu-bar agent

- `LSUIElement = true` in `Info.plist` and `NSApp.setActivationPolicy(.accessory)` at start. Both verified: no Dock icon, no app menu.
- Use AppKit for the shell: `NSApplicationDelegate`, `NSStatusItem` with an `NSMenu` (Wake, Settings…, Quit). `main.swift` calls `NSApplication.shared.run()`.
- SwiftUI `MenuBarExtra` works, but opening a `Settings` scene from an accessory app needs activation workarounds. Hot keys, panels and event monitors are AppKit anyway. Keep SwiftUI for views, hosted in `NSHostingView`.
- Settings window: an `NSWindow` with an `NSHostingController`, shown with `NSApp.activate()` first, because accessory apps do not come forward on their own. Minimal: shortcut, voice, brain path, permission status.
- Launch at login: `SMAppService.mainApp.register()` later. It wants the app in `/Applications`, so leave it until Phase 5.

## 4. Shortcuts

### 4.1 Wake: ⌃Space

- `RegisterEventHotKey` from Carbon (`Carbon.HIToolbox`). It needs **no** permission and works while other apps are frontmost. Verified: returns `noErr`.
- The hot key is consumed, so the frontmost app never sees it. That is what we want for wake.
- Conflict: macOS binds ⌃Space to "Select the previous input source" when more than one input source exists. On this Mac both input-source shortcuts are **switched off**, so ⌃Space is free. When the system binding is on, the system takes the key first and our hot key never fires, with no error. Make the shortcut configurable, and say in Settings if the system binding is on (read `com.apple.symbolichotkeys`, key 60).
- Reported for macOS 15 and later: hot keys whose only modifiers are Option, or Option+Shift, are refused. Do not offer those in the picker.
- A `CGEventTap` would also work but needs Accessibility. No reason to use it for wake.

### 4.2 Stop: Esc twice within a second

Options, while awake only:

| Route | Permission | Consumes Esc? |
|---|---|---|
| `NSEvent.addGlobalMonitorForEvents(matching: .keyDown)` plus a local monitor | Accessibility (Apple: key events are only delivered to trusted apps) | No |
| Listen-only `CGEventTap` | Input Monitoring (`CGPreflightListenEventAccess`), or Accessibility in practice | No |
| Carbon hot key on Esc | None | Yes: the frontmost app loses Esc while it is registered |

Recommend the `NSEvent` monitor. Sosia needs Accessibility for Hands anyway, so this adds no prompt; Input Monitoring is never asked for. Before Accessibility is granted, fall back to the Carbon hot key on Esc while awake; it is short-lived and the Stop control is on screen. Remove the monitor when going idle.

Note: a listen-only event tap for key events asks for Input Monitoring the first time it is created. Avoid creating one by accident.

### 4.3 When Sosia presses its own shortcut (plan 41, 21 December 2026)

The owner found that Blender uses ⌃Space too (it fills the window with the area under the pointer). When Sosia
pressed it there, Sosia put itself to sleep and stopped.

| Finding | Detail |
|---|---|
| Why | A key registered with `RegisterEventHotKey` goes to the app that registered it, whoever sent it. Sosia's own key events carry its marker, but the hot key callback gets a hot key event, not the key event, so it can't tell. The front app never sees the key. |
| Any app | Any app's shortcut can be the same as Sosia's wake shortcut, which the owner can change, or Esc when the stop keys fall back to a hot key. |
| Fix | Before Sosia presses a key that is one of its own shortcuts, it takes that shortcut off, presses the key, and puts it back once the press has reached an app. The key reaches the front app, as a person's press would if Sosia weren't running. |
| Knowing the press arrived | A press posted at the HID tap is queued for the window server, which checks shortcuts as it works through the queue; a busy window server or a slow event tap can hold it. A fixed wait would be a guess. Sosia's own presses carry its marker, and a global key monitor sees a press once it reaches an app, past the shortcut check. Sosia waits for that, up to 1 s. |
| Stop | Stop and the owner's input are checked again after the shortcut is set aside, so nothing is pressed after them. A cancelled turn still waits for a press already sent before the shortcut comes back. |
| Where | Every key Sosia presses: `EventSynth.keys` (the `key` tool, the computer tool's keys, the whiteboards' keys and paste) and the Return and Tab in typed text. Other typed characters carry no key code a shortcut can use. |
| Other keys | A list of Sosia's shortcuts behind a lock tells them apart without a wait. |
| Risk | While a shortcut is aside, the owner's own press of it goes to the app. If the shortcut won't register again, the failure is logged and it stays off until Sosia starts again. |

### 4.4 Mute: ⌃⌥M (plan 44, 21 December 2026)

The owner asked for a shortcut to mute and unmute. Mute already exists as the island's microphone button: muted,
the listener drops what it has heard and hears nothing more, until it is pressed again or Sosia sleeps.

| Question | Finding |
|---|---|
| Route | The same Carbon hot key as wake (§4.1): no permission, works over any app. |
| Which keys | ⌃⌥M. `com.apple.symbolichotkeys` on this Mac has no shortcut on M. ⌃M is Return in terminals; ⌃⌥Space selects the next input source; ⌘⇧M and ⌘D are mute in call apps, which Sosia must not take. M says mute. |
| When | Only while awake. Asleep the microphone is off, and dozing has no Mute on the island (plan 37). A hot key is consumed, so registering it only while awake leaves ⌃⌥M to the front app the rest of the time, as the stop keys do with Esc (§4.2). |
| Sosia pressing it | A registered hot key joins Sosia's own shortcuts, so plan 41 sets it aside when Sosia presses ⌃⌥M in an app (§4.3). |
| Your input wins | The input watch is a listen-only tap and sees the key, so ⌃⌥M while Sosia acts pauses the step, like any key of the owner's (SPEC §11). That stays. |
| Taken | If another app registered ⌃⌥M first, registering fails. The failure is logged and Settings says so. |

## 5. The overlay panel

### 5.1 Panel settings (verified on the proof)

```swift
final class OverlayPanel: NSPanel {
  init(frame: NSRect, interactive: Bool) {
    super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
               backing: .buffered, defer: false)
    isFloatingPanel = true
    level = .screenSaver                       // 1000: above the menu bar and full-screen apps
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    backgroundColor = .clear; isOpaque = false; hasShadow = false
    hidesOnDeactivate = false
    sharingType = .none
    ignoresMouseEvents = !interactive
  }
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
```

`.statusBar` (25) sits below menus and some system UI. `.screenSaver` is the safe choice for an always-on-top edge. Showing it above a full-screen app was **not** tested in the proof; check it in Phase 0 spike 5.

### 5.2 Clickable only on its own controls

`ignoresMouseEvents` applies to a whole window. Two ways round it:

1. **Separate panels (recommended).** One fully click-through edge panel per screen. One small island panel (orb, words, Stop, the confirm row) with `ignoresMouseEvents = false`. Each window is either all click-through or all clickable, so there is no hit-testing to get wrong.
2. Toggle `ignoresMouseEvents` from a mouse-moved monitor. It works but lags and flickers at the edges.

For the island: being non-activating, a click on Stop does not take focus from the user's app. Override `acceptsFirstMouse(for:)` to return `true` in the hosting view so the first click acts. The ghost pointer can be its own tiny click-through panel, moved by Hands.

### 5.3 Displays and the notch

- One edge panel per `NSScreen`. Rebuild on `NSApplication.didChangeScreenParametersNotification`.
- Notch: `screen.safeAreaInsets.top > 0`. `auxiliaryTopLeftArea` and `auxiliaryTopRightArea` are the strips either side; the notch is between them. Put the island just below `frame.maxY - safeAreaInsets.top`, centred.
- No notch (this Mac's main screen reported `top = 0` and no auxiliary areas): put the island under the menu bar, at `visibleFrame.maxY`.
- Island goes on the screen with the mouse when woken (`NSEvent.mouseLocation`).

### 5.4 Keeping Sosia out of its own screenshots (verified)

Test: the proof's panel was filled with magenta. A separate process with Screen Recording took ScreenCaptureKit captures (`SCScreenshotManager`, display filter) of only the panel's area:

| Panel `sharingType` | Display capture, nothing excluded | Display capture, Sosia's app excluded |
|---|---|---|
| `.readOnly` (control) | panel visible (100% magenta) | hidden |
| `.none` | hidden (background only) | hidden |

The window still appears in `SCShareableContent.windows` either way. So on macOS 26.6.2, `.none` is honoured for display capture by ScreenCaptureKit. Developer forum threads report it ignored on macOS 15.4 and later in some cases (for example QuickTime recordings). Recommendation: set `sharingType = .none` **and** build every Eyes filter as `SCContentFilter(display:excludingApplications: [our SCRunningApplication], exceptingWindows: [])`. Not tested: an `SCStream` (as opposed to a screenshot) and capture of a single window.

### 5.5 SwiftUI in the panel

`contentView = NSHostingView(rootView: …)` works (the proof used it). Keep state in an `@Observable` main-actor model the shell owns. The orb can be a SwiftUI `.layerEffect` shader or an `MTKView` inside the island; either hosts the same way.

## 6. Permissions onboarding

### 6.1 Check and request

| Permission | Check (no prompt) | Ask | Note |
|---|---|---|---|
| Microphone | `AVCaptureDevice.authorizationStatus(for: .audio)` | `AVCaptureDevice.requestAccess(for: .audio)` | Needs `NSMicrophoneUsageDescription` and, with hardened runtime, the audio-input entitlement |
| Screen Recording | `CGPreflightScreenCaptureAccess()` | `CGRequestScreenCaptureAccess()` once; after a "no", only System Settings | The first `SCShareableContent` call also prompts. Takes effect after relaunch in many cases |
| Accessibility | `AXIsProcessTrusted()` | `AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt: true])` | No callback. Poll once a second while the onboarding view is open |
| Input Monitoring | `CGPreflightListenEventAccess()` | not needed (§4.2) | |

All checks in the first column were called in the proof and did not prompt.

Ask each when first needed (SPEC §11): microphone on first wake, Screen Recording on the first "look", Accessibility on the first action or when Esc-Esc is first armed. Show one line of why, then the system prompt or a button that opens Settings.

### 6.2 System Settings links

Open with `NSWorkspace.shared.open(URL(string: …)!)`:

- `x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone`
- `x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture`
- `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`

These are the long-standing forms and are still widely used. Not opened in this research (it would change what is on screen); check on macOS 26 in the onboarding plan.

### 6.3 macOS 15 and 26 changes

- Since macOS 15, apps with Screen Recording get a periodic "continue to allow" prompt, now monthly. No source confirms a change in macOS 26, so assume it still applies.
- Ways out exist only for others: `com.apple.developer.persistent-content-capture` (Apple-granted, for screen-sharing products) and the MDM key `forceBypassScreenCaptureAlert` (managed Macs; reports of partial effect). Neither fits a personal prototype. Accept the monthly prompt.
- A forum report says that from macOS 26.1, plain executables no longer appear in the Screen Recording list; a proper `.app` bundle is needed. Another reason to always run the bundle.
- Ad hoc builds make it far worse: every rebuild is a new app to TCC.

## 7. Logging and settings

- `os.Logger(subsystem: "app.sosia.Sosia", category: …)`, one category per box: `audio`, `listener`, `speaker`, `brain`, `eyes`, `hands`, `safety`, `overlay`, `app`. Mark user text and screen text `privacy: .private`. The agent reads logs with `/usr/bin/log stream --level info --predicate 'subsystem == "app.sosia.Sosia"'`.
- Action log (SPEC §11): JSON lines at `~/Library/Logs/Sosia/actions.jsonl` (one object per action: time, app, target, action, result, reason). `~/Library/Logs` shows in Console.app. Roll at 10 MB.
- Other data: `~/Library/Application Support/Sosia/` for models, the Phonon voice, and caches.
- Settings: `UserDefaults.standard` behind a small typed `Settings` struct in `App`. Keys: shortcut, brain path, model, voice, look.
- Secrets later: Keychain generic password (`kSecClassGenericPassword`, service `app.sosia.Sosia`, account `anthropic-api-key`). Not needed for Path A.
- A `--diagnose` switch that prints bundle id, signing requirement, permission states and screen layout as JSON, then quits. The agent can check state without the GUI, as the proof did.

## 8. Tooling

- **swift-format** ships with the toolchain: `swift format lint --strict --recursive Package.swift Sources Tests`. Works (it flagged import order and line length in the proof). Commit a `.swift-format` file (for example 2-space indent, 120 columns). Lathe uses the same command.
- **SwiftLint**: not needed. If wanted later, 0.65.1 (published 2026-08-21) meets the "≥7 days old, pinned exactly" rule. It would add a dependency for little over swift-format.
- **Tests**: Swift Testing (`import Testing`, `@Test`, `#expect`) runs under `swift test` with Xcode 27, no flags (Lathe needed a plugin-path flag only with the Command Line Tools). Use XCTest only where Swift Testing lacks something, such as `measure` blocks.
- **Concurrency**: `swiftLanguageModes: [.v6]` gives full strict checking. For UI targets (`Overlay`, `App`, probably `Hands`), add `.defaultIsolation(MainActor.self)`. All targets: `.enableUpcomingFeature("NonisolatedNonsendingByDefault")`, `.enableUpcomingFeature("InferIsolatedConformances")`, `.treatAllWarnings(as: .error)`. All verified to compile with Swift 6.4 and tools 6.2. Audio and model targets stay nonisolated by default; real-time audio callbacks must not touch actors.

## Recommendations for the plan

### Repository layout

```
Package.swift
.swift-format
Sources/
  AudioIO/ SpeechModels/ Listener/ Speaker/ Brain/ Eyes/ Hands/ Safety/ Overlay/
  SosiaApp/          # library: AppDelegate, status item, shortcuts, permissions, settings
  Sosia/main.swift   # executable: three lines that start SosiaApp
Tests/
  <Box>Tests/        # one per library target, Swift Testing
Resources/app/
  Info.plist
  Sosia.entitlements
scripts/
  build-app.sh       # build, assemble, sign → build/Sosia.app
  run.sh             # build-app, quit any running copy by pid, open, print pid
  quit.sh            # pgrep by full path, kill
  lint.sh            # swift format lint --strict
build/               # git-ignored output
```

Keep the `App` box as a library (`SosiaApp`) so it can be tested; the executable stays tiny.

### Package.swift sketch

```swift
// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .treatAllWarnings(as: .error),
]
let ui = strict + [.defaultIsolation(MainActor.self)]

let package = Package(
  name: "Sosia",
  platforms: [.macOS(.v26)],
  targets: [
    .target(name: "AudioIO", swiftSettings: strict),
    .target(name: "SpeechModels", resources: [.copy("Models")], swiftSettings: strict),
    .target(name: "Listener", dependencies: ["AudioIO", "SpeechModels"], swiftSettings: strict),
    .target(name: "Speaker", dependencies: ["AudioIO"], swiftSettings: strict),
    .target(name: "Safety", swiftSettings: strict),
    .target(name: "Eyes", swiftSettings: strict),
    .target(name: "Hands", dependencies: ["Safety"], swiftSettings: ui),
    .target(name: "Brain", dependencies: ["Eyes", "Hands", "Safety"], swiftSettings: strict),
    .target(name: "Overlay", swiftSettings: ui),
    .target(name: "SosiaApp",
            dependencies: ["AudioIO", "Listener", "Speaker", "Brain", "Eyes", "Hands", "Safety", "Overlay"],
            swiftSettings: ui),
    .executableTarget(name: "Sosia", dependencies: ["SosiaApp"], swiftSettings: ui),
    .testTarget(name: "ListenerTests", dependencies: ["Listener"]),
    // … one test target per library
  ],
  swiftLanguageModes: [.v6]
)
```

ONNX Runtime is added by the SpeechModels plan. Prefer a static build; if it is a dylib, see §2.4.

### Info.plist keys

`CFBundleIdentifier` (`app.sosia.Sosia`, see open questions), `CFBundleName`, `CFBundleDisplayName`, `CFBundleExecutable` (`Sosia`), `CFBundlePackageType` (`APPL`), `CFBundleShortVersionString`, `CFBundleVersion`, `LSMinimumSystemVersion` (`26.0`), `LSUIElement` (`true`), `NSHighResolutionCapable` (`true`), `NSPrincipalClass` (`NSApplication`), `NSMicrophoneUsageDescription`. Add `NSSpeechRecognitionUsageDescription` if Apple's recogniser is benchmarked, and `NSAppleEventsUsageDescription` only if Hands ever sends Apple events. Screen Recording and Accessibility have no usage-string keys.

### Entitlements

```xml
<key>com.apple.security.device.audio-input</key><true/>
<!-- only while signing without a Team ID and loading our own dylibs: -->
<key>com.apple.security.cs.disable-library-validation</key><true/>
```

No `com.apple.security.app-sandbox`.

### build-app.sh steps

1. `set -euo pipefail`. `swift build -c release`. `BIN=$(swift build -c release --show-bin-path)`.
2. `rm -rf build/Sosia.app`; make `Contents/MacOS`, `Contents/Resources`, `Contents/Frameworks`, `Contents/Helpers`.
3. Copy `$BIN/Sosia`, `Resources/app/Info.plist`, every `$BIN/*.bundle` into `Contents/Resources/`, any dylibs into `Frameworks`, the Phonon helper into `Helpers`. Stamp the version with `plutil -replace`.
4. `plutil -lint` the plist.
5. Pick the identity (`SOSIA_SIGN_IDENTITY`, else `Sosia Local Signing` if `security find-identity -p codesigning` lists it, else `-` with a warning).
6. Sign inside out: Helpers and Frameworks with `--options runtime`, then the app with `--options runtime --entitlements Resources/app/Sosia.entitlements`.
7. `codesign --verify --strict --verbose=2`; print `codesign -d -r-` so a changed requirement is visible.

`run.sh`: build, quit the old copy by pid (`pgrep -f "$PWD/build/Sosia.app/Contents/MacOS/Sosia"`), `open build/Sosia.app` (with `--env` for test switches), wait, print the new pid. Never run the binary directly (§2.5).

### Order of work

1. Package skeleton with all targets empty, `.swift-format`, `lint.sh`, a passing Swift Testing test in each target.
2. `build-app.sh`, `run.sh`, `quit.sh`; app starts as an accessory with a status item and Quit; `--diagnose` prints JSON.
3. Ask the owner to create the self-signed certificate (§2.3 A) and click Always Allow once. Until then, ad hoc.
4. Carbon ⌃Space wake, configurable, with a check for the system input-source binding.
5. Overlay: edge panel per screen, island panel, notch placement, Stop button. Phase 0 spike 5: check above a full-screen app, and capture exclusion with an `SCStream`.
6. Permission model and onboarding views; System Settings links checked on macOS 26.
7. Esc-Esc via the `NSEvent` monitor, with the Carbon fallback.
8. Logger categories, action log file, settings store.
9. Later (Phase 5): launch at login, Keychain, Developer ID if it is ever handed to others.

## Open questions

- Bundle id. `app.sosia.Sosia` follows Lathe's pattern. Does the owner want a different reverse-DNS prefix? It must not change once permissions are granted.
- Signing route: self-signed (A, no account) or a free Apple Development certificate (B, Apple ID in Xcode)? Both need one manual step by the owner.
- ONNX Runtime packaging (static or dylib) decides whether `disable-library-validation` is needed. For the SpeechModels research.
- Not verified here: the panel above a full-screen app; `sharingType = .none` against an `SCStream` (only screenshots tested); the System Settings URLs on macOS 26; ⌃Space behaviour when the system input-source binding is on; whether the monthly Screen Recording prompt is unchanged in macOS 26.
- Whether SpeechAnalyzer (if adopted) needs Speech Recognition permission and its usage string.

## Sources

- Lathe build script: `~/Downloads/lathe/scripts/bundle.mjs`; Lathe test runner: `~/Downloads/lathe/scripts/swift-test.mjs`.
- Proof: `/private/tmp/claude-501/s/498792260002/scratchpad/shell/` (throwaway).
- [On macOS 15.4+, NSWindow with sharing none still captured by ScreenCaptureKit](https://developer.apple.com/forums/thread/792152)
- [Detecting or restricting ScreenCaptureKit capture of a specific app's windows](https://developer.apple.com/forums/thread/859592)
- [ScreenCaptureKit sample initially omits application with NSWindowSharingNone](https://developer.apple.com/forums/thread/808016)
- [Plain executables do not appear under Screen & System Audio Recording on macOS 26.1](https://developer.apple.com/forums/thread/807898)
- [Apple shifts Sequoia permission requests to monthly (TidBITS)](https://tidbits.com/2024/08/19/apple-reduces-excessive-sequoia-permission-requests-shifts-to-monthly)
- [App is requesting to bypass the system private window picker](https://developer.apple.com/forums/thread/765103)
- [Monthly TCC prompts, macOS 15 (Jamf community)](https://community.jamf.com/t5/jamf-pro/monthly-tccc-prompts-macos-v15/m-p/331604)
- [Why isn't my app required to get permission for input monitoring?](https://developer.apple.com/forums/thread/122492)
- [Problem with event tap permission in Sequoia](https://developer.apple.com/forums/thread/758554)
- [SwiftLint releases](https://github.com/realm/SwiftLint/releases)
