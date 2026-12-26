import AppKit
import Brain
import Foundation
import WidgetFacts

/// "Claude needs you" (plan 87): one quiet card when a session the owner started has waited a while for their answer, and
/// its window isn't in front. Off until they turn it on. It only says so: Sosia never answers in their session.
final class AgentWaits {
  private struct Wait {
    var work: Task<Void, Never>
    /// Its card, while it is up.
    var card: Int?
    var session: AgentSession?
  }

  static let patience: Duration = .seconds(20)
  static let every: Duration = .seconds(5)
  /// A question left overnight isn't looked at all night.
  static let longest: Duration = .seconds(1_800)

  private let screen: AgentCards.Screen
  private let desk: AgentDesk
  private let isOn: () -> Bool
  private let isInFront: (AgentSession) async -> Bool
  private let ring: () -> Void
  private let open: (AgentSession) -> Void
  private let patience: Duration
  private let every: Duration
  /// By the session's number. One is here for as long as it waits, so each question is told of once.
  private var waits: [String: Wait] = [:]

  init(
    screen: AgentCards.Screen, desk: AgentDesk, isOn: @escaping () -> Bool,
    isInFront: @escaping (AgentSession) async -> Bool, ring: @escaping () -> Void,
    open: @escaping (AgentSession) -> Void, patience: Duration = AgentWaits.patience,
    every: Duration = AgentWaits.every
  ) {
    (self.screen, self.desk, self.isOn, self.isInFront) = (screen, desk, isOn, isInFront)
    (self.ring, self.open, self.patience, self.every) = (ring, open, patience, every)
  }

  /// A notice that is no task's of Sosia's.
  func heard(_ notice: HookNotice) {
    guard isOn(), notice.tool == CodeAgent.waiting.tool, notice.asks else { return }
    let (id, words) = (notice.session, notice.words)
    // Another question in the same session starts the wait again.
    drop(id)
    waits[id] = Wait(
      work: Task { [weak self, patience] in
        guard (try? await Task.sleep(for: patience)) != nil else { return }
        await self?.watch(id, words)
      })
  }

  func clicked(_ card: Int) {
    guard let wait = waits.values.first(where: { $0.card == card }), let session = wait.session else { return }
    open(session)
    screen.close(card)
  }

  func closed(_ card: Int) {
    if let id = waits.first(where: { $0.value.card == card })?.key { waits[id]?.card = nil }
  }

  /// The owner turned it off.
  func end() { for id in waits.keys { drop(id) } }

  private func watch(_ id: String, _ words: String) async {
    let end = ContinuousClock.now + Self.longest
    var isTold = false
    while ContinuousClock.now < end, isOn(), !Task.isCancelled {
      // A read that failed says nothing of the session.
      if case .sessions(let all) = await desk.sessions() {
        guard let session = all.first(where: { $0.id == id }), session.asks, !Task.isCancelled else { break }
        if !isTold, await !isInFront(session), !Task.isCancelled {
          isTold = true
          tell(id, session, words)
        }
      }
      guard (try? await Task.sleep(for: every)) != nil else { return }
    }
    if !Task.isCancelled { drop(id) }
  }

  private func tell(_ id: String, _ session: AgentSession, _ words: String) {
    var card = WidgetCard(
      "",
      blocks: [
        .asks(
          .init(
            name: session.name, line: words.isEmpty ? "It waits for your answer." : words,
            face: AgentFace(mark: CodeAgent.waiting.mark, place: session.app)))
      ], buttons: session.app == nil ? [] : [.init("Open", .agent(id), isMain: true)],
      spoken: "\(session.name) in \(CodeAgent.waiting.name) waits for you")
    // It may show while Sosia sleeps, as what the owner asked to be told does.
    card.stay = .own
    let new = screen.start()
    guard screen.show(new, card) else { return }
    waits[id]?.card = new
    waits[id]?.session = session
    ring()
  }

  private func drop(_ id: String) {
    guard let wait = waits.removeValue(forKey: id) else { return }
    wait.work.cancel()
    if let card = wait.card { screen.close(card) }
  }
}
