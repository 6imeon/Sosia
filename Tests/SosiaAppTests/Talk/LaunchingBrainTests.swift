import Brain
import Synchronization
import Testing

@testable import SosiaApp

@Suite(.timeLimit(.minutes(1)))
struct LaunchingBrainTests {
  /// Makes FakeBrains, failing the first `failures` times and taking `delay` each time.
  final class Maker: Sendable {
    let made = Mutex<[FakeBrain]>([])
    let attempts = Mutex(0)
    let failures: Int
    let delay: Duration

    init(failures: Int = 0, delay: Duration = .zero) {
      self.failures = failures
      self.delay = delay
    }

    func make() async throws -> any Brain {
      try? await Task.sleep(for: delay)
      let attempt = attempts.withLock { attempts in
        attempts += 1
        return attempts
      }
      if attempt <= failures { throw BrainFailure(PlanWords.signedOut) }
      let brain = FakeBrain(script: FakeBrain.replying("Hello."))
      made.withLock { $0.append(brain) }
      return brain
    }
  }

  static func events(_ stream: AsyncStream<BrainEvent>) async -> [BrainEvent] {
    var events: [BrainEvent] = []
    for await event in stream { events.append(event) }
    return events
  }

  @Test func aBrainThatCantBeMadeSaysWhyAndIsTriedAgain() async {
    let maker = Maker(failures: 1)
    let brain = LaunchingBrain { try await maker.make() }
    let first = await Self.events(brain.send(TurnInput(text: "Hi")))
    #expect(first == [.done(.failed(PlanWords.signedOut))])
    let second = await Self.events(brain.send(TurnInput(text: "Hi")))
    #expect(second == [.words("Hello."), .done(.completed)])
    #expect(maker.attempts.withLock { $0 } == 2)
  }

  @Test func stopReachesATurnWhoseBrainIsStillBeingMade() async {
    let maker = Maker(delay: .milliseconds(100))
    let brain = LaunchingBrain { try await maker.make() }
    let stream = brain.send(TurnInput(text: "Delete it"))
    await brain.interrupt()
    #expect(await Self.events(stream) == [.done(.interrupted)])
    // The brain was made, but the turn never reached it.
    #expect(maker.made.withLock { $0.first?.inputs.isEmpty } == true)
  }

  @Test func startingOverShutsTheOldBrainAndReadiesANewOne() async throws {
    let maker = Maker()
    let brain = LaunchingBrain { try await maker.make() }
    try await brain.prepare()
    await brain.startOver()
    let made = maker.made.withLock { $0 }
    #expect(made.count == 2)
    #expect(made.first?.interrupts == 1)
    _ = await Self.events(brain.send(TurnInput(text: "Hi")))
    #expect(made.last?.inputs.map(\.text) == ["Hi"])
  }

  /// The old brain answers until the spare is put in use, and goes only then (plan 100).
  @Test func aSpareTakesOverWithoutAGap() async throws {
    let maker = Maker()
    let brain = LaunchingBrain { try await maker.make() }
    try await brain.prepare()
    let spare = try #require(await brain.spare())
    _ = await Self.events(brain.send(TurnInput(text: "Before")))
    brain.use(spare)
    _ = await Self.events(brain.send(TurnInput(text: "After")))
    let made = maker.made.withLock { $0 }
    #expect(made.map { $0.inputs.map(\.text) } == [["Before"], ["After"]])
    for _ in 0..<200 where made[0].interrupts == 0 { try await Task.sleep(for: .milliseconds(5)) }
    #expect(made.map(\.interrupts) == [1, 0])
  }

  @Test func aSpareThatCantBeMadeChangesNothing() async throws {
    let maker = Maker(failures: 1)
    #expect(await LaunchingBrain { try await maker.make() }.spare() == nil)
  }
}
