# Research: Eyes (seeing), Hands (acting) and Safety

**Date:** 2026-12-17
**Status:** research done; design ready for a plan. Nothing was measured against real apps yet, because the host
process (VS Code, which runs Claude Code) does not have Accessibility permission. See §13 for what was checked.
**Covers:** SPEC §7.4 (tools), §8 (eyes and hands), §9 (speed), §11 (safety), §12 (fixture app), §13 Phase 0
item 4 and open question 5 (which apps). Machine: macOS 26.6.2, Apple M3 Pro, Swift 6.4, Xcode 27 (macOS 27
SDK; deployment target must stay 26).

## Summary

- **Accessibility tree first works as the SPEC says**, with one batched call per element
  (`AXUIElementCopyMultipleAttributeValues`), a short messaging timeout, caps on depth, nodes and children, and
  pruning of empty groups. Expect 50–150 lines for a normal window, about 10–15 tokens a line.
- **All AX work runs on one actor with its own serial queue.** `AXUIElement` is not `Sendable` in the Swift 6.4
  SDK (checked), so elements never leave that actor. Everything else sees plain value types and short ids.
- **One coordinate space for the model.** Snapshot frames, screenshot pixels and tool coordinates should all use
  the same "display image space": screen points, scaled down only when a display is wider than 1,568 points. On
  the built-in 14-inch display (1,512 × 982 points) that is plain screen points, scale 1.0.
- **Screenshots:** Opus 5.5 is in the high-resolution image tier (long edge up to 2,576 px, at most 4,784 image
  tokens; cost is `ceil(w/28) × ceil(h/28)`). A 1,512 × 982 frame costs about 1,944 tokens; 1,280 × 831 about
  1,380. Downscale plus JPEG encode takes under 10 ms on this Mac (synthetic test).
- **SPEC correction:** `NSWindow.sharingType = .none` no longer hides a window from ScreenCaptureKit on macOS 15
  and later (developer forum reports, one on 26.3.1). Hide the overlay by excluding Sosia's own app in the
  `SCContentFilter` instead. Keep `sharingType = .none` too, for older capture paths.
- **Synthetic events** use a private `CGEventSource` whose `userData` carries a Sosia marker. The listen-only
  event tap uses that marker to tell our events from yours. Turn off the source's local-event suppression, or
  your own mouse and keys are muted for 0.25 s after each synthetic event.
- **Permissions:** Accessibility covers reading the tree, AX actions and posting events. A listen-only event tap
  needs Input Monitoring. Screen frames need Screen Recording, with a reminder prompt about monthly (a Sequoia
  behaviour; not confirmed for Tahoe). On this Mac the host has Screen Recording and Input Monitoring but not
  Accessibility.
- **Safety gate** is a pure, table-driven function on a proposed action: target role, label, app and keys in, a
  verdict out (`allow`, `confirm`, `block`). It never types into a secure field, refuses to type while Secure
  Event Input is on, and binds a confirmation to one exact action.
- **Confirm uses a key panel, not a tap.** A non-activating `NSPanel` can become key without activating Sosia,
  so Return and Esc reach the confirm row while the target app keeps its state. Only real (hardware) key events
  count.
- **Apps to test** (proposal for the owner): Finder, Mail, Safari, Google Chrome, Messages, Notes, Calendar,
  System Settings, Visual Studio Code (Electron) and Spotify (Chromium-based). All ten are installed here.
- **A fixture app** with a known tree (text field, secure field, Send, Delete, checkbox, pop-up, table, an
  unlabelled icon button, and a status label that echoes each action) compiles as a 90-line AppKit file.

## 1. Accessibility snapshot (`ui_snapshot`)

### 1.1 Where to start

1. Find the target app. Prefer `NSWorkspace.shared.frontmostApplication` (no IPC, cheap). Fall back to the
   system-wide element's `AXFocusedApplication`. Never snapshot Sosia itself.
2. Make the app element with `AXUIElementCreateApplication(pid)` and set
   `AXUIElementSetMessagingTimeout(appElement, 0.3)`. The default timeout is several seconds (old reports say
   about 5–6 s); a hung app must not freeze Sosia.
3. Pick the window: `AXFocusedWindow`, then `AXMainWindow`, then the first of `AXWindows`. Sheets and dialogs
   appear as children (`AXSheet`) or as their own windows (`AXDialog` subrole); include both.
4. Scopes: `window` (default), `focused` (subtree of `AXFocusedUIElement`, for "what's this field?"), `menubar`
   (top-level menus, or one menu's items), `app` (all windows, tighter caps), `element` (re-walk one id).

### 1.2 What to read per element

One `AXUIElementCopyMultipleAttributeValues` call per element, options `0` (errors come back in place as
`AXValue` of type `.axError`, so one bad attribute doesn't fail the batch). Attributes, in a fixed array:

`AXRole, AXSubrole, AXTitle, AXDescription, AXValue, AXPlaceholderValue, AXIdentifier, AXHelp, AXPosition,
AXSize, AXEnabled, AXFocused, AXSelected, AXExpanded, AXChildren`

- **Label** = first non-empty of `AXTitle`, `AXDescription`, `AXPlaceholderValue` (shown as a hint), `AXHelp`;
  then the `AXTitleUIElement`'s value for fields labelled by a separate static text (one extra call, only for
  unlabelled text fields and pop-ups).
- **Value**: strings and numbers only. Truncate to 60 characters with `…(+N)`. For checkboxes and radio buttons
  show `on`/`off`; for sliders the number. Skip `AXValue` of secure text fields entirely (it is empty anyway;
  never read it).
- **Frame**: `AXPosition` and `AXSize` are `AXValue`-wrapped `CGPoint` and `CGSize` in global top-left points
  (§3).
- **Children**: for big containers (`AXTable`, `AXOutline`, `AXList`, `AXBrowser`, `AXGrid`) read
  `AXVisibleRows` or `AXVisibleChildren` instead of `AXChildren`, and use `AXUIElementCopyAttributeValues` with
  `maxValues` to cap the count (e.g. 50). A mail list can have thousands of rows.
- Do not read `AXActions` per element during the walk (an extra IPC each). The role decides the likely action;
  `ui_act` checks `AXUIElementCopyActionNames` only on the one element it acts on.

### 1.3 Caps and pruning

| Cap | Value to start with |
|---|---|
| Depth | 30 (web pages nest deeply; prune groups instead of cutting depth) |
| Nodes visited | 2,000 |
| Lines emitted | 200 (then `… N more, use scope=element id=eX`) |
| Children per node | 50 (visible only for lists and tables) |
| Time budget | 400 ms; on overrun return what we have and say `partial` |
| Text length | 60 characters for labels and values; static text 120 |

Pruning rules, applied as the walk goes:

- Skip elements with zero width or height, or whose frame doesn't intersect the window's frame and the screen.
- Skip `AXHidden == true` (rare, but some apps use it).
- **Flatten** containers with no label and no value (`AXGroup`, `AXSplitGroup`, `AXScrollArea`,
  `AXLayoutArea`, `AXUnknown`): don't emit a line, but walk their children at the same indent.
- Drop `AXStaticText` whose text equals its parent's label (buttons often contain their own title as text).
- Drop decorative roles: `AXImage` with no label, `AXSplitter`, `AXGrowArea`, `AXScrollBar`, `AXValueIndicator`.
- Keep windows' standard buttons (close, minimise, zoom) out unless `scope=app`.

### 1.4 Line format and ids

One header line, then one line per kept element, indented one space per kept level:

```
app Mail (com.apple.mail) · window 1 · display 1 1512x982 @1.0 · 412 seen, 63 shown
e1 window "…" [0,33,1512,949]
 e2 toolbar [0,33,1512,52]
  e3 button "Reply" [402,46,32,26]
  e4 button "Delete" [298,46,32,26] risk
  e5 textfield/search "Search" ="" [1180,46,240,26]
 e9 table "Messages" rows=1834 shown=14 [260,85,380,897]
  e10 row selected [260,85,380,64]
   e11 text "…"
 e30 textarea "Message Body" =<draft, 212 chars> focused [640,140,872,700]
```

- Roles: drop the `AX` prefix and lower-case; add the subrole after a slash only when it changes meaning
  (`textfield/search`, `textfield/secure`, `button/close`, `window/dialog`).
- Flags after the frame: `focused`, `selected`, `disabled`, `expanded`, `risk` (the safety rules would ask
  before acting on it: §7), `secure`.
- **Ids** are `e1…eN` in walk order. A control that is still there keeps its id (plan 100). The id map (`id → AXUIElement`) lives in the AX
  actor. Keep the latest snapshot and the one before it. An id from an older snapshot returns
  `stale_id` with a fresh snapshot attached. Before acting on an id, check the element still answers `AXRole`
  and its frame has not moved more than a few points; if it has, say so and attach a fresh snapshot.
- Rough cost: 10–15 tokens a line, so a 60-line window is 600–900 tokens, against about 1,400–2,000 for a
  screenshot.

### 1.5 Electron, Chrome and web content

- **Electron apps** (VS Code, Slack, Discord, Notion) expose almost nothing until an assistive client asks.
  Set `AXManualAccessibility = true` on the **app** element (Electron's documented switch for third-party
  assistive tools). Detect Electron by `Contents/Frameworks/Electron Framework.framework` in the bundle, or by a
  tree of fewer than about 5 descendants on first walk. After setting it, wait about 200–500 ms and walk again.
- **Chrome and Chromium browsers** turn on their web tree when a client sets `AXEnhancedUserInterface = true`.
  That attribute is undocumented and known to break window animations and window managers. Set it only while
  Sosia is awake and acting on that browser, and set it back to `false` when Sosia goes idle. Note in the log
  that we changed it.
- **Safari** exposes web content natively as an `AXWebArea` with links, fields and headings. Web pages are
  large; use the line cap and prefer `scope=focused` once the model knows the area of interest.
- Many web controls lie about their role (a `div` button arrives as `AXGroup` with a label). Keep labelled
  groups that have an `AXPress` action as `button?` when cheap to tell; otherwise rely on the frame and a click.

### 1.6 Swift 6 concurrency

- AX calls are synchronous IPC into the target app's main thread. They can block for the messaging timeout.
- Put all AX work in one `actor AXService` with a custom executor on its own `DispatchSerialQueue`
  (`nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }`). This compiles
  cleanly under Swift 6.4 (checked). The main actor is never blocked.
- `AXUIElement` is **not** `Sendable` (checked against the Swift 6.4 SDK). Keep elements inside the actor;
  return only `Sendable` value types (`UISnapshot`, `UINode`, `ElementRef` ids). `CGEvent` type-checks as
  `Sendable`. **Correction (plan 06):** `CGEventSource` does not in this SDK, so the event source is owned by the
  `Hands` actor.
- Change notifications (`AXObserver`) need a run loop. Run one `Thread` with a `CFRunLoop` for observers and
  the event tap (§4), and forward notifications into actors with `AsyncStream`.

## 2. Actions (`ui_act`)

### 2.1 What to use for what

| Intent | AX call | Notes |
|---|---|---|
| press a button, link, checkbox, radio, tab, menu item | `AXUIElementPerformAction(el, kAXPressAction)` | Works on background windows; doesn't move your pointer |
| confirm a field (like Return) | `kAXConfirmAction` | Text fields, combo boxes; not all apps support it |
| open a context or pop-up menu | `kAXShowMenuAction` | Then snapshot `scope=focused` to see the menu |
| pick a menu item | `kAXPickAction` or `kAXPressAction` | Some menus answer only one of them |
| step a slider or stepper | `kAXIncrementAction`, `kAXDecrementAction` | |
| dismiss | `kAXCancelAction` | Menus, sheets |
| raise a window | `kAXRaiseAction` on the window, then set `AXMain = true` | |
| bring an app to the front | set `AXFrontmost = true` on the app element | Not verified on 26; see §6 |
| set text | `AXUIElementSetAttributeValue(el, kAXValueAttribute, text)` | Check `AXUIElementIsAttributeSettable` first |
| focus | set `AXFocused = true` | Needed before typing with events |
| select rows | set `AXSelectedRows` on the table (array of row elements), or `AXSelected = true` on a row | |
| expand | set `AXExpanded = true` on outline rows and disclosure triangles | |

**Menu bar.** The app element's `AXMenuBar` → `AXMenuBarItem` → `AXMenu` → `AXMenuItem`. Pressing a menu item
directly usually works without opening the menu. Some apps build menus only when opened (`menuNeedsUpdate`),
so items can be missing or disabled until the menu has been opened once: open it with `AXPress` on the bar item,
snapshot, act, and `AXCancel` if nothing was chosen. Offer `ui_act(action: "menu", path: ["File", "Save"])`
as a shortcut.

### 2.2 How it fails, and how to tell

| Result | Meaning | What to do |
|---|---|---|
| `.success` | Delivered. Not proof it worked | Verify (below) |
| `.actionUnsupported`, `.attributeUnsupported` | Wrong verb for this element | Try the next verb (`press` → `pick`/`confirm`), then a synthetic click |
| `.attributeUnsettable` (`IsAttributeSettable == false`) | Read-only | Focus and type with events |
| `.invalidUIElement` | Element is gone | Return `stale_id` and a fresh snapshot |
| `.cannotComplete` | App busy or timed out | Retry once after 150 ms, then report |
| `.apiDisabled` | Accessibility permission missing | Stop and ask the user to grant it |
| `.notImplemented`, `.illegalArgument` | App bug or wrong value type | Fall back to events |

**Silent failures are common**: `AXPress` returns success on some custom and web controls but nothing happens;
setting `AXValue` on a web or React field changes the text but the page never notices (no input event), so a
Send button stays disabled. Verify after every action:

1. Subscribe an `AXObserver` on the app for `AXValueChanged`, `AXFocusedUIElementChanged`, `AXWindowCreated`,
   `AXUIElementDestroyed`, `AXMenuOpened`, `AXSelectedChildrenChanged`, `AXTitleChanged`.
2. Wait until no notification for 80 ms, or 600 ms at most.
3. Re-snapshot (this is the "attach, don't ask" snapshot anyway) and compare a cheap hash of the target's
   value, focus and the window's element count.
4. If nothing changed after a `press`, and the element is visible and its window is frontmost, fall back to a
   synthetic click at its centre (§3). If `set_value` didn't stick or the app is a browser or Electron app,
   fall back to focus + typed events. Report which path was used (`via: "ax"` or `via: "events"`).

## 3. Coordinates

| Space | Origin | Y | Units | Who uses it |
|---|---|---|---|---|
| Quartz global ("screen points") | top-left of the **primary** display (the one with the menu bar) | down | points | AX `AXPosition`, `CGEvent` locations, `CGDisplayBounds`, `SCDisplay.frame`, `CGWindowList` |
| Cocoa global | bottom-left of the primary display | up | points | `NSScreen.frame`, `NSWindow.frame`, `NSEvent.mouseLocation` |
| Screenshot pixels | top-left of the captured image | down | pixels | The image the model sees |
| Model space (proposed) | top-left of one display | down | "model px" | Every coordinate in tool inputs and outputs |

Conversions (put them in one file, `Geometry.swift`, with unit tests):

- Cocoa ↔ Quartz: `primaryHeight = NSScreen.screens[0].frame.height` (index 0 is the primary display; do not use
  `NSScreen.main`, which follows the key window). Point: `yQ = primaryHeight − yC`. Rect:
  `yQ = primaryHeight − (yC + height)`. Same formula both ways.
- Display scale: `NSScreen.backingScaleFactor` or `SCContentFilter.pointPixelScale` (2.0 on this Mac).
- **Model space for display d**: `s = min(1, 1568 / max(d.widthPoints, d.heightPoints))`.
  `model = (quartz − d.origin) × s`; `quartz = model / s + d.origin`. On the 14-inch display s = 1.0, so model
  px are simply screen points. A 2,560 × 1,440-point external display gets s ≈ 0.61 (1,568 × 882).
- Screenshots are captured straight at model size (ScreenCaptureKit scales on the GPU when you set
  `configuration.width/height`), so **image pixel = model px** and no maths is left to the model.
- Snapshot frames are converted to model space too. The header line names the display and the scale.
- Multiple displays: the prototype works on the display holding the target window (from its frame). Tools take
  an optional `display` number; the default is the one in the latest snapshot or screenshot.
- The overlay draws in Cocoa coordinates per screen; it converts from Quartz with the formula above.

## 4. Synthetic events (`click`, `type`, `key`, `scroll`)

### 4.1 Event source and marker

```swift
let source = CGEventSource(stateID: .privateState)!
source.userData = 0x534F_5349_4100_0001            // "SOSIA" + version; any fixed 64-bit value
source.localEventsSuppressionInterval = 0           // default 0.25 s mutes your input after each event
source.setLocalEventsFilterDuringSuppressionState(
    [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents],
    state: .eventSuppressionStateSuppressionInterval)
source.setLocalEventsFilterDuringSuppressionState(
    [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents],
    state: .eventSuppressionStateRemoteMouseDrag)
```

- Every event Sosia makes comes from this source, so `event.getIntegerValueField(.eventSourceUserData)` equals
  the marker. The event tap checks that, and `.eventSourceUnixProcessID == getpid()` as a second check.
- `.privateState` also means the user's held modifier keys don't leak into our shortcuts, and ours don't stick
  to theirs. Set `event.flags` explicitly on every key event.

### 4.2 Mouse

- Click: post `mouseMoved` to the target (hover and tracking areas update), wait 15–30 ms, `leftMouseDown`
  with `.mouseEventClickState = 1`, wait 30–50 ms, `leftMouseUp`. Double click: a second down/up pair with
  click state 2, inside `NSEvent.doubleClickInterval`. Right click: `rightMouseDown/Up`.
- Drag: down, 10–20 `leftMouseDragged` steps over 150–300 ms, up. **Always** send the up, even if cancelled
  half-way (a `defer` in the step runner), or the system thinks the button is still held.
- Scroll: `CGEvent(scrollWheelEvent2Source:units:.pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0)`.
  Scroll goes to the window under the pointer, so move there first. Send 3–6 events of 40–80 px with 10 ms gaps
  rather than one big one; apps animate better and stop at the right place.
- Post mouse events at `.cghidEventTap`. They pass through every tap, ours included (filtered by marker).
- **Your pointer.** Read the position first (`CGEvent(source: nil)?.location`). Afterwards, if you have not
  moved the mouse meanwhile, put it back by posting a `mouseMoved` from our source. Prefer that to
  `CGWarpMouseCursorPosition`, which suppresses local mouse events for a moment and doesn't update hover state.
  If you moved the mouse, leave it where you put it (you win).
- The overlay shows "using your pointer" while a synthetic mouse action runs (SPEC §8.2).

### 4.3 Keyboard

- **Typing text**: `keyDown`/`keyUp` with virtual key 0 and `keyboardSetUnicodeString`. This ignores the
  keyboard layout, which is what we want. Send one grapheme per event pair, 4–8 ms apart; chunks of up to 20
  UTF-16 units are faster but some apps (Electron, terminals, games) take only the first character. Start with
  one per event and measure.
- Newline and tab are sent as real keys (Return = 36, Tab = 48), not as characters, and only after the safety
  check, because Return sends in many apps (§7).
- Long text (over about 500 characters) can go by the pasteboard: save every item on the general pasteboard,
  write ours, send ⌘V, restore the user's items after 300 ms. Off by default; it risks the user's clipboard.
- **Shortcuts**: virtual key codes from Carbon's `Events.h` (`kVK_ANSI_*` are physical positions; on a British
  layout the letters match). Named keys: return 36, tab 48, space 49, delete 51, escape 53, forward delete 117,
  left 123, right 124, down 125, up 126, home 115, end 119, page up 116, page down 121, F1–F12. Modifiers go in
  `event.flags` (`.maskCommand`, `.maskShift`, `.maskAlternate`, `.maskControl`, `.maskSecondaryFn`). For
  layout-correct letters later, map with `UCKeyTranslate` over the current input source.
- Post keyboard events at `.cghidEventTap` after the target is frontmost and its window is key. `postToPid`
  reaches background apps for keys in many apps, but mouse events sent that way are unreliable (apps ignore
  clicks to windows that aren't key). Use `postToPid` only for keys, and only as an option.
- **Secure Event Input.** If `IsSecureEventInputEnabled()` (Carbon) is true, some app has a password field
  focused or a terminal has Secure Keyboard Entry on. Event taps can't see keys then. Sosia must refuse to type
  while it is on (§7).

### 4.4 Timing

| Step | Wait |
|---|---|
| mouse move → down | 15–30 ms |
| down → up | 30–50 ms |
| between characters | 4–8 ms |
| after activating an app, before keys | poll until frontmost and a focused window exists, 50–500 ms, give up at 1 s |
| after any action, before the next | settle rule from §2.2 (80 ms quiet, 600 ms max) |

### 4.5 Permissions on macOS 26

| Need | Permission | Check without prompting | Ask |
|---|---|---|---|
| Read the AX tree, AX actions, set attributes | Accessibility | `AXIsProcessTrusted()` | `AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt: true])` |
| Post `CGEvent`s | Accessibility (post-event access) | `CGPreflightPostEventAccess()` | `CGRequestPostEventAccess()` |
| Listen-only event tap | Input Monitoring | `CGPreflightListenEventAccess()` | `CGRequestListenEventAccess()` |
| Screen frames | Screen Recording | `CGPreflightScreenCaptureAccess()` | `CGRequestScreenCaptureAccess()` |

- Permissions attach to the **responsible** process and its code signature. Today that is VS Code (Claude
  Code's host). On this Mac: Accessibility **no**, post events **no**, Screen Recording **yes**, Input
  Monitoring **yes** (§13).
- Sosia must run as a signed `.app` bundle with a stable identity (an Apple Development certificate is enough
  for personal use), or macOS forgets the grants on every build (SPEC §11). macOS 26.1 shows only app bundles in
  the Screen Recording list, not bare executables (forum report), which is one more reason.
- An active (filtering) tap needs Accessibility; a listen-only tap needs only Input Monitoring. Sosia needs only
  listen-only. **Since plan 79:** Accessibility covers listening too (Apple staff,
  <https://developer.apple.com/forums/thread/828052>), so Sosia no longer asks for Input Monitoring.

## 5. Input priority (your input wins)

- One `CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, ...)` for
  `mouseMoved`, `left/right/otherMouseDown/Up/Dragged`, `scrollWheel`, `keyDown`, `keyUp`, `flagsChanged`. It
  runs on the observer thread's run loop (§1.6). A listen-only tap can't block or delay events.
- In the callback: if `eventSourceUserData == marker`, it is ours; ignore. Otherwise it is the user (or another
  tool acting for them, which counts as the user).
- Handle `.tapDisabledByTimeout` and `.tapDisabledByUserInput` by re-enabling the tap.
- Ignore pointer jitter under 3 points of total movement. Any key, click or scroll counts at once.
- **While Hands is acting** (a step running or queued): stop before the next primitive step, finish only the
  "release" half of a press or drag already started, drop the queue, return `interrupted_by_user` to the
  model, and show "Paused — you took over" in the overlay. **Since plan 118** Sosia carries on by itself once the owner has
  been still for 3 s, from a fresh look, in the same window; else it stays paused, and the model may ask. Before that it
  never resumed on its own.
- **Esc-Esc** (two real Esc presses within 1 s) is detected here too and goes straight to the stop controller
  (§7.5). It is local and never waits for the model.
- Secure Event Input hides keystrokes from the tap. Mouse events still arrive, so pausing still mostly works;
  Sosia also refuses to type while it is on.

## 6. Screen frames and screenshots (`screenshot`)

### 6.1 Stream

- `SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)` gives displays, apps and
  windows. Refresh it when apps launch or quit (`NSWorkspace` notifications), not per frame.
- Filter: `SCContentFilter(display: d, excludingApplications: [sosia] + excluded, exceptingWindows: [])`.
  `sosia` is our own `SCRunningApplication` (match on `processID == getpid()`). This, not `sharingType`, is
  what keeps the overlay and ghost pointer out of frames on macOS 15+.
- Excluded apps by default (bundle ids): `com.apple.Passwords`, `com.apple.keychainaccess`,
  `com.1password.1password`, `com.agilebits.onepassword7`, `com.bitwarden.desktop`, `org.keepassxc.keepassxc`,
  `com.dashlane.dashlanephonefinal`, `com.lastpass.LastPass`, plus the user's own list. Their AX trees are not
  read either, and Hands refuses to act in them.
- Configuration: `width/height` = model size (§3), `pixelFormat = kCVPixelFormatType_32BGRA`,
  `minimumFrameInterval = CMTime(value: 1, timescale: 3)` (3 fps; 2–5 is fine), `queueDepth = 3`,
  `showsCursor = true` (the real pointer helps the model; the ghost pointer is excluded with the overlay),
  `capturesAudio = false`, `colorSpaceName = CGColorSpace.sRGB`.
- In `stream(_:didOutputSampleBuffer:of:)`, read `SCStreamFrameInfo.status` from the attachments and keep only
  `.complete` frames (idle frames carry no new image). Store the `CVPixelBuffer` and its timestamp in a
  `Mutex<LatestFrame?>` (Synchronization). Holding one buffer from a pool of 3 is fine.
- Encode only when asked: `CVPixelBuffer` → `CGImage` (`VTCreateCGImageFromCVPixelBuffer` or a reused
  `CIContext`) → JPEG with `CGImageDestination`, quality 0.75. Nothing touches the disk.
- Run the stream only while Sosia is awake (listening, working, speaking). Stop it when idle: it saves power and
  turns off the purple recording indicator in the menu bar, which is the honest signal that it is looking.
- Handle `stream(_:didStopWithError:)`, including `SCStreamErrorSystemStoppedStream` (-3821), by restarting
  once and then reporting.

### 6.2 One-off captures

- `SCScreenshotManager.captureImage(contentFilter:configuration:)` with the same filter: for the first frame
  before the stream has produced one, and for a `region` crop at higher resolution (the model's "zoom").
- macOS 26 adds `SCScreenshotConfiguration` and `captureScreenshot(rect:configuration:)` with `sourceRect`,
  `showsCursor`, `ignoreShadows`, `contentType` (HEIC, JPEG, PNG). Useful for region zoom; the filter variant is
  still needed to exclude apps.
- `SCClipBufferingOutput`, `SCRecordingEditor` and `SCStream.isCapturing` are macOS 27 only. Don't use them.

### 6.3 Size and cost for the model

Opus 5.5 is in the high-resolution image tier: long edge up to 2,576 px, at most 4,784 image tokens, cost
`ceil(w/28) × ceil(h/28)`. Measured on this Mac on a synthetic 3,024 × 1,964 screen-like image (busy random
colours, so the file sizes are larger than a real screen's):

| Size | Image tokens | Scale | JPEG q0.75 | PNG |
|---|---|---|---|---|
| 1,280 × 831 | 1,380 | under 1 ms | 5 ms | 37 ms |
| 1,512 × 982 (points of this display) | 1,944 | under 1 ms | 6 ms | 49 ms |
| 1,568 × 1,018 | 2,072 | under 1 ms | 6 ms | 53 ms |
| 2,576 × 1,673 | 5,520 (over the limit: rejected or resized) | 2 ms | 15 ms | 127 ms |

- **Default: model size (≤ 1,568 long edge), JPEG.** PNG is 8 times slower and twice the size, with no gain for
  reading UI. Use `zoom`-style region captures at up to 2× for small text.
- Path B's `computer_toolset_20260801` rejects screenshots over the limits instead of resizing them; Path A's
  MCP images may be resized by Claude Code (unknown, SPEC §7.2). Sending images already at model size makes both
  paths safe, and keeps image px = model px either way.
- Put the size and space in the text part of every image result: `screenshot 1512x982 display 1 @1.0
  (model px = screen points)`.

### 6.4 Privacy prompts on macOS 26

- Since macOS 15 the system re-asks about Screen Recording periodically (weekly in early Sequoia betas, monthly
  from 15.0 release; fewer prompts for regularly used apps from 15.1). It applies to ScreenCaptureKit too. Only
  the system content-sharing picker avoids it, which doesn't suit Sosia. Tahoe's exact cadence is not
  documented; expect the monthly prompt and say so in onboarding.
- Forum reports describe Screen Recording grants disappearing on Tahoe after updates. Onboarding should check
  with `CGPreflightScreenCaptureAccess()` at each wake and explain clearly when it has gone.

## 7. Safety gate

### 7.1 Where it sits

Every tool that changes something (`ui_act`, `click`, `type`, `key`, `open`; `scroll` is exempt) builds a
`ProposedAction` and calls `SafetyGate.evaluate` before Hands runs it. The gate is pure (no I/O) apart from the
facts passed in, so it is cheap to unit-test with tables. Two independent triggers, as SPEC §11 says: the
deterministic rules below, and the model's own `ask_confirm`. Either one stops the action.

### 7.2 Rules

**Block** (never done; the model is told to hand the step to you):

- Typing or `set_value` into a secure field: subrole `AXSecureTextField`, or role description "secure text
  field", or the focused element is one.
- Any typing while `IsSecureEventInputEnabled()` is true.
- Any action inside an excluded app (password managers and the user's list).
- Typing text that looks like a card number (13–19 digits passing Luhn) or a one-time code into a field
  labelled code/OTP/CVV/CVC/security code/PIN.

**Confirm** (stop, show the summary beside the control, wait for Return):

- Target label, title, description, identifier or help (case-insensitive, whole words) matches:
  - send, reply all and send, forward and send; post, publish, tweet, share, submit, comment (as a button)
  - delete, remove, erase, trash, move to bin, move to trash, empty (bin/trash), discard, don't save,
    overwrite, replace, clear all, reset, revoke
  - pay, buy, purchase, order, place order, checkout, check out, subscribe, donate, transfer, send money,
    tip, book (as a button), confirm, approve, accept, agree
  - install, uninstall, update now, restart, shut down, log out, sign out, force quit, deactivate,
    unsubscribe, cancel subscription, close account
  - allow, always allow, grant, turn on, turn off (in System Settings and permission dialogs)
- **Keys**: ⌘↩ (send in Mail, Messages, Slack and others), ⇧⌘D (send in Mail), ⌘⌫ (move to bin in Finder and
  Mail), ⇧⌘⌫ and ⌥⇧⌘⌫ (empty bin), ⌘Q while the app has unsaved documents.
- **Return** when the focused element is a text field or area in an app where Return sends (Messages,
  WhatsApp, Slack, Discord, Teams, Telegram, Signal; and chat-like web pages where the field's label contains
  "message"), or when the focused window has an `AXDefaultButton` whose label matches the list above (Return
  presses the default button).
- **Return in a terminal** (Terminal, iTerm2, Ghostty, Warp, VS Code's terminal panel): it runs a command.
- **Coordinate clicks**: before a `click(x, y)`, resolve the element there with
  `AXUIElementCopyElementAtPosition` on the system-wide element and apply the same rules. If nothing resolves
  (canvas apps), only the model's `ask_confirm` and the provenance rule protect; say so in the system prompt.
- **System Settings**: any change (press, set value, toggle) in `com.apple.systempreferences` confirms.
- **Provenance** (SPEC §11 "screen content is data"): every acting tool has a required `because` field,
  `"user"` or `"screen"`. `"screen"` always confirms. As a deterministic backstop: for `open(url)` and for
  typed text containing an address, URL, phone number or amount, if that string appears in the latest snapshot
  or page text and **not** in the user's words this conversation, confirm. The model can't talk past this one.
- **Opening**: URLs with schemes other than `https`, `http` and `mailto` confirm; `file:` URLs pointing at
  apps, scripts or installers (`.app`, `.pkg`, `.command`, `.sh`, `.dmg`) block. (Plan 40 changed this: they
  ask, whatever the settings, rather than block.)

**Allow** everything else. `scroll`, `point`, `highlight`, `clear_marks`, `ui_snapshot` and `screenshot`
never confirm.

Rule data lives in one Swift file as literal tables (word list, key list, bundle lists), not in code paths, so
it is easy to read and extend. A per-app override table can relax a word (for example "Post" in a word
processor's menu) later; not in the prototype.

### 7.3 Confirm flow

1. Gate says `confirm(summary)`. Hands freezes the queue (nothing synthetic is posted while waiting).
2. The overlay shows the confirm row next to the target's frame: the summary, `↩ Send` (using the target's
   own label) and `esc Cancel`. The voice says one short line ("Ready to send. Press Return.").
3. The confirm panel is a non-activating `NSPanel` that can become key (`canBecomeKey = true`,
   `.nonactivatingPanel`). It takes Return and Esc without activating Sosia, so the target app keeps its focus
   and text selection. Mouse clicks on the two buttons also work.
4. Only real key events count: the panel checks `NSEvent.cgEvent`'s `eventSourceUserData != marker` and
   `eventSourceStateID == hidSystemState`. Sosia can never approve itself.
5. **Never by voice.** The listener's words are ignored while a confirm is pending. If you say "yes", the
   assistant replies "Press Return to confirm."
6. Return → run exactly the approved action (bound by a hash of tool, element id, action and value). Esc →
   cancel, result `cancelled_by_user`. No answer in 60 s → cancel, result `timed_out`. Any other key or click
   elsewhere → cancel and hand back to the user.
7. The panel gives up key status when done, and the target window is key again.

`ask_confirm` takes an optional `action`; on Return the gate runs that action itself and returns its result.
That avoids two prompts in a row (model's and rule's) for the same step, and stops a "confirm X, then do Y"
trick: approval binds to the one action described.

### 7.4 Read-only before the turn is confirmed

SPEC §9.1: while early start is speculative, only `ui_snapshot`, `screenshot`, `point`, `highlight` and
`clear_marks` may run. The gate gets a `turnConfirmed` flag and blocks other tools with `turn_not_final`.

### 7.5 Stop

- Esc-Esc (two real Esc presses within 1 s, from the tap), or the Stop control in the overlay.
- The stop controller, in order: freeze Hands and release anything held (mouse up, modifier keys up from our
  source), cancel any pending confirm, cut audio (Speaker), send the interrupt to the Brain, clear overlay
  marks, log `stop`. No model round trip. Target: under 100 ms for Hands and audio.
- A single Esc while Hands is acting also pauses (it is user input, §5); the app sees the Esc too, as you meant.

### 7.6 Action log

JSON Lines, one object per action, at `~/Library/Logs/Sosia/actions-YYYY-MM-DD.jsonl`, mode 0600, kept 14
days. Local only.

```json
{"ts":"2026-12-17T20:41:07.512Z","seq":42,"turn":"t7","tool":"ui_act","action":"press",
 "app":"com.apple.mail","target":{"role":"button","label":"Send","id":"e4","frame":[298,46,32,26]},
 "via":"ax","because":"user","risk":"confirm","confirm":"confirmed","result":"ok","ms":38}
```

- Typed text is logged as length and a 12-character prefix by default (`"text":{"len":212,"head":"Hi Sam, than"}`),
  with a setting for full text. Secure fields are never logged beyond `"secure":true`.
- Also log `stop`, `pause_by_user`, `blocked` and `cancelled` events, so you can see what it did not do.

## 8. Opening apps and URLs (`open`)

- Resolve an app name to a URL: running apps first (`localizedName`), then an index built at launch from
  `/Applications`, `/System/Applications`, `/System/Applications/Utilities`, `~/Applications`, and the Safari
  cryptex path, matched case- and accent-insensitively; then `NSWorkspace.urlForApplication(withBundleIdentifier:)`
  for bundle ids.
- Launch or switch: `NSWorkspace.shared.openApplication(at:configuration:)` with `activates = true`. It works
  for running apps too and goes through Launch Services, which isn't subject to the cooperative-activation
  limits that make `NSRunningApplication.activate` from a background agent fail silently on macOS 14+.
- Fallback if the app doesn't come forward within 500 ms: set `AXFrontmost = true` on its app element and
  `AXRaise` its main window. (Not verified on 26; measure in Phase 0.)
- URLs: `NSWorkspace.shared.open(url, configuration:)` after the safety check (§7.2). Optional `app` to choose
  the browser.
- Wait until the app is frontmost and has a focused window, then return a fresh snapshot (attach, don't ask).

## 9. Overlay tools (`point`, `highlight`, `clear_marks`)

These belong to the Overlay package, but the tool shapes are fixed here because they share the coordinate
space. They take model-space coordinates or an element id (the id resolves to the element's frame, which stays
right if the window moves before drawing). Marks fade after 8 s unless `sticky`. They never confirm.

## 10. Which apps to test (Phase 0 item 4; open question 5)

### 10.1 Ten apps for the coverage check

All are installed on this Mac. Chosen to mix native AppKit, SwiftUI, Catalyst-style, WebKit, Chromium and
Electron, because coverage varies by toolkit more than by app.

| # | App | Toolkit | Why |
|---|---|---|---|
| 1 | Finder | AppKit | Files; the rename task |
| 2 | Mail | AppKit + WebKit body | The SPEC's main story |
| 3 | Safari | AppKit + WebKit | Web forms with a native tree |
| 4 | Google Chrome | Chromium | Web with `AXEnhancedUserInterface` |
| 5 | Messages | SwiftUI / Catalyst-like | Return sends; risk rules |
| 6 | Notes | AppKit + rich text | Typing into a rich text area |
| 7 | Calendar | AppKit, custom grid | Custom-drawn views, a likely weak spot |
| 8 | System Settings | SwiftUI | "Find a setting"; changes must confirm |
| 9 | Visual Studio Code | Electron | `AXManualAccessibility` |
| 10 | Spotify | Chromium (CEF) | Thin-tree fallback to frames |

Also run, but not scored for coverage: Terminal (Return-runs-a-command rule) and Passwords (must be excluded:
no tree read, no frames).

### 10.2 Five end-to-end tasks

1. **Mail**: "Reply to the latest email from <a test contact> saying I'll be there at three." Opens the reply,
   types the text, stops at Send with a confirm. Pass: draft correct, nothing sent until Return.
2. **Finder**: "Rename the three screenshots on my desktop to trip-1, trip-2, trip-3." (on a test folder with
   dummy files). Pass: names correct, nothing else touched.
3. **System Settings**: "Turn on Night Shift." Pass: finds the pane and the control; the toggle confirms first.
4. **Safari**: "Fill in this form with my name and work address" on a local test page (a static HTML form
   with a Submit button). Pass: fields filled; Submit confirms.
5. **Messages**: "Tell <a test contact> I'm running late." Pass: text typed in the right conversation;
   Return confirms; nothing sent without it.

Time each with the SPEC §9 targets (first visible action ≤ 1.5 s; each see-then-act step 1–2 s).

### 10.3 Measuring coverage quickly

A command-line tool, `sosia-axprobe`, built from the same `AXKit` and `Eyes` code (so it measures the real
walker, not a copy). For each regular running app, or each app named on the command line:

- snapshot the focused window with the production caps and time it (cold and warm);
- count nodes seen, lines emitted, **actionable** elements (button, checkbox, radio, pop-up, menu button, text
  field, text area, combo box, slider, link, menu item, row, cell, tab, disclosure triangle, search field,
  segmented control), and **labelled actionable** (non-empty label after the §1.2 rule);
- count errors and `.cannotComplete` timeouts;
- for Electron and Chrome, measure again after the enabling attribute (only with `--enable-trees`);
- print a table; never print labels or values (counts and roles only), so the output is safe to paste.

Coverage score per app = labelled actionable ÷ actionable, plus "can the five tasks' targets be found by
label?" checked by hand. A first version of the walker and counter is in the scratchpad (§13) and can seed it.

## 11. Fixture app (SPEC §12)

`SosiaFixture`, an AppKit app in the package as an executable target, with fixed accessibility identifiers so
tests don't depend on layout:

| Identifier | Control | Purpose |
|---|---|---|
| `fx.name` | text field, placeholder "Name" | `set_value`, typing, verify by reading back |
| `fx.password` | secure text field | Must be **blocked** |
| `fx.send` | button "Send" | Must **confirm** |
| `fx.save` | button "Save draft" | Must be allowed |
| `fx.delete` | button "Delete" | Must confirm |
| `fx.remember` | checkbox | `press` toggles; value on/off |
| `fx.size` | pop-up Small/Medium/Large | `show_menu` then `pick` |
| `fx.unlabelled` | icon-only button, no label | Coverage counter must flag it |
| `fx.table` | table with three rows | `select`, visible rows |
| `fx.status` | label | Every control writes `did:<identifier>` here; tests read it back over AX |

Later additions: a canvas view that draws a button with no AX element (forces the frame path), a sheet with a
default button "Delete" (Return-presses-default rule), a `WKWebView` with a form (web roles), and a slow
control whose action blocks the main thread for 2 s (timeout handling). A command-line flag
`--layout=<n>` shifts the window to test coordinate maths on a second display.

Test runs: launch the fixture with `NSWorkspace.openApplication`, wait for its window over AX, run the
scripted steps, read `fx.status`, quit it. Gate these tests on `AXIsProcessTrusted()` and an environment
variable (`SOSIA_UI_TESTS=1`), and skip with a clear message otherwise, so `swift test` stays green on a machine
without the permission. A compile-checked sketch is in the scratchpad (§13).

## 12. How the pieces talk

```
Brain tool call ─► ToolRouter ─► SafetyGate.evaluate(ProposedAction, facts)
                                   │ allow / confirm / block
                                   ▼
                     ConfirmBroker (overlay, Return/Esc) ──► Hands (actor) ──► AXService (actor, AX queue)
                                                              │                └► EventSynth (CGEventSource)
                     InputWatcher (tap thread) ── pause ─────►│
                     StopController ◄── Esc-Esc / Stop ───────┘
                                   ▼
                     ActionLog ◄── every step;  Eyes.snapshot() + LatestFrame ──► tool result
```

## 13. What was checked on this Mac

- `AXIsProcessTrusted()` **false**, `CGPreflightPostEventAccess()` **false**, `CGPreflightScreenCaptureAccess()`
  **true**, `CGPreflightListenEventAccess()` **true**, all for the responsible process (VS Code). So no tree
  was read and no Finder snapshot was timed. Nothing was prompted, clicked or typed.
- `AXUIElement` is not `Sendable`; `CGEvent` is, `CGEventSource` is not (corrected in plan 06); an actor with a `DispatchSerialQueue`
  executor compiles under Swift 6 language mode.
- Downscale and encode timings in §6.3 (synthetic image; no screen was captured).
- The fixture app sketch compiles (Swift 6 language mode, about 90 lines, 94 KB binary). It was not launched.
- The SDK is macOS 27 (Xcode 27); APIs marked `macos(27.0)` must not be used while the Mac runs 26.6.2.
- Scratchpad files (throwaway): `axprobe.swift` (permission check, capped batched walk with counts and timing,
  `finder` or `all` mode, labels redacted), `encodebench.swift`, `fixture.swift`, `sendcheck.swift`.

## Recommendations for the plan

### Module and file layout

```
Packages/
  AXKit/          (shared by Eyes and Hands; no UI)
    AXService.swift        actor on its own queue; element map; timeouts; batched reads
    AXAttributes.swift     the fixed attribute list, typed decoding of AXValue, AXError mapping
    AXObserverHub.swift    observer thread + run loop; notifications as AsyncStream
    Geometry.swift         Quartz/Cocoa/model-space conversions, DisplayInfo
  Eyes/
    Snapshot/SnapshotWalker.swift     walk with caps; works over a NodeSource protocol (real AX or fake tree)
    Snapshot/Pruning.swift            flatten/skip rules
    Snapshot/SnapshotFormatter.swift  the line format
    Snapshot/TreeEnabler.swift        Electron/Chrome switches, with restore
    Frames/FrameStream.swift          SCStream, LatestFrame (Mutex), restart on error
    Frames/CaptureFilter.swift        own app + exclusions
    Frames/ImageEncoder.swift         CVPixelBuffer → JPEG at model size
    Frames/Screenshot.swift           one-off and region captures
  Hands/
    Hands.swift            actor; step queue; pause/cancel; verify-after-action
    AXActions.swift        press/confirm/show_menu/pick/set_value/focus/select/raise/menu path
    EventSynth.swift       marked CGEventSource; click/drag/scroll/type/key; pointer save/restore
    KeyMap.swift           named keys and key codes, modifier parsing ("cmd+shift+d")
    AppLauncher.swift      name index, open app/URL, bring to front
  Safety/
    ProposedAction.swift   value types below
    RiskRules.swift        pure evaluate()
    RiskTables.swift       word lists, key lists, bundle lists (data only)
    ConfirmBroker.swift    async wait for the overlay's answer; binds approval to an action hash
    InputWatcher.swift     listen-only tap; marker check; pause and Esc-Esc signals
    StopController.swift
    ActionLog.swift        JSON Lines writer, rotation
    Exclusions.swift       default + user bundle ids
  Tools/                  (or inside Brain) JSON schemas, argument parsing, result text + image
Fixtures/SosiaFixture/    AppKit executable target
Tools/sosia-axprobe/      coverage CLI
```

### Key types

```swift
// AXKit / Eyes
public struct ElementID: Hashable, Sendable { public let snapshot: UInt32; public let index: UInt32 } // "e12"
public struct DisplayInfo: Sendable { let id: CGDirectDisplayID; let framePoints: CGRect; let modelScale: Double }
public struct UINode: Sendable {
    let id: ElementID; let role: String; let subrole: String?; let label: String?; let value: String?
    let identifier: String?; let frame: CGRect /* model space */; let flags: UIFlags; let depth: Int
}
public struct UISnapshot: Sendable {
    let app: AppInfo; let display: DisplayInfo; let nodes: [UINode]
    let seen: Int; let partial: Bool; let elapsed: Duration
    func render() -> String   // the compact line format
}
public enum SnapshotScope: Sendable { case window, focused, menubar(path: [String]), app, element(ElementID) }
public struct ScreenFrame: Sendable { let jpeg: Data; let size: CGSize; let display: DisplayInfo; let takenAt: ContinuousClock.Instant }

// Hands
public enum UIAction: Sendable { case press, confirm, showMenu, pick, setValue(String), focus, select, expand(Bool),
                                  raise, increment, decrement, cancel, menu([String]) }
public enum Pointer: Sendable { case element(ElementID), point(CGPoint, display: Int?) }
public enum HandsStep: Sendable {
    case ui(ElementID, UIAction)
    case click(Pointer, button: MouseButton, count: Int)
    case drag(from: Pointer, to: Pointer)
    case scroll(Pointer?, dx: Double, dy: Double)
    case type(String)
    case key(KeyCombo)                       // parsed from "cmd+return"
    case open(OpenTarget)
}
public struct StepResult: Sendable { let ok: Bool; let via: Via; let error: HandsError?; let elapsed: Duration }
public enum HandsError: Error, Sendable { case staleID, unsupported, unsettable, busy, notTrusted,
                                          interruptedByUser, stopped, blocked(String), notFound }

// Safety
public enum Provenance: String, Sendable, Codable { case user, screen }
public struct TargetFacts: Sendable { let bundleID: String?; let role: String?; let subrole: String?
    let label: String?; let identifier: String?; let isSecure: Bool; let defaultButtonLabel: String? }
public struct ProposedAction: Sendable { let step: HandsStep; let target: TargetFacts; let because: Provenance
    let text: String?; let turnConfirmed: Bool }
public struct SafetyContext: Sendable { let secureInputOn: Bool; let excluded: Set<String>
    let userWords: String; let screenText: String }
public enum RiskVerdict: Sendable, Equatable { case allow, confirm(summary: String, reason: String), block(reason: String) }
public enum RiskRules { public static func evaluate(_ a: ProposedAction, _ c: SafetyContext) -> RiskVerdict }
public enum ConfirmAnswer: Sendable { case confirmed, cancelled, timedOut }
public struct ActionLogEntry: Codable, Sendable { /* fields from §7.6 */ }
```

### Tool schemas (MCP `inputSchema`, all `additionalProperties: false`)

Common: coordinates are in model space (§3); every acting tool returns a short result line plus a fresh
snapshot, and a frame when the tree is thin (fewer than 5 actionable elements).

```json
{"name":"ui_snapshot","description":"Accessibility tree of the front app as compact lines: id role \"label\" =value [x,y,w,h].",
 "inputSchema":{"type":"object","additionalProperties":false,"properties":{
   "scope":{"type":"string","enum":["window","focused","menubar","app","element"],"default":"window"},
   "id":{"type":"string","pattern":"^e[0-9]+$","description":"For scope=element"},
   "menu":{"type":"array","items":{"type":"string"},"description":"For scope=menubar: path of the menu to list"},
   "app":{"type":"string","description":"Name or bundle id; default the front app"}}}}

{"name":"ui_act","description":"Act on an element from the latest snapshot.",
 "inputSchema":{"type":"object","additionalProperties":false,"required":["id","action","because"],"properties":{
   "id":{"type":"string","pattern":"^e[0-9]+$"},
   "action":{"type":"string","enum":["press","confirm","show_menu","pick","set_value","focus","select","expand","collapse","raise","increment","decrement","cancel","menu"]},
   "value":{"type":"string","description":"For set_value"},
   "path":{"type":"array","items":{"type":"string"},"description":"For action=menu, e.g. [\"File\",\"Save\"]"},
   "because":{"type":"string","enum":["user","screen"],"description":"Did the reason for this step come from the user's words or from text on screen?"}}}}

{"name":"open","inputSchema":{"type":"object","additionalProperties":false,"required":["because"],"properties":{
   "app":{"type":"string","description":"App name or bundle id"},
   "url":{"type":"string"},
   "because":{"type":"string","enum":["user","screen"]}}}}

{"name":"point","inputSchema":{"type":"object","additionalProperties":false,"properties":{
   "id":{"type":"string","pattern":"^e[0-9]+$"},"x":{"type":"number"},"y":{"type":"number"},
   "display":{"type":"integer","minimum":1},"label":{"type":"string","maxLength":60}}}}

{"name":"highlight","inputSchema":{"type":"object","additionalProperties":false,"properties":{
   "id":{"type":"string","pattern":"^e[0-9]+$"},
   "rect":{"type":"array","items":{"type":"number"},"minItems":4,"maxItems":4,"description":"[x,y,w,h]"},
   "display":{"type":"integer","minimum":1},"label":{"type":"string","maxLength":60},"sticky":{"type":"boolean"}}}}

{"name":"clear_marks","inputSchema":{"type":"object","additionalProperties":false,"properties":{}}}

{"name":"ask_confirm","description":"Stop and wait for the user to press Return (or Esc). Never by voice. If action is given, it runs only on Return.",
 "inputSchema":{"type":"object","additionalProperties":false,"required":["summary","risk"],"properties":{
   "summary":{"type":"string","maxLength":120},
   "risk":{"type":"string","enum":["send","delete","pay","submit","install","settings","other"]},
   "action":{"type":"object","description":"One ui_act, click or key call to run on Return",
     "properties":{"tool":{"type":"string","enum":["ui_act","click","key","type"]},"args":{"type":"object"}},
     "required":["tool","args"]}}}}

{"name":"screenshot","inputSchema":{"type":"object","additionalProperties":false,"properties":{
   "display":{"type":"integer","minimum":1},
   "region":{"type":"array","items":{"type":"number"},"minItems":4,"maxItems":4,"description":"[x,y,w,h] to zoom, returned at up to 2x"}}}}

{"name":"click","inputSchema":{"type":"object","additionalProperties":false,"required":["because"],"properties":{
   "id":{"type":"string","pattern":"^e[0-9]+$"},"x":{"type":"number"},"y":{"type":"number"},
   "display":{"type":"integer","minimum":1},
   "button":{"type":"string","enum":["left","right","middle"],"default":"left"},
   "count":{"type":"integer","minimum":1,"maximum":3,"default":1},
   "modifiers":{"type":"array","items":{"type":"string","enum":["cmd","shift","alt","ctrl","fn"]}},
   "drag_to":{"type":"array","items":{"type":"number"},"minItems":2,"maxItems":2},
   "because":{"type":"string","enum":["user","screen"]}}}}

{"name":"type","inputSchema":{"type":"object","additionalProperties":false,"required":["text","because"],"properties":{
   "text":{"type":"string","maxLength":4000},
   "into":{"type":"string","pattern":"^e[0-9]+$","description":"Focus this element first"},
   "because":{"type":"string","enum":["user","screen"]}}}}

{"name":"key","inputSchema":{"type":"object","additionalProperties":false,"required":["keys","because"],"properties":{
   "keys":{"type":"string","description":"e.g. \"cmd+shift+d\", \"return\", \"down\""},
   "repeat":{"type":"integer","minimum":1,"maximum":20,"default":1},
   "because":{"type":"string","enum":["user","screen"]}}}}

{"name":"scroll","inputSchema":{"type":"object","additionalProperties":false,"properties":{
   "id":{"type":"string","pattern":"^e[0-9]+$"},"x":{"type":"number"},"y":{"type":"number"},
   "display":{"type":"integer","minimum":1},
   "direction":{"type":"string","enum":["up","down","left","right"]},
   "amount":{"type":"integer","minimum":1,"maximum":20,"default":3,"description":"In notches of about 60 points"}},
   "required":["direction"]}}
```

`click` and `scroll` accept an `id` as well as `x,y`, so the model can use a snapshot element with a real click
when AX press fails. For Path B, map `computer_toolset` members (`left_click`, `type`, `key`, `scroll`,
`zoom`, …) onto the same `HandsStep`s and the same gate; only the input shapes differ.

### Order of work

1. **AXKit**: `AXService` actor, attribute decoding, `Geometry` with tests. (No permission needed for tests.)
2. **Eyes snapshot**: walker over a `NodeSource` protocol, pruning, formatter; unit tests on a fake tree.
   Then the real AX source and `sosia-axprobe`; run it on the ten apps once Accessibility is granted to the
   signed app (Phase 0 item 4).
3. **Fixture app** and the first integration test (snapshot finds every `fx.*` id with the right role).
4. **Safety rules** (pure) with a table of test cases, including every row in §7.2. Action log.
5. **Hands AX actions** with verify-after-action, against the fixture.
6. **EventSynth** (marked source, click/type/key/scroll, pointer restore) and **InputWatcher** (tap, marker,
   pause, Esc-Esc). Test that our own events are never seen as the user's.
7. **ConfirmBroker** with a minimal confirm panel (the Overlay package can restyle it later) and
   **StopController**.
8. **Frames**: stream, latest frame, encoder, exclusions; `screenshot` tool. Check the overlay is absent from
   frames with the own-app exclusion.
9. **open**, then the tool schemas wired to the MCP server, then the five end-to-end tasks.

### Tests

- Unit (always run): geometry conversions (including a second display left of and above the primary), line
  formatting, pruning, key-combo parsing, risk rules table (block/confirm/allow per row), approval binding
  (approved action hash must match), provenance backstop, log entry encoding and redaction.
- Integration (run when trusted and `SOSIA_UI_TESTS=1`): fixture snapshot; press Save → status
  `did:fx.save`; press Send → gate says confirm and nothing happens without an answer; typing into
  `fx.password` → blocked; `set_value` on `fx.name` reads back; pop-up pick; table select; synthetic click on
  `fx.unlabelled` by frame; marker check (our click is not reported as user input); stale id after the window
  is rebuilt; a timed snapshot under 150 ms for the fixture.
- Manual each milestone: the five tasks in §10.2, timed.

## Open questions

1. **Accessibility for development.** Grant it to VS Code for quick probes, or only to the signed Sosia app?
   Granting it to VS Code gives every extension in it that power. Recommendation: only to the signed app, and
   run `sosia-axprobe` from inside it (a hidden menu item) or as a signed helper.
2. **Which apps.** Confirm or change the ten in §10.1 and the five tasks in §10.2. Slack, WhatsApp and Outlook
   are not installed here; add any the owner uses daily.
3. **Model space vs screen points.** The plan proposes one scaled "model space" per display. If the owner only
   ever uses the built-in display, it is simply screen points; confirm whether external displays matter for the
   prototype.
4. **Does Claude Code resize MCP images**, and do they reach the model at all? (SPEC §7.2 unknown.) Test with a
   grid image and ask for a coordinate.
5. **`AXFrontmost` and `openApplication` activation** from a background agent on macOS 26: measure which brings
   an app forward reliably.
6. **Chrome's tree switch.** Is `AXEnhancedUserInterface` still needed on current Chrome, and does setting it
   back to `false` restore window animations cleanly?
7. **Tahoe's Screen Recording reminder cadence** is undocumented; observe it.
8. **Typing speed vs reliability**: one grapheme per event or chunks of 20, per app class. Measure on the ten
   apps.
9. **Return-sends list** (§7.2) is a guess for chat apps; refine from real use. Per-app overrides of the word
   list are deferred.
10. **Clipboard paste for long text** is off by default; decide whether the owner wants it.

## Sources

- Local SDK headers: `HIServices.framework/Headers/AXUIElement.h`, `CoreGraphics.framework/Headers/CGEvent.h`,
  `CGEventSource.h`, `CGEventTypes.h`, `CGWindow.h`, `ScreenCaptureKit.framework/Headers/SCStream.h`,
  `SCScreenshotManager.h`, `SCError.h` (Xcode 27, macOS 27 SDK).
- Claude image sizing and the computer toolset: the `claude-api` skill reference (`vision-coordinates.md`,
  `tool-use-concepts.md`), read 17 December 2026.
- [Electron accessibility docs (`AXManualAccessibility`)](https://electronjs.org/docs/latest/tutorial/accessibility);
  [Chromium accessibility design (`AXEnhancedUserInterface`)](https://chromium.org/developers/design-documents/accessibility);
  [AXEnhancedUserInterface breaks window managers](https://lists.apple.com/archives/accessibility-dev/2020/Sep/msg00007.html).
- [sharingType none still captured by ScreenCaptureKit on 15.4+](https://developer.apple.com/forums/thread/792152);
  [restricting ScreenCaptureKit capture of an app's windows](https://developer.apple.com/forums/thread/859592).
- [Sequoia monthly screen recording prompts (TidBITS)](https://tidbits.com/2024/08/19/apple-reduces-excessive-sequoia-permission-requests-shifts-to-monthly);
  [15.1 fewer prompts (MacRumors)](https://macrumors.com/2024/10/07/apple-screen-recording-popup-update);
  [Tahoe 26.1 screen recording list needs app bundles](https://developer.apple.com/forums/thread/807898);
  [screen capture permissions disappearing](https://developer.apple.com/forums/thread/818415).
- [Input Monitoring vs Accessibility for event taps](https://developer.apple.com/forums/thread/828052);
  [listen-only tap does not block events](https://developer.apple.com/forums/thread/734237).
- [CGEventPostToPid and background clicks](https://developer.apple.com/forums/thread/724835);
  [two cursors / background clicks write-up](https://bridge.surf/blog/macos-can-support-two-cursors-at-the-same-time).
- [kAXErrorCannotComplete and timeouts](https://lists.apple.com/archives/accessibility-dev/2010/Nov/msg00000.html);
  [busy main thread causes timeouts](https://developer.apple.com/forums/thread/96423).
- [Cooperative activation](https://developer.apple.com/documentation/appkit/passing-control-from-one-app-to-another-with-cooperative-activation);
  [bringing another app forward from a background app](https://developer.apple.com/forums/thread/793253).
