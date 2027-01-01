import AXKit
import CoreGraphics
import Foundation
import Safety

/// One move of a scripted step, such as drawing in a whiteboard: clicks, drags, keys, typing and pastes, run in
/// order as one step through the gate (plan 20).
public enum Gesture: Sendable, Equatable {
  case click(CGPoint, count: Int = 1)
  /// `steps` is how many moves it takes, each 14 ms.
  case drag(from: CGPoint, to: CGPoint, steps: Int = EventSynth.dragSteps)
  /// One pencil stroke through these places, in order (plan 97).
  case stroke([CGPoint])
  /// Moves the pointer without pressing: where the next paste goes.
  case move(CGPoint)
  case keys([KeyChord])
  case type(String)
  /// ⌘V with `text` on the pasteboard; the user's own contents go back after the last gesture.
  case paste(String)
  case pause(Duration)
}

extension Gesture {
  /// Every place the gesture presses, drags through or moves to on screen.
  public var points: [CGPoint] {
    switch self {
    case .click(let point, _): [point]
    case .drag(let from, let to, _): [from, to]
    case .stroke(let places): places
    case .move(let point): [point]
    case .keys, .type, .paste, .pause: []
    }
  }
}

extension Gesture {
  /// Whether the next gesture waits a gap after it. A paste returns only once the app has had time to act on it, which is
  /// longer than any gap needed (`BorrowedClipboard.actTime`; plan 122).
  var needsGap: Bool { if case .paste = self { false } else { true } }

  /// How many places of a stroke go by between two that are looked at before it starts.
  private static let stride = 6

  /// The places looked at just before the gesture: every one, but only some of a stroke's, as each look asks the window
  /// server and a stroke has many close together.
  var landings: [CGPoint] {
    guard case .stroke(let places) = self else { return points }
    return places.enumerated().compactMap { $0.offset % Self.stride == 0 ? $0.element : nil } + places.suffix(1)
  }
}

extension Hands {
  /// What a gesture's press would land on is no longer the app being drawn in.
  public static let movedAway = HandsError.failed(
    "moved: a place Sosia was about to press is no longer on the whiteboard, so it stopped there")

  /// Runs `gestures` in `app`, in order, `gap` apart, but for a paste, which has waited already. Stop or the user's input ends it between gestures. Before each
  /// click or drag, `lands` must say yes to every point it touches, or the run ends with `movedAway`. `done` hears how
  /// many gestures have finished, after each one. The pointer goes back where it was at the end; after a halt or a
  /// failure it stays put, so it never pulls away from the user's own hand.
  public func perform(
    _ gestures: [Gesture], in app: AppInfo, gap: Duration, lands: @escaping @Sendable (CGPoint) -> Bool = { _ in true },
    done: @escaping @Sendable (Int) -> Void = { _ in }
  ) async throws(HandsError) -> StepResult {
    try await run { check in
      let start = ContinuousClock.now
      var clipboard = BorrowedClipboard(pasteboard)
      try await withPointer(check) {
        do {
          try await make(gestures, in: app, gap: gap, lands: lands, done: done, on: &clipboard, check: check)
        } catch {
          await clipboard.giveBack()
          throw error
        }
        await clipboard.giveBack()
      }
      return StepResult(via: .events, changed: nil, elapsed: .now - start)
    }
  }

  private func make(
    _ gestures: [Gesture], in app: AppInfo, gap: Duration, lands: @escaping @Sendable (CGPoint) -> Bool,
    done: @escaping @Sendable (Int) -> Void, on clipboard: inout BorrowedClipboard, check: HaltCheck
  ) async throws {
    await launcher.bringToFront(app)
    for (index, gesture) in gestures.enumerated() {
      if index > 0, gestures[index - 1].needsGap { try await Task.sleep(for: gap) }
      try check()
      guard gesture.landings.allSatisfy(lands) else { throw Self.movedAway }
      switch gesture {
      case .click(let point, let count):
        try await synth.click(at: point, count: count, check: check)
      case .drag(let from, let to, let steps):
        try await synth.drag(from: from, to: to, steps: steps, check: check)
      case .stroke(let places):
        try await synth.stroke(along: places, check: check)
      case .move(let point):
        synth.move(to: point)
      case .keys(let chords):
        try await synth.keys(chords, gap: gap, check: check)
      case .type(let text):
        try await synth.type(text, check: check)
      case .paste(let text):
        try await clipboard.paste(text) {
          try await synth.keys([KeyChord("v", [.cmd])], gap: gap, check: check)
        }
      case .pause(let duration):
        try await Task.sleep(for: duration)
      }
      done(index + 1)
    }
  }
}
