import AXKit
import Brain
import CoreGraphics
import Eyes

/// Looking: `ui_snapshot` and `screenshot`, and the look after each step.
nonisolated extension SosiaToolHost {
  func snapshot(_ args: ToolArgs) async throws -> ToolResult {
    let scopeName = try args.choice(
      "scope", from: ["window", "focused", "menubar", "app", "element"], default: "window")
    let scope: SnapshotScope
    switch scopeName {
    case "focused": scope = .focused
    case "menubar": scope = .menubar(path: try args.strings("menu") ?? [])
    case "app": scope = .app
    case "element":
      guard let id = try args.id() else { throw Failure("bad_args: scope=element needs an id") }
      scope = .element(id)
    default: scope = .window
    }
    let app: AppInfo
    if let name = try args.string("app") {
      guard let found = Apps.running(named: name) else {
        throw Failure("not_found: \(name) isn't running; open it first")
      }
      app = found
    } else {
      app = try frontApp()
    }
    let snapshot = try await look(app, scope: scope)
    await keepLookedAt(snapshot)
    return await withFrame(snapshot, [.text(tellLook(snapshot, afterStep: false))])
  }

  func screenshot(_ args: ToolArgs) async throws -> ToolResult {
    let number = try args.display()
    var display = try display(number)
    let region = try args.rect("region")
    // A task sees only its own app's windows, without bringing it forward (plan 34): on the display its app is on,
    // unless it named one or the owner limited Sosia to one.
    let only = try task.map { _ in try frontApp() }
    if let only, number == 0, parts.fence.current == nil, let id = await parts.capture.display(showing: only.pid),
      let shown = parts.displays().first(where: { $0.id == id })
    {
      display = shown
    }
    let frame: ScreenFrame
    do throws(CaptureError) {
      if region != nil || only != nil {
        frame = try await parts.capture.capture(display: display, region: region, only: only)
      } else {
        frame = try await parts.capture.frame(of: display)
      }
    } catch .notAllowed {
      await need(.screenRecording)
      throw CaptureError.notAllowed
    } catch {
      throw error
    }
    state.withLock { $0.lastDisplay = display.id }
    return ToolResult(content: [.text(frame.caption), .image(frame.jpeg, mimeType: "image/jpeg")])
  }

  /// A snapshot of `app`, kept as the latest for the provenance rule and the step labels. `asking` false: a look
  /// nobody asked for (the turn note's) doesn't raise the Accessibility prompt.
  /// `keep` says, once the snapshot is taken, whether it still counts: the turn note's look gives up past its time
  /// limit (plan 33).
  /// `isWhole`: for steps that find a control by its words, past what the model is shown of a long page (plan 112).
  func look(
    _ app: AppInfo, scope: SnapshotScope = .window, asking: Bool = true, isWhole: Bool = false,
    keep: @Sendable () -> Bool = { true }
  ) async throws -> UISnapshot {
    let wake = wakes.withLock { $0 }
    // Checked before the snapshot is taken, so a refused look doesn't push out the ids of the last good one.
    try await checkFence(before: app, scope: scope)
    if let refusal = await stageRefusal(in: app) { throw Failure(refusal) }
    let snapshot: UISnapshot
    do throws(SnapshotError) {
      var eyes = parts.snapshotter
      if isWhole { eyes.limits = .whole }
      snapshot = try await eyes.snapshot(of: app, scope: scope)
    } catch .notTrusted {
      if asking { await need(.accessibility) }
      throw SnapshotError.notTrusted
    } catch {
      throw error
    }
    // A window off the screen the owner limited Sosia to isn't read, so its text never reaches the model (plan 28).
    try checkFence(snapshot)
    // Sosia slept, or the caller gave up, while the snapshot was taken: its ids and text belong to nothing now.
    guard wakes.withLock({ $0 }) == wake, keep() else { throw Failure("stopped: the look is no longer wanted") }
    saw(snapshot)
    return snapshot
  }

  /// Keeps a look as the latest.
  func saw(_ snapshot: UISnapshot) {
    let isPaused = parts.stop.halted != nil
    state.withLock { state in
      state.latest = snapshot
      // What the owner brought up while they had taken over isn't where the job was (plan 118).
      if !isPaused { state.workingIn = snapshot }
      state.lastDisplay = snapshot.display.id
      state.screenText = String((state.screenText + "\n" + snapshot.screenText).suffix(Self.screenTextLimit))
    }
  }

  /// What came after a step, for the look that follows it (plan 16).
  struct AfterStep: Sendable {
    /// When the step's last event or action was done: a frame from before this is out of date.
    var end: ContinuousClock.Instant
    /// How the screen settled, when Sosia waited for it.
    var settle: SettleRule.Outcome?
    /// The step was keys, a click at a point, a scroll or a drag: synthetic events whose effect the accessibility
    /// tree may not show. Typing is events too, but the tree shows what was typed.
    var events: Bool
  }

  /// Whether a look carries a screenshot: when the snapshot is too thin to act on (SPEC §8.1: attach, don't ask),
  /// and always after a step made of synthetic events, such as a game move (plan 16).
  static func wantsFrame(thin: Bool, after: AfterStep?) -> Bool { thin || after?.events == true }

  /// Adds a screenshot when `wantsFrame` says so. After a step, only a frame from after it.
  private func withFrame(_ snapshot: UISnapshot, _ content: [ToolContent], after: AfterStep? = nil) async
    -> ToolResult
  {
    // A menu-bar look may be on another screen; no picture of a screen outside the limit (plan 28).
    let onLimit = parts.fence.current.map { $0.id == snapshot.display.id } ?? true
    guard Self.wantsFrame(thin: snapshot.isThin, after: after), ScreenCapture.allowed, onLimit,
      var frame = try? await frame(of: snapshot, after: after)
    else { return ToolResult(content: content) }
    frame.settle = after?.settle
    return ToolResult(content: content + [.text(frame.caption), .image(frame.jpeg, mimeType: "image/jpeg")])
  }

  /// The frame for a look. A task's look outside a step shows only the looked-at app's windows, as that app may be
  /// behind the owner's (plan 34); after a step done in front, the stream's frame from after it is used.
  /// In a presentation only its own app's windows are ever seen (plan 111).
  func frame(of snapshot: UISnapshot, after: AfterStep?) async throws(CaptureError) -> ScreenFrame {
    let isOnStage = task == nil && parts.present?.isOn == true
    if isOnStage || task != nil && (after == nil || Apps.front()?.pid != snapshot.app.pid) {
      return try await parts.capture.capture(display: snapshot.display, region: nil, only: snapshot.app)
    }
    return try await parts.capture.frame(of: snapshot.display, newerThan: after?.end)
  }

  /// A line about the step, then a fresh look at the front app.
  func report(_ line: String, app: AppInfo?, after: AfterStep? = nil) async -> ToolResult {
    await timedReport(line, app: app, after: after).result
  }

  /// `report`, with how long its look and its frame took (plan 33): nil for one not taken.
  /// `isFollowed`: another step comes after this one in the same reply, and its look is the one the model can use. This look is
  /// still taken, for the safety rules, but not sent (plan 100).
  func timedReport(_ line: String, app: AppInfo?, after: AfterStep?, isFollowed: Bool = false) async
    -> (result: ToolResult, look: Duration?, frame: Duration?)
  {
    var looked: Result<UISnapshot, any Error>?
    var lookTime: Duration?
    // A task looks at its own app: the owner's may be in front (plan 76).
    if let app = task == nil ? Apps.front() ?? app : app ?? Apps.front() {
      let start = ContinuousClock.now
      do {
        let snapshot = try await look(app)
        await keepLookedAt(snapshot)
        looked = .success(snapshot)
      } catch {
        looked = .failure(error)
      }
      lookTime = ContinuousClock.now - start
    }
    if isFollowed, case .success = looked { return (.text(line), lookTime, nil) }
    let start = ContinuousClock.now
    let result: ToolResult
    switch looked {
    case .success(let snapshot):
      result = await withFrame(snapshot, [.text(line), .text(tellLook(snapshot, afterStep: true))], after: after)
    case .failure(let error):
      result = await withFrameOnly([.text(line), .text("snapshot: " + Failure.words(error))], after: after)
    case nil: result = await withFrameOnly([.text(line)], after: after)
    }
    let hasFrame = result.content.contains { if case .image = $0 { true } else { false } }
    return (result, lookTime, hasFrame ? ContinuousClock.now - start : nil)
  }

  /// A look just taken, told with a picture from now, so that places can be used as well as ids (plan 118).
  func told(_ line: String, _ snapshot: UISnapshot, withPicture: Bool) async -> ToolResult {
    let content: [ToolContent] = [.text(line), .text(tellLook(snapshot, afterStep: true))]
    guard withPicture else { return ToolResult(content: content) }
    return await withFrame(snapshot, content, after: AfterStep(end: .now, events: true))
  }

  /// The tools that come back with a look at the window.
  private static let lookers: Set<String> = ["ui_snapshot", "ui_act", "click", "type", "key", "scroll", "open", "do"]

  func isFollowedByLook() async -> Bool { await ReplyAhead.place?.isFollowed(by: Self.lookers) ?? false }

  /// A look written out for the model, and kept as what it saw last. After a step, one that shows nothing new is a line, and
  /// one that shows little new is only that.
  /// A step that was cut has nobody to tell, so its look isn't counted as seen.
  func tellLook(_ snapshot: UISnapshot, afterStep: Bool) -> String {
    let rendered = snapshot.render()
    let before = state.withLock { $0.given.screen }
    var (told, changes) = (rendered, 0)
    if afterStep, let before {
      if rendered == before.text {
        (told, changes) = (Self.sameLook, before.changes)
      } else if before.changes < Self.mostChanges, let changed = SnapshotChanges.render(from: before.look, to: snapshot)
      {
        (told, changes) = (Self.changedLook + "\n" + changed, before.changes + 1)
      }
    }
    let seen = SeenLook(look: snapshot, text: rendered, changes: changes)
    state.withLock { $0.given.screen = $0.isReplyCut || Task.isCancelled ? nil : seen }
    if before != nil, !rendered.isEmpty {
      Self.log.notice(
        "look told in \(told.count * 100 / rendered.count, privacy: .public)% of \(rendered.count, privacy: .public)")
    }
    return told
  }

  /// After this many looks that told only what changed, the next is whole, so the whole one is never far back.
  static let mostChanges = 8
  static let changedLook =
    "What changed in the window since you last saw it. The rest is as it was, and its ids still work; ui_snapshot lists it all."

  static let sameLook = "The window reads just as it last did, and its ids still work. ui_snapshot lists it again."

  /// No snapshot to go with it, but a step made of events still shows what it did (plan 16).
  private func withFrameOnly(_ content: [ToolContent], after: AfterStep?) async -> ToolResult {
    // Without a look at a window there is none to picture alone, as a presentation asks (plan 111).
    guard task != nil || parts.present?.isOn != true else { return ToolResult(content: content) }
    guard Self.wantsFrame(thin: false, after: after), ScreenCapture.allowed, let display = try? display(0),
      var frame = try? await parts.capture.frame(of: display, newerThan: after?.end)
    else { return ToolResult(content: content) }
    frame.settle = after?.settle
    return ToolResult(content: content + [.text(frame.caption), .image(frame.jpeg, mimeType: "image/jpeg")])
  }

  /// Waits for the screen after a step that shows its result late: an app that opens, or events, or with `always` any.
  func settle(after done: DoneStep, always: Bool) async -> (after: AfterStep, settled: Duration?) {
    let (step, before, end) = (done.step, done.before, done.end)
    var after = AfterStep(end: end, events: done.events && step.tool != "type")
    var settled: Duration?
    if step.tool == "open" || done.events || always {
      // Let the app catch up before looking again: an app needs time to launch, and events take effect only when
      // the app draws, so wait until the screen settles (plan 16).
      if step.tool == "open" { try? await Task.sleep(for: .milliseconds(400)) }
      let shown = step.aim.flatMap { aim in Displays.current().first { $0.frame.contains(aim) } } ?? (try? display(0))
      if let shown {
        // A step's result shows in its own app. An app that is slow to open isn't in front yet, so for one the whole
        // display is watched until it is.
        let app =
          step.isBehind
          ? step.app ?? step.opens.map(Self.opened)
          : step.tool == "open" ? Apps.front().flatMap { $0.pid == before.front ? nil : $0 } : step.app ?? Apps.front()
        after.settle = await parts.capture.settle(
          after: end, on: shown, app: app?.pid, since: before,
          rule: SettleRule(cap: parts.pace.current.settleCap))
        // From the step's end: an open's 400 ms wait is part of it.
        settled = ContinuousClock.now - end
      }
    }
    return (after, settled)
  }

  /// On a line of their own, so `scripts/timings.py` can say where a step's result waited (plan 33). Not waited for:
  /// the result goes back to the model at once.
  func logAfter(_ step: Step, _ after: AfterStep, settled: Duration?, look: Duration?, frame: Duration?) {
    let entry = Self.afterEntry(
      tool: step.tool, action: step.action, settled: settled, how: after.settle, look: look, frame: frame)
    Task { [log = parts.log] in await log.write(entry) }
  }

  /// An element's frame now (Quartz), which stays right if its window moved since the snapshot.
  func liveFrame(_ id: ElementID) async throws -> CGRect {
    let frame = try await parts.ax.run { service throws -> CGRect in
      let entry = try service.entry(id)
      guard let frame = AXRead.frame(entry.element) ?? entry.node.frame else {
        throw Failure("not_found: \(id) has no position on screen")
      }
      return frame
    }
    try checkFence(rect: frame, "\(id)")
    return frame
  }
}
