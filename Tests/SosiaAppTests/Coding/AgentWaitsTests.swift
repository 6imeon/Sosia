import Foundation
import Synchronization
import Testing
import WidgetFacts

@testable import SosiaApp

/// "Claude needs you" (plan 87).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AgentWaitsTests {
  @MainActor final class Lab {
    var isOn = true
    var isInFront = false
    var rings = 0
    var opened: [String] = []
    var cards: [Int: WidgetCard] = [:]
    var shown = 0
    let sessions = Mutex<[AgentSession]>([])
    let unreadable = Mutex(false)
    var isUnreadable: Bool {
      get { unreadable.withLock { $0 } }
      set { unreadable.withLock { $0 = newValue } }
    }
    private(set) var waits: AgentWaits!

    init(_ state: AgentSession.State = .waiting("input needed")) {
      sessions.withLock { $0 = [AgentSession(id: "s", name: "invoices", folder: "/x", state: state, app: "Terminal")] }
      waits = AgentWaits(
        screen: AgentCards.Screen(
          start: { self.shown + 1 },
          show: { id, card in
            self.shown += 1
            self.cards[id] = card
            return true
          }, close: { self.cards[$0] = nil }),
        desk: AgentDesk { [lab = self] in
          lab.unreadable.withLock { $0 } ? .unreadable(version: nil) : .sessions(lab.sessions.withLock { $0 })
        },
        isOn: { self.isOn }, isInFront: { _ in self.isInFront }, ring: { self.rings += 1 },
        open: { self.opened.append($0.id) }, patience: .milliseconds(10), every: .milliseconds(5))
    }

    func hear(_ words: String = "Which colour?") {
      waits.heard(
        HookNotice(event: "Notification", type: "permission_prompt", session: "s", folder: "/x", words: words))
    }

    func set(_ state: AgentSession.State) { sessions.withLock { $0[0].state = state } }
  }

  @Test func oneCardAWaitAndItGoesWhenAnswered() async throws {
    let lab = Lab()
    lab.hear()
    lab.hear()
    try await eventually { lab.cards.count == 1 }
    let card = try #require(lab.cards.values.first)
    #expect(card.ask?.name == "invoices" && card.ask?.line == "Which colour?")
    #expect(card.buttons.map(\.title) == ["Open"] && card.stay == .own && lab.rings == 1)
    #expect(card.spoken == "invoices in Claude Code waits for you")
    // Closed, it doesn't come back for the same wait.
    lab.cards = [:]
    lab.waits.closed(1)
    try await Task.sleep(for: .milliseconds(40))
    #expect(lab.shown == 1)
    // A read that failed says nothing.
    lab.isUnreadable = true
    try await Task.sleep(for: .milliseconds(20))
    lab.isUnreadable = false
    // The next wait is another.
    lab.set(.busy)
    try await Task.sleep(for: .milliseconds(40))
    lab.set(.waiting("input needed"))
    lab.hear()
    try await eventually { lab.shown == 2 }
    lab.set(.busy)
    try await eventually { lab.cards.isEmpty }
  }

  @Test func openTakesTheOwnerThere() async throws {
    let lab = Lab()
    lab.hear()
    try await eventually { lab.shown == 1 }
    lab.waits.clicked(1)
    #expect(lab.opened == ["s"] && lab.cards.isEmpty)
  }

  @Test func nothingWhenOffAnsweredOrInFront() async throws {
    let off = Lab()
    off.isOn = false
    let answered = Lab(.busy)
    let front = Lab()
    front.isInFront = true
    for lab in [off, answered, front] { lab.hear() }
    try await Task.sleep(for: .milliseconds(60))
    #expect(off.shown == 0 && answered.shown == 0 && front.shown == 0)
    // They look away while it still waits.
    front.isInFront = false
    try await eventually { front.shown == 1 }
    // Turned off, what is up goes.
    front.waits.end()
    #expect(front.cards.isEmpty)
  }

  @Test func anotherQuestionInItsPlaceIsShownInstead() async throws {
    let lab = Lab()
    lab.hear()
    try await eventually { lab.shown == 1 }
    lab.hear("Which size?")
    try await eventually { lab.shown == 2 }
    #expect(lab.cards.values.map { $0.ask?.line } == ["Which size?"])
  }

  @Test func onlyAQuestionCounts() async throws {
    let lab = Lab()
    lab.waits.heard(HookNotice(event: "Stop", session: "s", folder: "/x", words: "Done"))
    lab.waits.heard(HookNotice(tool: .codex, event: "Stop", session: "s", folder: "/x", words: "Ok?"))
    try await Task.sleep(for: .milliseconds(40))
    #expect(lab.shown == 0)
  }
}
