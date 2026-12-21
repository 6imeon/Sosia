import CoreGraphics
import Testing

@testable import Safety

@Suite(.timeLimit(.minutes(1)))
struct OwnerTurnTests {
  private let point = CGPoint(x: 120, y: 340)

  /// Starts a wait and returns once it is listening.
  private func started(_ turn: OwnerTurn, for limit: Duration = .seconds(20)) async -> Task<OwnerTurn.Outcome, Never> {
    let task = Task { await turn.wait(for: limit) }
    while !turn.isWaiting { try? await Task.sleep(for: .milliseconds(1)) }
    return task
  }

  @Test func eachInputHasItsEffect() {
    #expect(OwnerTurn.effect(of: .init(.click, at: point)) == .end(.clicked(at: point)))
    #expect(OwnerTurn.effect(of: .init(.key, at: point, isReturn: true)) == .end(.pressedReturn))
    #expect(OwnerTurn.effect(of: .init(.key, at: point)) == .typing)
    // Sosia's own shortcut, such as mute, is not the owner doing the step (plan 44).
    #expect(OwnerTurn.effect(of: .init(.key, at: point, isShortcut: true)) == .none)
    #expect(OwnerTurn.effect(of: .init(.scroll, at: point)) == .none)
    #expect(OwnerTurn.effect(of: .init(.move, at: point)) == .none)
  }

  @Test func aClickEndsTheWaitWithWhere() async {
    let turn = OwnerTurn()
    let task = await started(turn)
    turn.input(.init(.click, at: point))
    #expect(await task.value == .clicked(at: point))
    #expect(!turn.isWaiting)
  }

  @Test func returnEndsTheWait() async {
    let turn = OwnerTurn()
    let task = await started(turn)
    turn.input(.init(.key, at: point, isReturn: true))
    #expect(await task.value == .pressedReturn)
  }

  @Test func scrollingAndMovingDoNotEndIt() async {
    let turn = OwnerTurn()
    let task = await started(turn, for: .milliseconds(150))
    turn.input(.init(.scroll, at: point))
    turn.input(.init(.move, at: point))
    #expect(await task.value == .timedOut)
  }

  @Test func typingEndsOnceTheKeysSettle() async {
    let turn = OwnerTurn(typingSettles: .milliseconds(60))
    let task = await started(turn)
    turn.input(.init(.key, at: point))
    #expect(turn.isWaiting)
    #expect(await task.value == .typed)
  }

  @Test func eachKeyRestartsTheTypingTimer() async {
    let turn = OwnerTurn(typingSettles: .milliseconds(150))
    let task = await started(turn)
    for _ in 0..<4 {
      turn.input(.init(.key, at: point))
      try? await Task.sleep(for: .milliseconds(60))
    }
    // 240 ms of keys, each under the settle time: still typing.
    #expect(turn.isWaiting)
    #expect(await task.value == .typed)
  }

  @Test func aClickWhileTypingEndsItAsAClick() async {
    let turn = OwnerTurn(typingSettles: .milliseconds(80))
    let task = await started(turn)
    turn.input(.init(.key, at: point))
    turn.input(.init(.click, at: point))
    #expect(await task.value == .clicked(at: point))
    // The typing timer from the first wait must not end a second one.
    let next = await started(turn, for: .milliseconds(300))
    #expect(await next.value == .timedOut)
  }

  @Test func itTimesOut() async {
    let turn = OwnerTurn()
    let task = await started(turn, for: .milliseconds(50))
    #expect(await task.value == .timedOut)
    #expect(!turn.isWaiting)
  }

  @Test func speakingEndsIt() async {
    let turn = OwnerTurn()
    let task = await started(turn)
    turn.spoke()
    #expect(await task.value == .spoke)
  }

  @Test func stopEndsIt() async {
    let turn = OwnerTurn()
    let task = await started(turn)
    turn.stopped()
    #expect(await task.value == .stopped)
  }

  @Test func cancellingEndsItAsStopped() async {
    let turn = OwnerTurn()
    let task = await started(turn)
    task.cancel()
    #expect(await task.value == .stopped)
    #expect(!turn.isWaiting)
  }

  @Test func aCancelledTaskDoesNotWait() async {
    let turn = OwnerTurn()
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return await turn.wait(for: .seconds(20))
    }
    #expect(await task.value == .stopped)
  }

  @Test func oneWaitAtATime() async {
    let turn = OwnerTurn()
    let first = await started(turn)
    #expect(await turn.wait(for: .seconds(20)) == .busy)
    turn.input(.init(.key, at: point, isReturn: true))
    #expect(await first.value == .pressedReturn)
  }

  @Test func aRefusedWaitThatIsCancelledLeavesTheFirstAlone() async {
    let turn = OwnerTurn()
    let first = await started(turn)
    let second = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return await turn.wait(for: .seconds(20))
    }
    #expect(await second.value == .busy)
    #expect(turn.isWaiting)
    turn.spoke()
    #expect(await first.value == .spoke)
  }

  @Test func inputWithNoWaitDoesNothing() async {
    let turn = OwnerTurn(typingSettles: .milliseconds(20))
    turn.input(.init(.click, at: point))
    turn.input(.init(.key, at: point))
    turn.spoke()
    try? await Task.sleep(for: .milliseconds(60))
    // Nothing from before the wait carries into it.
    let task = await started(turn, for: .milliseconds(100))
    #expect(await task.value == .timedOut)
  }
}

struct HandOverTests {
  @Test func handingOverMeansTheUsersInputIsNotATakeover() {
    let stop = StopController()
    stop.end(stop.begin())
    stop.handOver()
    #expect(!stop.userInput())
    #expect(stop.halted == nil)
  }

  @Test func withoutHandingOverTheirInputIsATakeover() {
    let stop = StopController()
    stop.end(stop.begin())
    #expect(stop.userInput())
    #expect(stop.halted == .userTookOver)
  }

  @Test func actingAgainEndsTheHandOver() {
    let stop = StopController()
    stop.handOver()
    stop.end(stop.begin())
    #expect(stop.userInput())
  }

  @Test func aStepStillActingHaltsOnInput() {
    let stop = StopController()
    let ticket = stop.begin()
    stop.handOver()
    stop.userInput()
    #expect(throws: StopController.Halt.userTookOver) { try stop.check(ticket) }
    stop.end(ticket)
  }

  @Test func aLatchedHaltStays() {
    let stop = StopController()
    stop.stop()
    stop.handOver()
    #expect(stop.halted == .stopped)
  }
}
