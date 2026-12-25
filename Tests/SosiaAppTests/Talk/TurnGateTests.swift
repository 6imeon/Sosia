import Foundation
import Testing

@testable import SosiaApp

struct TurnGateTests {
  static let settle = Duration.milliseconds(60)

  static func gate(hold: Duration = .seconds(5)) -> TurnGate {
    TurnGate(timing: TurnGate.Timing(settle: settle, poll: .milliseconds(5), hold: hold))
  }

  @Test func aTurnIsConfirmedOnceTheUserHasBeenQuietForTheSettle() async {
    let gate = Self.gate()
    gate.begin()
    #expect(!gate.isConfirmed)
    let start = ContinuousClock.now
    #expect(await gate.confirmed())
    #expect(ContinuousClock.now - start >= Self.settle)
    #expect(gate.isConfirmed)
    // Once confirmed it answers at once.
    let again = ContinuousClock.now
    #expect(await gate.confirmed())
    #expect(ContinuousClock.now - again < Self.settle)
  }

  @Test func itWaitsWhileTheUserTalksAndSpeechThatComesToNothingConfirms() async throws {
    let gate = Self.gate()
    gate.begin()
    gate.speechStarted()
    let waiting = Task { await gate.confirmed() }
    // Well past the settle: still waiting, because the user is talking.
    try await Task.sleep(for: .milliseconds(150))
    #expect(!gate.isConfirmed)
    gate.speechCameToNothing()
    #expect(await waiting.value)
  }

  @Test func speechThatComesToNothingInsideTheSettleStillWaitsForIt() async {
    let gate = TurnGate(timing: TurnGate.Timing(settle: .milliseconds(200), poll: .milliseconds(5)))
    gate.begin()
    let start = ContinuousClock.now
    gate.speechStarted()
    gate.speechCameToNothing()
    #expect(!gate.isConfirmed)
    #expect(await gate.confirmed())
    #expect(ContinuousClock.now - start >= .milliseconds(200))
  }

  @Test func aTurnPastItsSettleStaysConfirmedWhenTheUserTalksEvenIfNoToolAsked() async {
    let gate = Self.gate()
    gate.begin()
    try? await Task.sleep(for: Self.settle + .milliseconds(20))
    gate.speechStarted()
    #expect(gate.isConfirmed)
    gate.speechCameToNothing()
    #expect(await gate.confirmed())
  }

  @Test func aConfirmedTurnsStepsWaitWhileTheUserTalks() async throws {
    let gate = Self.gate()
    gate.begin()
    #expect(await gate.confirmed())
    gate.speechStarted()
    let waiting = Task { await gate.confirmed() }
    try await Task.sleep(for: .milliseconds(80))
    #expect(gate.isConfirmed)
    // Their words came to something that steered the task: the step goes on.
    gate.speechCameToNothing()
    #expect(await waiting.value)
  }

  @Test func aConfirmedTurnsStepsWaitOnlySoLong() async {
    let gate = Self.gate(hold: .milliseconds(100))
    gate.begin()
    #expect(await gate.confirmed())
    gate.speechStarted()
    let start = ContinuousClock.now
    #expect(await gate.confirmed())
    #expect(ContinuousClock.now - start >= .milliseconds(100))
  }

  @Test func aStopWhileTheUserTalksEndsTheWait() async throws {
    let gate = Self.gate()
    gate.begin()
    #expect(await gate.confirmed())
    gate.speechStarted()
    let waiting = Task { await gate.confirmed() }
    try await Task.sleep(for: .milliseconds(30))
    gate.end()
    #expect(await waiting.value == false)
  }

  @Test func onlyTheFirstThingSeenCountsAndANewTurnForgetsIt() {
    let gate = Self.gate()
    gate.seen()
    // No turn running: nothing to note.
    #expect(gate.firstSeen == nil)
    gate.begin()
    let first = ContinuousClock.now
    gate.seen(at: first)
    gate.seen(at: first + .milliseconds(50))
    #expect(gate.firstSeen == first)
    gate.begin()
    #expect(gate.firstSeen == nil)
  }

  @Test func theSettleIsHalfASecond() {
    #expect(TurnGate.Timing().settle == .milliseconds(500))
  }

  @Test func aNewTurnSupersedesTheOneWaiting() async throws {
    let gate = Self.gate()
    gate.begin()
    gate.speechStarted()
    let waiting = Task { await gate.confirmed() }
    try await Task.sleep(for: .milliseconds(20))
    gate.begin()
    #expect(await waiting.value == false)
  }

  @Test func aCutReplyGivesUp() async {
    let gate = Self.gate()
    gate.begin()
    let waiting = Task { await gate.confirmed() }
    gate.end()
    #expect(await waiting.value == false)
    // With no turn running, nothing is confirmed.
    #expect(await gate.confirmed() == false)
  }

  @Test func aCancelledWaitGivesUp() async {
    let gate = Self.gate()
    gate.begin()
    gate.speechStarted()
    let waiting = Task { await gate.confirmed() }
    waiting.cancel()
    #expect(await waiting.value == false)
  }

  @Test func talkingAfterConfirmationDoesNotUnconfirm() async {
    let gate = Self.gate()
    gate.begin()
    #expect(await gate.confirmed())
    gate.speechStarted()
    #expect(gate.isConfirmed)
    #expect(await gate.confirmed())
  }
}
