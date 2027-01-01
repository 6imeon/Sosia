import Safety
import Testing

/// Lifting the pause the owner's input made, once they are still again (plan 118).
@Suite struct LiftedPauseTests {
  private func paused(isTyping: Bool = false) -> StopController {
    let stop = StopController()
    stop.end(stop.begin())
    stop.userInput(isTyping: isTyping)
    return stop
  }

  @Test func stopIsNeverLifted() throws {
    // Before the pause: there is none.
    let before = StopController()
    before.end(before.begin())
    before.stop()
    before.userInput()
    #expect(before.takeover == nil && before.halted == .stopped)
    // During it.
    let during = paused()
    let pause = try #require(during.takeover)
    during.stop()
    #expect(during.takeover == nil)
    let lifted = during.liftTakeover(pause)
    #expect(!lifted && during.halted == .stopped)
    // After it.
    let after = paused()
    let over = try #require(after.takeover)
    #expect(after.liftTakeover(over))
    after.stop()
    let again = after.liftTakeover(over)
    #expect(!again && after.halted == .stopped)
  }

  @Test func inputSinceItWasReadKeepsThePause() throws {
    let stop = paused()
    let read = try #require(stop.takeover)
    stop.userInput()
    let tooLate = stop.liftTakeover(read)
    #expect(!tooLate && stop.halted == .userTookOver)
    let now = try #require(stop.takeover)
    #expect(now.isSame(as: read) && now != read)
    #expect(stop.liftTakeover(now))
  }

  @Test func aNewTurnsPauseIsAnother() throws {
    let stop = paused()
    let old = try #require(stop.takeover)
    stop.resume()
    let none = stop.liftTakeover(old)
    #expect(!none)
    stop.end(stop.begin())
    stop.userInput()
    #expect(try !#require(stop.takeover).isSame(as: old))
  }

  @Test func theStepThatWasCutStaysCutAndTheNextInputPausesAgain() throws {
    let stop = StopController()
    let ticket = stop.begin()
    stop.userInput()
    #expect(throws: StopController.Halt.userTookOver) { try stop.check(ticket) }
    stop.end(ticket)
    let pause = try #require(stop.takeover)
    #expect(stop.liftTakeover(pause))
    #expect(throws: StopController.Halt.userTookOver) { try stop.check(ticket) }
    // Before Sosia has acted again.
    #expect(stop.userInput())
    #expect(stop.halted == .userTookOver)
  }

  @Test func typingIsRememberedForThatPauseOnly() throws {
    let stop = paused()
    #expect(stop.takeover?.typed == false)
    stop.userInput(isTyping: true)
    stop.userInput()
    #expect(stop.takeover?.typed == true)
    #expect(stop.liftTakeover(try #require(stop.takeover)))
    stop.userInput()
    #expect(stop.takeover?.typed == false)
    #expect(paused(isTyping: true).takeover?.typed == true)
  }
}
