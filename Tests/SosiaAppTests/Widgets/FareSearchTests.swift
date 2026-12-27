import Brain
import Foundation
import Synchronization
import Testing

@testable import SosiaApp
@testable import WidgetFacts

/// The session that looks for flight prices (plan 60).
@Suite struct FareSearchTests {
  private let year = Calendar(identifier: .gregorian).component(.year, from: .now) + 1
  private var ask: FareAsk {
    get throws { try FareAsk(from: "London", to: "New York", out: "\(year)-02-10", back: "\(year)-02-17") }
  }

  private func freshDefaults() -> UserDefaults {
    let name = "app.sosia.tests.\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: name)
    return UserDefaults(suiteName: name) ?? .standard
  }

  private func until(_ done: () -> Bool) async throws {
    for _ in 0..<400 where !done() { try await Task.sleep(for: .milliseconds(5)) }
    #expect(done())
  }

  @Test func itAsksOnlyTheTripAndGivesTheLines() async throws {
    let brain = FakeBrain(script: FakeBrain.replying("£361 | A | b | C"))
    let text = try await FareSearch { brain }.find(try ask)
    #expect(text == "£361 | A | b | C")
    #expect(brain.inputs.count == 1 && brain.inputs.first?.note == nil && brain.inputs.first?.images.isEmpty == true)
    #expect(brain.inputs.first?.text.contains("Flights from London to New York") == true)
    #expect(FareSearch.NoTools().tools.isEmpty)
    // Shut down.
    try await until { brain.interrupts == 1 }
  }

  @Test func aSlowOneGivesUpAndAFailedOneSaysSo() async throws {
    let silent = FakeBrain { _, _ in }
    await #expect(throws: WidgetTrouble("Looking for fares took too long.")) {
      try await FareSearch(makeBrain: { silent }, limit: .milliseconds(50)).find(try ask)
    }
    try await until { silent.interrupts == 1 }
    // A brain slow to be made doesn't hold up the card, and is shut down when it comes.
    // It comes when the test says, not by the clock: on a busy Mac a short limit can end after a longer wait.
    let late = FakeBrain { _, _ in }
    let (arrives, arrive) = AsyncStream.makeStream(of: Void.self)
    await #expect(throws: WidgetTrouble("Looking for fares took too long.")) {
      try await FareSearch(
        makeBrain: {
          // Detached, so that giving up doesn't end the wait.
          await Task.detached { for await _ in arrives { break } }.value
          return late
        }, limit: .milliseconds(50)
      ).find(try ask)
    }
    #expect(late.interrupts == 0)
    arrive.finish()
    try await until { late.interrupts == 1 }
    #expect(late.inputs.isEmpty)
    let failed = FakeBrain { _, events in
      events.yield(.done(.failed("Private words")))
      events.finish()
    }
    await #expect(throws: WidgetTrouble("I couldn’t look for fares just now.")) {
      try await FareSearch { failed }.find(try ask)
    }
  }

  /// The card was closed: the session ends with it.
  @Test func closingTheCardEndsIt() async throws {
    let silent = FakeBrain { _, _ in }
    let trip = try ask
    let search = Task { try await FareSearch { silent }.find(trip) }
    try await until { !silent.inputs.isEmpty }
    let cancelled = ContinuousClock.now
    search.cancel()
    await #expect(throws: (any Error).self) { try await search.value }
    #expect(.now - cancelled < .seconds(2))
    try await until { silent.interrupts == 1 }
  }

  /// A model that can't search the web never borrows one that can: Settings says who gets the trip.
  @Test func aModelThatCannotSearchSaysSo() async throws {
    let store = SettingsStore(defaults: freshDefaults())
    struct Blind: Connection {
      let id = ConnectionID.claudeCode
      let name = "Blind"
      let maker = "Blind"
      let payment = Payment.nothing
      let standard = ModelPick(model: "blind-1")
      func makeBrain(_ request: BrainRequest, host: any ToolHost) async throws -> any Brain {
        throw CancellationError()
      }
    }
    await #expect(throws: WidgetTrouble("Your model can’t search the web, so I can’t look for prices.")) {
      try await Talk.makeFareBrain(store, ModelCatalog(defaults: nil), in: [Blind(), ClaudeAPIConnection()])
    }
  }

  /// A real search on the owner's Claude plan, only when asked for: SOSIA_FARES=1.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_FARES"] == "1"))
  func aRealSearchFindsPrices() async throws {
    let started = ContinuousClock.now
    let (store, catalog) = (SettingsStore(defaults: freshDefaults()), ModelCatalog(defaults: nil))
    let search = FareSearch {
      try await Talk.makeFareBrain(
        store, catalog, in: [ClaudeCodeConnection()])
    }
    let maker = WidgetMaker(fetch: { _ in Data() }, fares: { try await search.find($0) })
    for try await card in maker.steps(.fares(try ask)) {
      print("FARES \(ContinuousClock.now - started): \(card.title). \(card.spoken ?? "") \(card.summary)")
    }
  }
}
