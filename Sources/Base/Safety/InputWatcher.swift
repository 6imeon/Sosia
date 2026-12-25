import ApplicationServices
import CoreGraphics
import Foundation
import Synchronization
import os

/// The mark on every event Sosia posts (docs/research/eyes-hands-safety.md §4.1): "SOSIA" and a version, in the
/// event source's user data.
public enum SyntheticMarker {
  public static let value: Int64 = 0x534F_5349_4100_0001

  /// Whether an event came from Sosia: our marker, or our own process as a second check.
  public static func isOurs(userData: Int64, sourcePID: Int64, ownPID: Int64 = Int64(getpid())) -> Bool {
    userData == value || (sourcePID != 0 && sourcePID == ownPID)
  }

  /// Whether an event came from Sosia, read from the event itself.
  public static func isOurs(_ event: CGEvent) -> Bool {
    isOurs(
      userData: event.getIntegerValueField(.eventSourceUserData),
      sourcePID: event.getIntegerValueField(.eventSourceUnixProcessID))
  }
}

/// Your input wins (SPEC §8.2.4; research §5). A listen-only event tap: it can't block or delay anything. Any real
/// key press, click or scroll, or a pointer move of 3 points or more, counts as the user taking over. Our own
/// events carry the marker and are ignored. Key and button releases don't count, so the Return that approved an
/// action can't pause it.
///
/// Needs Accessibility, which lets an app listen too (plan 79). While Secure Event Input is on, keys don't reach the tap; clicks still do.
public final class InputWatcher: Sendable {
  public enum Kind: Sendable, Equatable {
    case key
    case click
    case scroll
    case move
  }

  /// One input from the user: its kind, where the pointer was (Quartz), whether a key was Return, and whether it
  /// was one of Sosia's own shortcuts. Nothing else about keys leaves the tap (CLAUDE.md: never log keys).
  public struct Input: Sendable, Equatable {
    public var kind: Kind
    public var location: CGPoint
    public var isReturn: Bool
    /// A key that is one of Sosia's shortcuts, such as mute (plan 44): the owner is using Sosia, not the app.
    public var isShortcut: Bool
    /// A key typed to Sosia itself, or the shortcut to begin (plan 69): between steps it isn't a takeover.
    public var isToSosia: Bool
    /// ⌘Tab or ⌘`, which can bring another app forward (plan 76).
    public var isSwitch: Bool

    /// A click, Return (as in Spotlight) or a switch: any may have brought another app forward.
    public var mayReachAnApp: Bool { kind == .click || isReturn || isSwitch }

    public init(
      _ kind: Kind, at location: CGPoint = .zero, isReturn: Bool = false, isShortcut: Bool = false,
      isToSosia: Bool = false, isSwitch: Bool = false
    ) {
      self.isSwitch = isSwitch
      self.isToSosia = isToSosia
      self.kind = kind
      self.location = location
      self.isReturn = isReturn
      self.isShortcut = isShortcut
    }
  }

  /// Return, and the keypad's Enter.
  static let returnKeys: Set<Int64> = [Int64(KeyCodes.returnKey), Int64(KeyCodes.keypadEnter)]

  /// Tab and `, which switch apps and windows with ⌘.
  static let switchKeys: Set<Int64> = [48, 50]

  /// Pure, so the rule can be tested: whether an event of `type` from this source is the user's.
  public static func classify(
    _ type: CGEventType, userData: Int64, sourcePID: Int64, ownPID: Int64 = Int64(getpid())
  ) -> Kind? {
    if SyntheticMarker.isOurs(userData: userData, sourcePID: sourcePID, ownPID: ownPID) { return nil }
    switch type {
    case .keyDown: return .key
    case .leftMouseDown, .rightMouseDown, .otherMouseDown: return .click
    case .scrollWheel: return .scroll
    case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: return .move
    default: return nil
    }
  }

  /// Pointer moves smaller than this, added up, are jitter.
  static let jitter: Double = 3

  private let state = Mutex(WatcherState())
  private let onInput: @Sendable (Input) -> Void
  private let isShortcut: @Sendable (_ keyCode: Int64, _ flags: CGEventFlags) -> Bool
  private let isToSosia: @Sendable (_ keyCode: Int64, _ flags: CGEventFlags) -> Bool
  private static let log = Logger(subsystem: "app.sosia", category: "input")

  /// `onInput` and `isShortcut` run on the tap's thread: keep them short. `isShortcut` tells a key press that is
  /// one of Sosia's own shortcuts, and `isToSosia` one that is for Sosia itself.
  public init(
    isShortcut: @escaping @Sendable (_ keyCode: Int64, _ flags: CGEventFlags) -> Bool = { _, _ in false },
    isToSosia: @escaping @Sendable (_ keyCode: Int64, _ flags: CGEventFlags) -> Bool = { _, _ in false },
    onInput: @escaping @Sendable (Input) -> Void
  ) {
    self.isShortcut = isShortcut
    self.isToSosia = isToSosia
    self.onInput = onInput
  }

  /// Starts the tap on its own thread. Returns false without Accessibility, or when macOS keeps the keys from it.
  @discardableResult
  public func start() -> Bool {
    guard AXIsProcessTrusted() else { return false }
    if isRunning { return true }
    // One that macOS ended, say because Accessibility was turned off and on again, makes way for a new one.
    stop()
    let started = DispatchSemaphore(value: 0)
    let ok = Mutex(false)
    let alive = Alive()
    let thread = Thread { [self] in
      let port = install()
      ok.withLock { $0 = port != nil }
      started.signal()
      guard let port else { return }
      // Short slices, so the thread ends soon after `stop()` even if a stop of the run loop is missed.
      while alive.on.withLock({ $0 }) {
        CFRunLoopRunInMode(.defaultMode, 0.5, false)
      }
      CGEvent.tapEnable(tap: port, enable: false)
      CFMachPortInvalidate(port)
    }
    thread.name = "app.sosia.input"
    thread.qualityOfService = .userInteractive
    state.withLock { $0.alive = alive }
    thread.start()
    started.wait()
    let installed = ok.withLock { $0 }
    if !installed { stop() }
    return installed
  }

  /// Whether the tap is installed and listening: without it, Sosia can't tell that the user has taken over.
  public var isRunning: Bool {
    state.withLock { box in box.port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }
  }

  public func stop() {
    let (alive, runLoop, port) = state.withLock { box -> (Alive?, CFRunLoop?, CFMachPort?) in
      defer { box = WatcherState() }
      return (box.alive, box.runLoop, box.port)
    }
    alive?.on.withLock { $0 = false }
    if let port { CGEvent.tapEnable(tap: port, enable: false) }
    if let runLoop { CFRunLoopStop(runLoop) }
  }

  /// Starts counting pointer movement afresh, when an acting run begins.
  public func resetMovement() {
    state.withLock { box in
      box.moved = 0
      box.lastPoint = nil
    }
  }

  /// One tap is made at a time, so a new one can be told from the others in the system's list.
  private static let making = NSLock()

  private static let mask: CGEventMask = {
    let types: [CGEventType] = [
      .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .mouseMoved, .leftMouseDragged,
      .rightMouseDragged, .otherMouseDragged,
    ]
    return types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
  }()

  /// A tap that hears everything in `mask`, or nil. Without permission macOS may make one but clear the keys from its
  /// mask (CGEvent.h), and Sosia would never notice the owner typing. So the system's list of taps is read back.
  private static func makeTap(_ callback: CGEventTapCallBack, _ info: UnsafeMutableRawPointer?) -> CFMachPort? {
    making.lock()
    defer { making.unlock() }
    let before = Set(ownTaps().map(\.eventTapID))
    guard
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
        callback: callback, userInfo: info)
    else { return nil }
    guard ownTaps().contains(where: { !before.contains($0.eventTapID) && $0.eventsOfInterest == mask }) else {
      CFMachPortInvalidate(port)
      return nil
    }
    return port
  }

  private static func ownTaps() -> [CGEventTapInformation] {
    var count: UInt32 = 0
    guard CGGetEventTapList(0, nil, &count) == .success else { return [] }
    // Room for taps that other apps add meanwhile.
    var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count) + 16)
    guard CGGetEventTapList(UInt32(taps.count), &taps, &count) == .success else { return [] }
    return taps.prefix(Int(count)).filter { $0.tappingProcess == getpid() }
  }

  /// Whether macOS keeps the owner's keys from Sosia although it has Accessibility: then it needs Input Monitoring too.
  /// Hears nothing: the tap it tries is gone before any event reaches it.
  public static var keysWithheld: Bool {
    guard AXIsProcessTrusted() else { return false }
    guard let port = makeTap({ _, _, event, _ in Unmanaged.passUnretained(event) }, nil) else { return true }
    CFMachPortInvalidate(port)
    return false
  }

  private func install() -> CFMachPort? {
    guard let port = Self.makeTap(inputWatcherCallback, Unmanaged.passUnretained(self).toOpaque()) else {
      Self.log.error("the input tap didn't install, or macOS keeps the keys from it")
      return nil
    }
    let source = CFMachPortCreateRunLoopSource(nil, port, 0)
    let runLoop = CFRunLoopGetCurrent()
    CFRunLoopAddSource(runLoop, source, .commonModes)
    CGEvent.tapEnable(tap: port, enable: true)
    state.withLock { box in
      box.port = port
      box.runLoop = runLoop
    }
    return port
  }

  fileprivate func handle(_ type: CGEventType, _ event: CGEvent) {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let port = state.withLock({ $0.port }) { CGEvent.tapEnable(tap: port, enable: true) }
      return
    }
    guard
      let kind = Self.classify(
        type, userData: event.getIntegerValueField(.eventSourceUserData),
        sourcePID: event.getIntegerValueField(.eventSourceUnixProcessID))
    else { return }
    if kind == .move {
      let point = event.location
      let enough = state.withLock { box -> Bool in
        if let last = box.lastPoint { box.moved += hypot(point.x - last.x, point.y - last.y) }
        box.lastPoint = point
        return box.moved >= Self.jitter
      }
      guard enough else { return }
    }
    let code = event.getIntegerValueField(.keyboardEventKeycode)
    let isReturn = kind == .key && Self.returnKeys.contains(code)
    let isShortcut = kind == .key && self.isShortcut(code, event.flags)
    let isToSosia = kind == .key && self.isToSosia(code, event.flags)
    let isSwitch = kind == .key && Self.switchKeys.contains(code) && event.flags.contains(.maskCommand)
    onInput(
      Input(
        kind, at: event.location, isReturn: isReturn, isShortcut: isShortcut, isToSosia: isToSosia,
        isSwitch: isSwitch))
  }
}

/// Whether one tap thread should keep running.
private final class Alive: Sendable {
  let on = Mutex(true)
}

/// The tap's thread flag, run loop and port, and the pointer movement so far.
// Safe: it lives only inside `InputWatcher.state`'s mutex, so every read and write is under the lock. The CF objects
// are used on the tap's own thread, apart from `CFRunLoopStop` and `CGEvent.tapEnable`, which may be called from any
// thread.
private struct WatcherState: @unchecked Sendable {
  var alive: Alive?
  var runLoop: CFRunLoop?
  var port: CFMachPort?
  var moved: Double = 0
  var lastPoint: CGPoint?
}

private func inputWatcherCallback(
  proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
  if let userInfo {
    Unmanaged<InputWatcher>.fromOpaque(userInfo).takeUnretainedValue().handle(type, event)
  }
  return Unmanaged.passUnretained(event)
}
