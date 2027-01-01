import AXKit
import Brain
import Carbon
import CoreGraphics
import Eyes
import Foundation
import Safety

/// Carrying on after the owner's mouse or keys paused a job (plan 118). The call that was cut waits here until they have been
/// still for a while. Then Sosia looks again, and its answer tells the model to go on from that look. Nothing the model sent
/// before the pause is done: an answer like this ends its batch, and the model writes its next step after reading it.
nonisolated extension SosiaToolHost {
  /// How it knows that it can carry on. Tests give their own.
  struct PauseWays: Sendable {
    /// How long the owner must have used nothing. Longer than typing takes to settle (1.5 s) and than a hand rests between
    /// two movements; shorter than the 4 s a background task waits, as this is the job they are waiting for.
    var quiet: Duration = .seconds(3)
    /// After this long they are doing something else, and a job that starts again would surprise them.
    var longest: Duration = .seconds(120)
    /// Pauses with this long between them aren't in a row.
    var calm: Duration = .seconds(60)
    var poll: Duration = .milliseconds(100)
    /// They are talking or typing to Sosia.
    var isTalking: @Sendable () -> Bool = { false }
    /// They hold the mouse button down, or a password field has the keyboard: their keys can't be heard then.
    var isHeld: @Sendable () -> Bool = {
      IsSecureEventInputEnabled() || CGEventSource.buttonState(.hidSystemState, button: .left)
    }
    /// Whether the window of a look is still the one in use in its app. Nil: through the snapshotter.
    var isInUse: (@Sendable (UISnapshot) async -> Bool)?
    /// Whether a running app has a window in use, asked before a step opens it. Nil: through the hands.
    var hasWindow: (@Sendable (_ bundleID: String) async -> Bool)?
    /// What has the keyboard in an app. Nil: through the hands.
    var focus: (@Sendable (AppInfo) async -> TargetFacts)?
    var takesPicture = true
  }

  /// What becomes of a job the owner's input paused, for the island.
  enum PauseNews: Sendable, Equatable {
    case waiting
    case carryingOn
    /// Until they say so. `isOften`: they took over again and again.
    case left(isOften: Bool)
  }

  /// Sosia carries on by itself after two pauses in a row, and leaves the third to the owner: it never fights for the mouse.
  static let mostPauses = 3

  /// These have rules of their own for the owner's input: a wait for them, an answer to a message, a presentation, a review, and
  /// a video they watch, where the mouse and keys are for the video.
  private static let ownPause: Set<String> = [waitTool, "reply", "present", "review", "watch"]

  static let carriedOn =
    "carry_on: the user used the mouse or keyboard, so this wasn't finished, and nothing you sent after it was done. They "
    + "have been still since, so carry on with the job by yourself. Go by this look alone: what you saw before may have "
    + "moved. Part of the step may be done, so check before you do it again. The pause approved nothing. If what you were "
    + "working on isn't here any more, ask."
  static let pausedOften =
    "They keep taking over, so Sosia won't carry on by itself: say in a few words that you'll wait until they ask"

  /// Why it doesn't carry on yet.
  enum StillPaused: String {
    case busy = "They are still using the mouse or keyboard"
    case elsewhere = "They are in another app or window than you worked in: ask in a few words whether to carry on"
    case typing = "They are typing where you were working: ask in a few words whether to carry on"
    case unseen = "The screen couldn't be read again: ask in a few words whether to carry on"
  }

  /// Gives `result` back as it is, unless the owner's input cut the call short.
  func afterPause(_ result: ToolResult, of call: ToolCall) async -> ToolResult {
    let cut = StopController.Halt.userTookOver.words
    // The computer toolset's calls come through here as Sosia's own too.
    guard task == nil, call.toolset != ComputerToolset.name, !Self.ownPause.contains(call.name), result.endsBatch,
      case .text(let words)? = result.content.first, words.hasPrefix(cut),
      parts.present?.isOn != true, parts.review?.desk.isOn != true,
      let idle = parts.sharing?.idle, parts.canWatch(), let pause = parts.stop.takeover
    else { return result }
    let (isLeft, isOften, opening) = state.withLock { state in
      defer { state.wasOpening = nil }
      // The model was told of this one already.
      if state.leftPaused?.isSame(as: pause) == true { return (true, false, nil as String?) }
      if let last = state.carriedOnAt, .now - last >= parts.pause.calm { state.pauses = 0 }
      state.pauses += 1
      return (false, state.pauses >= Self.mostPauses, state.wasOpening)
    }
    if isLeft { return result }
    let rest = Array(result.content.dropFirst())
    let more = String(words.dropFirst(cut.count))
    var why = StillPaused.busy
    if !isOften {
      let heard = parts.userWords()
      let end = ContinuousClock.now + parts.pause.longest
      var stillSince = ContinuousClock.now
      var isTold = false
      while .now < end {
        // After a moment, so that it comes after the news that they took over.
        try? await Task.sleep(for: parts.pause.poll)
        guard !Task.isCancelled, parts.userWords() == heard, let now = parts.stop.takeover, now.isSame(as: pause) else {
          return parts.stop.halted == .stopped ? .notDone(StopController.Halt.stopped.words) : result
        }
        if !isTold {
          isTold = true
          await parts.screen.paused(.waiting)
        }
        if isBusy {
          stillSince = .now
          why = .busy
        }
        guard .now - stillSince >= parts.pause.quiet, idle.idle(for: parts.pause.quiet) else { continue }
        let look: UISnapshot
        switch await lookAfter(now, opening: opening) {
        case .success(let seen): look = seen
        case .failure(let reason):
          // Asked again after a while: they may come back to it.
          (why, stillSince) = (reason, .now)
          continue
        }
        // They may have begun again while it looked: then the wait begins again too.
        guard !Task.isCancelled, !isBusy, parts.userWords() == heard, parts.stop.liftTakeover(now) else { continue }
        state.withLock { ($0.carriedOnAt, $0.workingIn) = (.now, look) }
        await parts.screen.paused(.carryingOn)
        await parts.log.write(ActionLogEntry(kind: "carried_on", tool: call.name, result: "ok"))
        var told = await self.told(Self.carriedOn + more, look, withPicture: parts.pause.takesPicture)
        told.content += rest
        return .init(content: told.content, endsBatch: true)
      }
    } else {
      try? await Task.sleep(for: parts.pause.poll)
    }
    guard !Task.isCancelled, parts.stop.takeover?.isSame(as: pause) == true else {
      return parts.stop.halted == .stopped ? .notDone(StopController.Halt.stopped.words) : result
    }
    state.withLock { $0.leftPaused = pause }
    await parts.screen.paused(.left(isOften: isOften))
    let reason = isOften ? Self.pausedOften : why.rawValue
    return ToolResult(content: [.text("\(cut). \(reason).\(more)")] + rest, endsBatch: true)
  }

  /// The owner is doing something the idle clock doesn't hear, or a question is up.
  private var isBusy: Bool { parts.pause.isTalking() || parts.pause.isHeld() || parts.broker.isAnswering }

  /// A fresh look, if the job can go on in the window in front.
  private func lookAfter(_ pause: StopController.Takeover, opening: String?) async -> Result<UISnapshot, StillPaused> {
    guard let front = parts.frontWindow() else { return .failure(.elsewhere) }
    if opening == nil || front.bundleID != opening {
      guard let was = state.withLock({ $0.workingIn }), was.app.pid == front.pid, await isInUse(was) else {
        return .failure(.elsewhere)
      }
    }
    guard let focus = await focus(in: front) else { return .failure(.unseen) }
    // What has the keyboard can't always be told. Where they typed, it is then taken to be a text field.
    guard !focus.isSecure, !pause.typed || focus.role != nil && !focus.isTextEntry else { return .failure(.typing) }
    if let peek = parts.peek {
      guard let seen = await peek(front) else { return .failure(.unseen) }
      saw(seen)
      return .success(seen)
    }
    guard let seen = try? await look(front) else { return .failure(.unseen) }
    await keepLookedAt(seen)
    return .success(seen)
  }

  /// The app a step is about to open, when it has no window in use yet: a window of it in front after a pause then came with the
  /// step. In any other app it may be one the owner clicked into. Nil for every other step.
  func opensFirstWindow(_ step: Step) async -> String? {
    guard task == nil, let id = step.opens?.bundleID else { return nil }
    if let hasWindow = parts.pause.hasWindow { return await hasWindow(id) ? nil : id }
    guard let app = Apps.running(named: id) else { return id }
    // Without hands it can't be told, so it isn't taken for one.
    guard let hands = parts.hands, await hands.windowFrame(of: app) == nil else { return nil }
    return id
  }

  private func isInUse(_ look: UISnapshot) async -> Bool {
    if let isInUse = parts.pause.isInUse { return await isInUse(look) }
    return await parts.snapshotter.isInUse(windowOf: look)
  }

  private func focus(in app: AppInfo) async -> TargetFacts? {
    if let focus = parts.pause.focus { return await focus(app) }
    return await parts.hands?.focusedFacts(in: app)
  }
}

nonisolated extension SosiaToolHost.StillPaused: Error {}
