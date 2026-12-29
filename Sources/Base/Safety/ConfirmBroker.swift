import CoreGraphics
import CryptoKit
import Foundation
import Synchronization

// The confirm gate's wait (docs/research/eyes-hands-safety.md §7.3). Nothing here listens to the microphone: the
// only answers are the overlay's, from a real Return, Esc or click. Sosia can never approve itself.

public enum ConfirmAnswer: String, Sendable, Codable {
  case confirmed
  case cancelled
  case timedOut = "timed_out"
}

/// One thing a question is about, such as "Page: Shopping". With no text, the label heads the ones after it.
public struct AskedFact: Sendable, Equatable {
  /// How its text looks. A row has its label beside it when it is short; the others always have it above.
  public enum Look: Sendable { case row, quote, term, guess }

  public let label: String
  public let text: String
  public let look: Look

  public init(_ label: String, _ text: String, look: Look = .row) {
    (self.label, self.text, self.look) = (label, text, look)
  }

  /// A quotation longer than this scrolls.
  public static let quoteLines = 6
  /// The lines a text takes on a card, about.
  public static func linesShown(_ text: String) -> Int {
    text.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { $0 + 1 + $1.count / 40 }
  }

  /// It fits on the label's own line.
  public var isShort: Bool { look == .row && text.count <= 34 && !text.contains("\n") && label.count <= 14 }
}

/// One question on the confirm row. `actionHash` binds the approval to one exact action.
public struct ConfirmRequest: Sendable, Equatable, Identifiable {
  public let id: UInt64
  public let summary: String
  /// What it is about, one thing at a time, when that is more than a line can say.
  public let facts: [AskedFact]
  /// What Return does, such as "Send".
  public let button: String
  public let reason: String
  public let actionHash: String
  /// The control's frame in Quartz points, so the row can sit beside it.
  public let frame: CGRect?
  /// The owner is at work in another app, so the question leaves them the keyboard, and only a click answers.
  public let isByClick: Bool
}

/// A stable hash of one action's parts: tool, element, verb and value.
public enum ActionHash {
  public static func of(_ parts: [String]) -> String {
    let joined = parts.joined(separator: "\u{1F}")
    return SHA256.hash(data: Data(joined.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
  }
}

public final class ConfirmBroker: Sendable {
  public typealias Present = @MainActor @Sendable (ConfirmRequest?) -> Void

  /// The question asked now. It is reserved before it is shown, so an answer, Stop or cancel that comes before the
  /// wait begins is kept, not lost.
  private struct Slot {
    var request: ConfirmRequest
    var continuation: CheckedContinuation<ConfirmAnswer, Never>?
    var early: ConfirmAnswer?
  }

  private struct State {
    var nextID: UInt64 = 1
    var slot: Slot?
    var answeredAt: ContinuousClock.Instant?
  }

  private let state = Mutex(State())
  private let timeout: Duration
  private let present: Present
  /// How long after an answer the user's input is still taken as part of answering.
  static let answerWindow: Duration = .seconds(1)

  /// `present` shows a request on the overlay, and nil hides it.
  public init(timeout: Duration = .seconds(60), present: @escaping Present) {
    self.timeout = timeout
    self.present = present
  }

  /// The question on screen now, if any.
  public var pending: ConfirmRequest? { state.withLock { $0.slot?.request } }

  /// A question is up, or was answered within the last second: the user's keys and clicks are answering it, not
  /// taking over.
  public var isAnswering: Bool {
    state.withLock { state in
      if state.slot != nil { return true }
      guard let at = state.answeredAt else { return false }
      return .now - at < Self.answerWindow
    }
  }

  /// Shows the question and waits for the answer: Return, Esc, a click, the timeout, Stop, or the task being
  /// cancelled. A newer question cancels an older one.
  public func ask(
    summary: String, facts: [AskedFact] = [], button: String, reason: String, actionHash: String,
    frame: CGRect? = nil,
    isByClick: Bool = false
  ) async -> ConfirmAnswer {
    let (request, older) = state.withLock { state in
      defer { state.nextID += 1 }
      let request = ConfirmRequest(
        id: state.nextID, summary: summary, facts: facts, button: button, reason: reason, actionHash: actionHash,
        frame: frame, isByClick: isByClick)
      let older = state.slot?.continuation
      state.slot = Slot(request: request)
      return (request, older)
    }
    older?.resume(returning: .cancelled)
    let timeout = timeout
    let timer = Task { [weak self] in
      try? await Task.sleep(for: timeout)
      if !Task.isCancelled { self?.answer(.timedOut, to: request.id) }
    }
    defer { timer.cancel() }
    let id = request.id
    let answer = await withTaskCancellationHandler {
      await present(request)
      return await wait(for: request)
    } onCancel: {
      self.answer(.cancelled, to: id)
    }
    await present(pending)
    return answer
  }

  private func wait(for request: ConfirmRequest) async -> ConfirmAnswer {
    await withCheckedContinuation { (continuation: CheckedContinuation<ConfirmAnswer, Never>) in
      let now = state.withLock { state -> ConfirmAnswer? in
        // A newer question took its place.
        guard var slot = state.slot, slot.request.id == request.id else { return .cancelled }
        if let early = slot.early {
          state.slot = nil
          return early
        }
        slot.continuation = continuation
        state.slot = slot
        return nil
      }
      if let now { continuation.resume(returning: now) }
    }
  }

  /// The overlay's answer to question `id`. An answer to any other question is ignored; the first answer wins.
  public func answer(_ answer: ConfirmAnswer, to id: UInt64) {
    settle(answer) { $0 == id }
  }

  /// Stop: cancels the question asked now, if any, even one not yet on screen.
  public func cancelAll() {
    settle(.cancelled) { _ in true }
  }

  private func settle(_ answer: ConfirmAnswer, if matches: (UInt64) -> Bool) {
    let continuation = state.withLock { state -> CheckedContinuation<ConfirmAnswer, Never>? in
      guard var slot = state.slot, matches(slot.request.id), slot.early == nil else { return nil }
      state.answeredAt = .now
      guard let continuation = slot.continuation else {
        slot.early = answer
        state.slot = slot
        return nil
      }
      state.slot = nil
      return continuation
    }
    continuation?.resume(returning: answer)
  }
}
