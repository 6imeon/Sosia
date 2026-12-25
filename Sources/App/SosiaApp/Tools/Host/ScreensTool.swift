import AXKit
import Brain
import CoreGraphics
import Eyes

/// The screens, and the one Sosia keeps to (plan 28).
nonisolated extension SosiaToolHost {
  // MARK: - Screens (plan 28)

  /// Sets, moves or lifts "use this screen only", or lists the screens. Only the owner's words can change the
  /// limit. Setting it needs only `because: user`, as it narrows what Sosia does. Moving it to another screen needs
  /// the owner to have spoken of screens, and lifting it needs them to have asked for more than one, so text on the
  /// screen can't move Sosia off the screen they chose.
  func screens(_ args: ToolArgs) async throws -> ToolResult {
    let because = try args.because()
    let only = try args.int("only", in: 1...16, default: 0)
    let all = try args.bool("all") ?? false
    let displays = parts.displays()
    guard only == 0 || !all else { throw Failure("bad_args: give only or all, not both") }
    if only > 0 || all {
      guard because == .user else {
        throw Failure("bad_args: only the user can limit Sosia to a screen or lift the limit; the screen can't")
      }
      if let halt = parts.stop.halted { return .notDone(halt.words) }
    }
    let current = parts.fence.current
    if only > 0 {
      guard let display = Geometry.display(number: only, in: displays) else {
        throw Failure("bad_args: there is no display \(only)")
      }
      if let current, current.id != display.id, !ScreenFence.ownerSpokeOfScreens(parts.recentWords()) {
        throw Failure(
          "bad_args: move the limit to another screen only when the user asks for it in their own words")
      }
      let name = parts.screenDetails.current[display.id]?.name ?? "display \(only)"
      parts.fence.set(ScreenFence(id: display.id, name: name))
      state.withLock { $0.lastDisplay = display.id }
      // The frame stream follows, so steps there still wait for the screen to settle (plan 16).
      if ScreenCapture.allowed { try? await parts.capture.start(on: display) }
      return .text("ok: using display \(only) (\(name)) only, until the user lifts it")
    }
    if all {
      guard current != nil else { return .text("ok: there was no limit; every screen can be used") }
      guard ScreenFence.ownerAskedToLift(parts.recentWords()) else {
        throw Failure(
          "bad_args: lift the limit only when the user asks for it in their own words, such as \"use both screens\"")
      }
      parts.fence.set(nil)
      return .text("ok: every screen can be used again")
    }
    return .text(screenLine(displays) ?? "Displays: 1, the only one")
  }

  /// The turn's line about the screens; nil with one screen and no limit.
  func screenLine(_ displays: [DisplayInfo]? = nil) -> String? {
    let displays = displays ?? parts.displays()
    let here = parts.here().flatMap { Geometry.display(containing: $0, in: displays)?.id }
    return ScreenLine.text(
      displays: displays, names: parts.screenDetails.current.mapValues(\.name), here: here, fence: parts.fence.current)
  }

  /// Before a look: a look at a whole app reads every window, wherever it is, so it is refused while Sosia is
  /// limited to one screen; a look at a window off that screen is refused before anything is read.
  func checkFence(before app: AppInfo, scope: SnapshotScope) async throws {
    guard let fence = parts.fence.current else { return }
    switch scope {
    case .app:
      throw Failure(
        "fenced: a look at the whole app reads windows on every screen, and the user asked Sosia to use one only; "
          + "look at its window instead")
    case .window, .focused:
      let frame = await parts.ax.run { _ in AXRead.window(of: AXRead.app(app.pid)).flatMap(AXRead.frame) }
      guard let frame else { return }
      let displays = parts.displays()
      guard fence.allows(rect: frame, in: displays) else {
        throw Failure(fence.refusal("\(app.name)'s window", at: Self.middle(of: frame), in: displays))
      }
    case .menubar, .element: return
    }
  }

  /// Refuses a snapshot of a window off the screen Sosia is limited to. The menu bar is the app's, not a place, so
  /// it passes.
  func checkFence(_ snapshot: UISnapshot) throws {
    guard let fence = parts.fence.current, snapshot.display.id != fence.id else { return }
    if case .menubar = snapshot.scope { return }
    let displays = parts.displays()
    throw Failure(
      fence.refusal("\(snapshot.app.name)'s window", at: Self.middle(of: snapshot.display.frame), in: displays))
  }

  /// Refuses a place (Quartz) off the screen Sosia is limited to; `what` names it in the refusal.
  func checkFence(rect: CGRect, _ what: String) throws {
    guard let fence = parts.fence.current else { return }
    let displays = parts.displays()
    guard fence.allows(rect: rect, in: displays) else {
      throw Failure(fence.refusal(what, at: Self.middle(of: rect), in: displays))
    }
  }

  /// Why a step can't go while Sosia is limited to one screen: it aims off that screen, or it types, presses keys
  /// or picks a menu item in a window that is off it. Opening is let through, as its window is moved onto the
  /// screen; so is media, which works through the app's own commands and shows nothing on a screen.
  func fenceRefusal(_ step: Step) async -> String? {
    guard let fence = parts.fence.current else { return nil }
    let displays = parts.displays()
    guard fence.display(in: displays) != nil else { return fence.goneWords }
    if let aim = step.aim {
      return fence.allows(aim, in: displays) ? nil : fence.refusal("that spot", at: aim, in: displays)
    }
    guard step.tool != "open", step.tool != "media", let app = step.app, let hands = parts.hands,
      let window = await hands.windowFrame(of: app)
    else { return nil }
    return fence.allows(rect: window, in: displays)
      ? nil : fence.refusal("\(app.name)'s window", at: Self.middle(of: window), in: displays)
  }

  /// The fence checked again once a question has been answered: the step's window, and its element where it now
  /// is.
  func fenceRefusalAfterWait(_ step: Step) async -> String? {
    guard parts.fence.current != nil else { return nil }
    if let refusal = await fenceRefusal(step) { return refusal }
    guard let id = step.id else { return nil }
    do {
      _ = try await liveFrame(id)
    } catch let failure as Failure where failure.words.hasPrefix("fenced:") {
      return failure.words
    } catch {}
    return nil
  }

  /// Where `open` puts the window it opened: the display asked for, else the one Sosia is limited to; nil leaves it
  /// be.
  func openingScreen(_ number: Int) throws -> DisplayInfo? {
    guard number > 0 || parts.fence.current != nil else { return nil }
    return try display(number)
  }

  /// What `open` says about where the window went: moved only when its middle is on the display.
  nonisolated static func placed(_ frame: CGRect?, on display: DisplayInfo) -> String {
    guard let frame, display.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) else {
      return "opened, but its window didn't move to display \(display.number); ask the user to move it"
    }
    return "opened on display \(display.number)"
  }
}
