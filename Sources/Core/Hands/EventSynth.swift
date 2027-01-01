import CoreGraphics
import Foundation
import Safety

// Synthetic input (docs/research/eyes-hands-safety.md §4). Every event comes from one private source carrying
// Sosia's marker, so the input watcher can tell it from yours, and with local-event suppression off, so your own
// mouse and keys are never muted after one of ours.

public enum MouseButton: String, Sendable, CaseIterable {
  case left, right, middle
}

/// Checked before every primitive step; throws once Stop or the user's input has halted the run.
public typealias HaltCheck = @Sendable () throws -> Void

/// Owned by the `Hands` actor: `CGEventSource` is not `Sendable`, so this stays on that actor.
public final class EventSynth {
  private let source: CGEventSource
  /// Sosia's own shortcuts, set aside while Sosia presses one of them (plan 41).
  var shortcuts = OwnShortcuts.none

  public init?() {
    guard let source = CGEventSource(stateID: .privateState) else { return nil }
    source.userData = SyntheticMarker.value
    source.localEventsSuppressionInterval = 0
    let permit: CGEventFilterMask = [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents]
    source.setLocalEventsFilterDuringSuppressionState(permit, state: .eventSuppressionStateSuppressionInterval)
    source.setLocalEventsFilterDuringSuppressionState(permit, state: .eventSuppressionStateRemoteMouseDrag)
    self.source = source
  }

  /// Where your pointer is now (Quartz).
  public static func pointer() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }

  // MARK: Mouse

  public func move(to point: CGPoint) {
    post(mouse(.mouseMoved, at: point, button: .left, clickState: 0, flags: []))
  }

  /// Move, then down and up `count` times (research §4.2 timings). The up is always sent once the down was.
  public func click(
    at point: CGPoint, button: MouseButton = .left, count: Int = 1, flags: CGEventFlags = [], check: HaltCheck
  ) async throws {
    try check()
    move(to: point)
    try await pause(.milliseconds(25))
    let (down, up, cgButton) = Self.types(button)
    for click in 1...max(1, min(3, count)) {
      try check()
      post(mouse(down, at: point, button: cgButton, clickState: click, flags: flags))
      try? await Task.sleep(for: .milliseconds(40))
      // The up goes even if a halt came in between: a button left down confuses every app.
      post(mouse(up, at: point, button: cgButton, clickState: click, flags: flags))
      if click < count { try await pause(.milliseconds(60)) }
    }
  }

  public static let dragSteps = 15

  /// Down at `from`, about 15 drag steps over 200 ms, up at `to`. The up is sent whatever happens.
  public func drag(from: CGPoint, to: CGPoint, steps: Int = dragSteps, check: HaltCheck) async throws {
    try check()
    move(to: from)
    try await pause(.milliseconds(25))
    post(mouse(.leftMouseDown, at: from, button: .left, clickState: 1, flags: []))
    var last = from
    defer { post(mouse(.leftMouseUp, at: last, button: .left, clickState: 1, flags: [])) }
    let steps = max(1, steps)
    for step in 1...steps {
      try check()
      let t = Double(step) / Double(steps)
      last = CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
      post(mouse(.leftMouseDragged, at: last, button: .left, clickState: 1, flags: []))
      try await pause(.milliseconds(14))
    }
  }

  /// Down at the first of `places`, through each of them at `StrokePath.pace`, up at the last (plan 97). The up is sent
  /// whatever happens. Each wait is at least the pace, so no two places fall in one frame of the app's.
  public func stroke(along places: [CGPoint], check: HaltCheck) async throws {
    guard let first = places.first else { return }
    try check()
    move(to: first)
    try await pause(.milliseconds(25))
    post(mouse(.leftMouseDown, at: first, button: .left, clickState: 1, flags: []))
    var last = first
    defer { post(mouse(.leftMouseUp, at: last, button: .left, clickState: 1, flags: [])) }
    for place in places.dropFirst() {
      try await pause(StrokePath.pace)
      try check()
      last = place
      post(mouse(.leftMouseDragged, at: last, button: .left, clickState: 1, flags: []))
    }
    // The last place gets its own frame too, before the button goes up.
    try await pause(StrokePath.pace)
  }

  /// Scrolls the window under `point` by `notches`, each about 60 points and one event (plan 100: two of 30 took twice as long).
  public func scroll(at point: CGPoint, dx: Int, dy: Int, check: HaltCheck) async throws {
    try check()
    move(to: point)
    try await pause(.milliseconds(25))
    let steps = max(abs(dx), abs(dy))
    for _ in 0..<steps {
      try check()
      let wheelY = Int32(dy == 0 ? 0 : (dy > 0 ? -60 : 60))
      let wheelX = Int32(dx == 0 ? 0 : (dx > 0 ? -60 : 60))
      let event = CGEvent(
        scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: wheelY, wheel2: wheelX, wheel3: 0)
      // The source remembers a shortcut's ⌘, and ⌘ with a scroll is a zoom (plan 100).
      event?.flags = []
      post(event)
      try await pause(.milliseconds(10))
    }
  }

  // MARK: Keyboard

  /// Types `text` one character at a time, layout-free; newline and tab go as real keys (research §4.3).
  public func type(_ text: String, check: HaltCheck) async throws {
    for character in text {
      try check()
      switch character {
      case "\n", "\r", "\r\n": try await press(KeyChord("return"), code: KeyCodes.returnKey, check: check)
      case "\t": try await press(KeyChord("tab"), code: KeyCodes.tab, check: check)
      default:
        let units = Array(String(character).utf16)
        for down in [true, false] {
          guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
          event.flags = []
          event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
          post(event)
        }
      }
      try await pause(.milliseconds(6))
    }
  }

  /// Types one line into an app that isn't in front (plan 76): the events go to it alone, never to the app in front.
  public func type(_ line: String, toApp pid: pid_t, check: HaltCheck) async throws {
    for character in line {
      try check()
      let units = Array(String(character).utf16)
      for down in [true, false] {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
        event.flags = []
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        event.postToPid(pid)
      }
      try await pause(.milliseconds(6))
    }
  }

  /// Return, for an app that isn't in front (plan 81).
  public func pressReturn(toApp pid: pid_t) async throws {
    for down in [true, false] {
      guard let event = CGEvent(keyboardEventSource: source, virtualKey: KeyCodes.returnKey, keyDown: down) else {
        continue
      }
      event.flags = []
      event.postToPid(pid)
      try await pause(.milliseconds(12))
    }
  }

  /// Keys one after another, `gap` apart, such as a game's moves (plan 16). Stop or the user's input ends the
  /// sequence before the next key.
  public func keys(_ chords: [KeyChord], gap: Duration, check: HaltCheck) async throws {
    for (index, chord) in chords.enumerated() {
      guard let code = KeyCodes.code(for: chord.key) else { continue }
      if index > 0 { try await pause(gap) }
      try check()
      try await press(chord, code: code, check: check)
    }
  }

  /// One key. If it is one of Sosia's own shortcuts, that shortcut is off until the press has reached the front
  /// app, so it goes there rather than to Sosia (plan 41). Stop or the user's input since it was set aside means
  /// no press.
  private func press(_ chord: KeyChord, code: UInt16, check: HaltCheck) async throws {
    let token = await shortcuts.setAside(chord)
    do { try check() } catch {
      if let token { await shortcuts.restore(token, false) }
      throw error
    }
    keyStroke(code: code, flags: KeyMap.flags(chord.modifiers))
    if let token { await shortcuts.restore(token, true) }
  }

  // MARK: -

  private func keyStroke(code: UInt16, flags: CGEventFlags) {
    for down in [true, false] {
      guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
      event.flags = flags
      post(event)
    }
  }

  private func mouse(
    _ type: CGEventType, at point: CGPoint, button: CGMouseButton, clickState: Int, flags: CGEventFlags
  ) -> CGEvent? {
    let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)
    event?.setIntegerValueField(.mouseEventClickState, value: Int64(clickState))
    event?.flags = flags
    return event
  }

  private func post(_ event: CGEvent?) {
    event?.post(tap: .cghidEventTap)
  }

  private func pause(_ duration: Duration) async throws {
    try await Task.sleep(for: duration)
  }

  private static func types(_ button: MouseButton) -> (CGEventType, CGEventType, CGMouseButton) {
    switch button {
    case .left: (.leftMouseDown, .leftMouseUp, .left)
    case .right: (.rightMouseDown, .rightMouseUp, .right)
    case .middle: (.otherMouseDown, .otherMouseUp, .center)
    }
  }
}

/// Modifier names to event flags.
public enum KeyMap {
  public static func flags(_ modifiers: Set<KeyModifier>) -> CGEventFlags {
    var flags: CGEventFlags = []
    for modifier in modifiers {
      switch modifier {
      case .cmd: flags.insert(.maskCommand)
      case .shift: flags.insert(.maskShift)
      case .alt: flags.insert(.maskAlternate)
      case .ctrl: flags.insert(.maskControl)
      case .fn: flags.insert(.maskSecondaryFn)
      }
    }
    return flags
  }
}
