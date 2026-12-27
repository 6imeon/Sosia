import AXKit
import ApplicationServices
import CoreGraphics
import Foundation
import Safety

// Acting (SPEC §8.2; docs/research/eyes-hands-safety.md §2, §4, §5). Accessibility actions first, synthetic events
// second. Every run holds a ticket from the stop controller and checks it before each primitive step, so Stop or
// your own input halts it between one character, click or key and the next. Nothing here decides whether a step is
// safe: the tool host asks the risk rules and the confirm gate first.

public enum HandsError: Error, Sendable, Equatable {
  case ax(AXFailure)
  case halted(StopController.Halt)
  case notFound(String)
  case failed(String)

  public var words: String {
    switch self {
    case .ax(let failure): failure.words
    case .halted(let halt): halt.words
    case .notFound(let what): "not_found: \(what)"
    case .failed(let what): "failed: \(what)"
    }
  }
}

/// How a step was done, and whether anything visibly changed.
public struct StepResult: Sendable, Equatable {
  public enum Via: String, Sendable {
    /// `script`: an app's own scripting commands (plan 14).
    case ax, events, launch, script
  }

  public var via: Via
  /// Nil when not checked (synthetic events); false when an accessibility action left everything as it was.
  public var changed: Bool?
  public var elapsed: Duration
  /// What the step found out, told to the model in place of the usual words, such as a player's state.
  public var said: String?

  public init(via: Via, changed: Bool?, elapsed: Duration, said: String? = nil) {
    self.via = via
    self.changed = changed
    self.elapsed = elapsed
    self.said = said
  }

  public var words: String {
    if let said { return "ok: \(said)" }
    let ms = elapsed.wholeMilliseconds
    let change =
      switch changed {
      case true?: ", changed"
      case false?:
        ", no visible change: check the snapshot; try a click on the element if it should have done something"
      case nil: ""
      }
    return "ok via \(via.rawValue) in \(ms) ms\(change)"
  }
}

public actor Hands {
  let ax: AXService
  let synth: EventSynth
  private let stop: StopController
  public nonisolated let launcher: AppLauncher
  /// Awaited before a synthetic mouse step starts and after it ends, so Sosia's own cards are out of its way first
  /// (plan 63), and the overlay can say it is using your pointer.
  private let usingPointer: @Sendable (Bool) async -> Void
  /// For pasting a drawing, with the user's own contents put back after (plan 20).
  let pasteboard: any Pasteboard

  public init?(
    ax: AXService, stop: StopController, launcher: AppLauncher = AppLauncher(),
    pasteboard: any Pasteboard = SystemPasteboard(), usingPointer: @escaping @Sendable (Bool) async -> Void = { _ in },
    shortcuts: OwnShortcuts = .none
  ) {
    guard let synth = EventSynth() else { return nil }
    synth.shortcuts = shortcuts
    self.ax = ax
    self.synth = synth
    self.stop = stop
    self.launcher = launcher
    self.pasteboard = pasteboard
    self.usingPointer = usingPointer
  }

  // MARK: Accessibility

  /// Acts on a snapshot element, then waits up to 300 ms for something to change.
  public func act(_ id: ElementID, _ action: UIAction) async throws(HandsError) -> StepResult {
    try await run { _ in
      let start = ContinuousClock.now
      let changed = try await ax.run { service throws(HandsError) -> Bool in
        let entry: AXService.Entry
        do throws(AXFailure) { entry = try service.entry(id) } catch { throw .ax(error) }
        let app = AXRead.app(entry.app.pid)
        let before = AXActions.fingerprint(entry.element, app: app)
        do throws(AXFailure) { try AXActions.perform(action, on: entry.element) } catch { throw .ax(error) }
        return Self.settle(entry.element, app: app, before: before)
      }
      return StepResult(via: .ax, changed: changed, elapsed: .now - start)
    }
  }

  /// Presses a menu bar item by path in `app`.
  public func menu(_ path: [String], in app: AppInfo) async throws(HandsError) -> StepResult {
    try await run { _ in
      let start = ContinuousClock.now
      try await ax.run { _ throws(HandsError) in
        do throws(AXFailure) { try AXActions.menu(path, app: AXRead.app(app.pid)) } catch .noValue {
          throw .notFound("no menu item \(path.joined(separator: " → ")) in \(app.name)")
        } catch { throw .ax(error) }
      }
      return StepResult(via: .ax, changed: nil, elapsed: .now - start)
    }
  }

  /// The element's frame now (Quartz), for clicking it or drawing on it.
  public func frame(of id: ElementID) async throws(HandsError) -> CGRect {
    try await ax.run { service throws(HandsError) -> CGRect in
      let entry: AXService.Entry
      do throws(AXFailure) { entry = try service.entry(id) } catch { throw .ax(error) }
      guard let frame = AXRead.frame(entry.element) ?? entry.node.frame else {
        throw .notFound("\(id) has no position on screen")
      }
      return frame
    }
  }

  // MARK: Events

  public func click(
    at point: CGPoint, button: MouseButton = .left, count: Int = 1, modifiers: Set<KeyModifier> = [],
    dragTo: CGPoint? = nil, along path: [CGPoint]? = nil
  ) async throws(HandsError) -> StepResult {
    try await run { check in
      let start = ContinuousClock.now
      try await withPointer(check) {
        if let path {
          try await synth.stroke(along: path, check: check)
        } else if let dragTo {
          try await synth.drag(from: point, to: dragTo, check: check)
        } else {
          try await synth.click(at: point, button: button, count: count, flags: KeyMap.flags(modifiers), check: check)
        }
      }
      return StepResult(via: .events, changed: nil, elapsed: .now - start)
    }
  }

  public func scroll(at point: CGPoint, dx: Int, dy: Int) async throws(HandsError) -> StepResult {
    try await run { check in
      let start = ContinuousClock.now
      try await withPointer(check) { try await synth.scroll(at: point, dx: dx, dy: dy, check: check) }
      return StepResult(via: .events, changed: nil, elapsed: .now - start)
    }
  }

  /// Runs `body` with the pointer, once Sosia's own cards are out of its way. Your pointer goes back where it was,
  /// unless you moved it meanwhile (then this run has already halted): it never pulls away from your own hand.
  func withPointer(_ check: HaltCheck, _ body: () async throws -> Void) async throws {
    let home = EventSynth.pointer()
    await usingPointer(true)
    do {
      try await body()
      try check()
      synth.move(to: home)
    } catch {
      await usingPointer(false)
      throw error
    }
    await usingPointer(false)
  }

  /// Types into the focused element of `app`, focusing `into` first if given. Long text is pasted (plan 100).
  public func type(_ text: String, in app: AppInfo, into id: ElementID?) async throws(HandsError) -> StepResult {
    try await run { check in
      let start = ContinuousClock.now
      await launcher.bringToFront(app)
      if let id { _ = try await focus(id) }
      var said: String?
      let (body, returns) = LongText.parts(text)
      if LongText.isPasted(body, into: await focusedFacts(in: app)), !(await pasteboard.holdsSecret()) {
        switch try await paste(body, in: app, check: check) {
        case .whole: if returns > 0 { try await synth.type(String(repeating: "\n", count: returns), check: check) }
        case .unsure: said = returns > 0 ? LongText.notSent : LongText.unsure
        case .refused: try await synth.type(text, check: check)
        }
      } else {
        try await synth.type(text, check: check)
      }
      return StepResult(via: .events, changed: nil, elapsed: .now - start, said: said)
    }
  }

  /// Types one line into `app` where it is, behind the owner's (plan 76). It stops if the owner comes to that app.
  /// `changed` says whether the field took it: some apps take no keys while behind.
  public func typeBehind(_ line: String, in app: AppInfo, into id: ElementID?) async throws(HandsError) -> StepResult {
    try await run { check in
      let start = ContinuousClock.now
      if let id { _ = try await focus(id) }
      // The letters go to whatever has the keyboard in that app: it must be the one meant, and no password field.
      let before = await ax.run { service in
        Self.focused(in: app.pid, meant: id.flatMap { try? service.entry($0).element })
      }
      guard let before else { throw HandsError.notFound("a field with the keyboard in \(app.name)") }
      try await synth.type(line, toApp: app.pid) {
        try check()
        guard Apps.front()?.pid != app.pid else { throw StopController.Halt.userTookOver }
      }
      var changed = false
      for _ in 0..<8 where !changed {
        try await Task.sleep(for: .milliseconds(40))
        changed = await ax.run { _ in Self.focused(in: app.pid, meant: nil) } != before
      }
      return StepResult(via: .events, changed: changed, elapsed: .now - start)
    }
  }

  /// Presses Return in `app` where it is, behind the owner's (plan 81), and only while its keyboard is in `id`.
  public func returnBehind(in app: AppInfo, on id: ElementID) async throws(HandsError) -> StepResult {
    try await run { check in
      let start = ContinuousClock.now
      _ = try await focus(id)
      let before = await ax.run { service in
        Self.focused(in: app.pid, meant: try? service.entry(id).element)
      }
      guard let before else { throw HandsError.notFound("a field with the keyboard in \(app.name)") }
      try check()
      guard Apps.front()?.pid != app.pid else { throw StopController.Halt.userTookOver }
      try await synth.pressReturn(toApp: app.pid)
      var changed = false
      for _ in 0..<8 where !changed {
        try await Task.sleep(for: .milliseconds(40))
        changed = await ax.run { _ in Self.focused(in: app.pid, meant: nil) } != before
      }
      return StepResult(via: .events, changed: changed, elapsed: .now - start)
    }
  }

  /// What the field with the keyboard in an app holds, to see it change. Nil when there is none, when it is a password
  /// field, or when it is neither `meant` nor inside it.
  private static func focused(in pid: pid_t, meant: AXUIElement?) -> [String]? {
    let app = AXRead.app(pid)
    guard let element = AXRead.element(app, kAXFocusedUIElementAttribute),
      AXRead.string(AXRead.copy(element, kAXSubroleAttribute)) != kAXSecureTextFieldSubrole
    else { return nil }
    if let meant {
      var here: AXUIElement? = element
      for _ in 0..<6 {
        guard let now = here, !CFEqual(now, meant) else { break }
        here = AXRead.element(now, kAXParentAttribute)
      }
      guard let here, CFEqual(here, meant) else { return nil }
    }
    return AXActions.fingerprint(element, app: app)
  }

  /// A key or shortcut, pressed `times` times 30 ms apart.
  public func key(_ chord: KeyChord, times: Int, in app: AppInfo) async throws(HandsError) -> StepResult {
    try await keys(Array(repeating: chord, count: max(1, times)), gap: .milliseconds(30), in: app)
  }

  /// Keys pressed in order in one step (plan 16).
  public func keys(_ chords: [KeyChord], gap: Duration, in app: AppInfo) async throws(HandsError) -> StepResult {
    try await run { check in
      let start = ContinuousClock.now
      await launcher.bringToFront(app)
      try await synth.keys(chords, gap: gap, check: check)
      return StepResult(via: .events, changed: nil, elapsed: .now - start)
    }
  }

  // MARK: Opening

  public func open(app url: URL, behind: Bool = false) async throws(HandsError) -> AppInfo {
    try await run { _ in
      do { return try await launcher.open(app: url, behind: behind) } catch {
        throw HandsError.failed("couldn't open the app")
      }
    }
  }

  public func open(url: URL, with app: URL?, behind: Bool = false) async throws(HandsError) {
    try await run { _ in
      do { try await launcher.open(url: url, with: app, behind: behind) } catch {
        throw HandsError.failed("couldn't open the link")
      }
    }
  }

  // MARK: -

  private func focus(_ id: ElementID) async throws(HandsError) -> Bool {
    try await ax.run { service throws(HandsError) -> Bool in
      do throws(AXFailure) {
        try AXActions.perform(.focus, on: service.entry(id).element)
      } catch {
        throw .ax(error)
      }
      return true
    }
  }

  /// One acting run: a ticket from the stop controller, a halt check for each step, and errors mapped.
  func run<T: Sendable>(_ body: (HaltCheck) async throws -> T) async throws(HandsError) -> T {
    let ticket = stop.begin()
    defer { stop.end(ticket) }
    let stop = stop
    let check: HaltCheck = {
      try stop.check(ticket)
      try Task.checkCancellation()
    }
    do {
      try stop.check(ticket)
      return try await body(check)
    } catch let error as HandsError {
      throw error
    } catch let halt as StopController.Halt {
      throw .halted(halt)
    } catch is CancellationError {
      throw .halted(.stopped)
    } catch {
      throw .failed(String(describing: error))
    }
  }

  /// Polls the fingerprint every 40 ms for up to 300 ms; true as soon as it changes.
  private static func settle(_ element: AXUIElement, app: AXUIElement, before: [String]) -> Bool {
    for _ in 0..<8 {
      Thread.sleep(forTimeInterval: 0.04)
      if AXActions.fingerprint(element, app: app) != before { return true }
    }
    return false
  }
}
