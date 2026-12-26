import Foundation
import Testing
import WidgetFacts

@testable import SosiaApp

@MainActor
@Suite struct AgentCardsTests {
  /// A screen that keeps what it is given.
  final class Screen {
    var cards: [Int: WidgetCard] = [:]
    var shown = 0
    var serial = 0
    var opened: [AgentCards.Target] = []
    var own: [AgentCards.Own] = []

    func cards(_ desk: AgentDesk = .none) -> AgentCards {
      var made: AgentCards?
      let new = AgentCards(
        screen: AgentCards.Screen(
          start: {
            self.serial += 1
            return self.serial
          },
          show: { id, card in
            self.cards[id] = card
            self.shown += 1
            return true
          },
          close: { id in
            self.cards[id] = nil
            made?.closed(id)
          }), desk: desk, own: { self.own }, open: { self.opened.append($0) }, every: .milliseconds(5))
      made = new
      return new
    }

    var rows: [WidgetCard.Agent] { cards.values.first?.agents?.rows ?? [] }
  }

  static func session(_ id: String, _ state: AgentSession.State = .busy, app: String? = "Terminal") -> AgentSession {
    AgentSession(id: id, name: id, folder: "/Users/me/invoices", state: state, app: app)
  }

  @Test func theCardHasTheSessionsAndSosiasOwnTasks() {
    let screen = Screen()
    screen.own = [.init(id: 3, name: "Book the train", line: "Sosia asks you", asks: true, app: "Safari")]
    let cards = screen.cards()
    #expect(cards.show([Self.session("a"), Self.session("b", .waiting("input needed")), Self.session("c", app: nil)]))
    #expect(screen.rows.map(\.name) == ["b", "Book the train", "a", "c"])
    #expect(screen.rows.map(\.line) == ["Asks you, in Terminal", "Sosia asks you", "Busy in Terminal", "Busy"])
    #expect(screen.rows.map { $0.mark?.name } == ["Claude Code", nil, "Claude Code", "Claude Code"])
    #expect(screen.rows.last?.opens == nil)
    cards.clicked(1, "own 3")
    cards.clicked(1, "a")
    cards.clicked(1, "gone")
    cards.clicked(9, "a")
    #expect(screen.opened == [.own(3), .session(Self.session("a"))])
  }

  @Test func nothingAtWorkShowsNoCard() { #expect(!Screen().cards().show([])) }

  @Test func rowsThatDoNotFitAreCounted() {
    let (agents, targets, _) = AgentCards.rows((0..<11).map { Self.session("s\($0)") }, [], order: [])
    #expect(agents.rows.count == AgentCards.most && agents.more == 3 && targets.count == 11)
  }

  /// A row that starts to wait turns amber where it is, and a new one goes last.
  @Test func rowsStayWhereTheyAre() {
    let (agents, _, order) = AgentCards.rows(
      [Self.session("new", .waiting(nil)), Self.session("b", .waiting(nil)), Self.session("a")], [], order: ["a", "b"])
    #expect(agents.rows.map(\.id) == ["a", "b", "new"] && order == ["a", "b", "new"])
    #expect(agents.rows.map(\.asks) == [false, true, true])
  }

  @Test func itFollowsTheSessionsAndGoesWithTheLast() async throws {
    let answers = Answers([
      .sessions([Self.session("a")]), .unreadable(version: nil), .sessions([Self.session("a", .idle)]),
    ])
    let screen = Screen()
    let cards = screen.cards(AgentDesk { await answers.next() })
    #expect(cards.show([Self.session("a")]))
    try await until { screen.rows.first?.line == "Idle in Terminal" }
    // Drawn again only for news.
    #expect(screen.shown == 2)
    await answers.set([.sessions([])])
    try await until { screen.cards.isEmpty }
    // Once it has gone, nothing is looked at.
    try await Task.sleep(for: .milliseconds(20))
    let asked = await answers.asked
    try await Task.sleep(for: .milliseconds(50))
    #expect(await answers.asked == asked)
  }

  @Test func askingAgainReplacesTheCard() {
    let screen = Screen()
    let cards = screen.cards()
    #expect(cards.show([Self.session("a")]) && cards.show([Self.session("b")]))
    #expect(screen.cards.count == 1 && screen.rows.map(\.id) == ["b"])
  }

  @Test func theWindowIsTheOneThatNamesTheSessionOrItsFolder() {
    var session = Self.session("fix the sums")
    let find = { (titles: [String]) in AgentDesk.window(of: session, titles: titles, app: "Visual Studio Code") }
    #expect(find(["", "notes", "Total.swift — invoices", "✳ fix the sums"]) == 3)
    #expect(find(["notes", "Total.swift — invoices"]) == 1)
    #expect(find(["notes", "invoices2"]) == nil)
    session.folder = "/Users/me/code"
    // The app's own name is no folder.
    #expect(AgentDesk.window(of: session, titles: ["Visual Studio Code"], app: "Visual Studio Code") == nil)
  }

  private func until(_ isSo: () -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(5)
    while !isSo(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(5)) }
    #expect(isSo())
  }

  /// Answers in turn, the last one over and over.
  actor Answers {
    private var left: [AgentDesk.Answer]
    private(set) var asked = 0
    init(_ left: [AgentDesk.Answer]) { self.left = left }
    func set(_ answers: [AgentDesk.Answer]) { left = answers }
    func next() -> AgentDesk.Answer {
      asked += 1
      return left.count > 1 ? left.removeFirst() : left[0]
    }
  }
}
