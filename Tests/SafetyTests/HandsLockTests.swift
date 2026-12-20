import Synchronization
import Testing

@testable import Safety

/// One mouse, one keyboard (plan 30): the conductor goes first, one task at a time, and only when ready.
@Suite struct HandsLockTests {
  /// Each ask in turn, and whether it was granted.
  static func asks(_ queue: inout HandsQueue, _ asks: [(HandsHolder, Bool)]) -> [Bool] {
    asks.map { queue.take($0.0, ready: $0.1) }
  }

  @Test func theConductorGoesFirstAndBlocksTasksWhileItWaits() {
    var queue = HandsQueue()
    let first = Self.asks(&queue, [(.task(1), true), (.task(2), true), (.conductor, true)])
    // The conductor waits for the task's step, and no other task slips in meanwhile.
    #expect(first == [true, false, false])
    queue.release(.task(1))
    let next = Self.asks(&queue, [(.task(2), true), (.conductor, true), (.task(2), true)])
    #expect(next == [false, true, false])
    queue.release(.conductor)
    let last = Self.asks(&queue, [(.task(2), true)])
    #expect(last == [true])
  }

  @Test func aTaskGoesOnlyWhenReady() {
    var queue = HandsQueue()
    let notReady = Self.asks(&queue, [(.task(1), false)])
    #expect(notReady == [false])
    #expect(queue.holder == nil)
    // Asking again while holding is fine; releasing someone else's hold does nothing.
    let ready = Self.asks(&queue, [(.task(1), true), (.task(1), true)])
    #expect(ready == [true, true])
    queue.release(.task(2))
    #expect(queue.holder == .task(1))
  }

  @Test func aConductorThatGaveUpNoLongerBlocks() {
    var queue = HandsQueue()
    _ = Self.asks(&queue, [(.task(1), true), (.conductor, true)])
    queue.gaveUp(.conductor)
    queue.release(.task(1))
    let task = Self.asks(&queue, [(.task(2), true)])
    #expect(task == [true])
  }

  @Test func theLockWaitsAndGivesUpOnStop() async {
    let lock = HandsLock(poll: .milliseconds(5))
    #expect(await lock.take(.task(1)))
    let stopped = await lock.take(.task(2), stillWanted: { false })
    #expect(!stopped)
    lock.release(.task(1))
    #expect(await lock.take(.task(2)))
    #expect(lock.holder == .task(2))
  }

  @Test func readyIsAskedOnlyWhenTheHandsCouldBeGranted() async {
    let lock = HandsLock(poll: .milliseconds(5))
    let asked = Mutex(0)
    #expect(await lock.take(.conductor))
    let waiting = Task {
      await lock.take(
        .task(1),
        ready: {
          asked.withLock { $0 += 1 }; return true
        })
    }
    try? await Task.sleep(for: .milliseconds(40))
    #expect(asked.withLock { $0 } == 0)
    lock.release(.conductor)
    #expect(await waiting.value)
    #expect(asked.withLock { $0 } == 1)
    // The conductor never asks.
    lock.release(.task(1))
    #expect(
      await lock.take(
        .conductor,
        ready: {
          asked.withLock { $0 += 1 }; return false
        }))
    #expect(asked.withLock { $0 } == 1)
  }

  @Test func theOwnerIsIdleOnlyAfterTheQuietTime() {
    let idle = OwnerIdle()
    let start = ContinuousClock.now
    #expect(idle.idle(for: .seconds(4), now: start))
    idle.input(at: start)
    #expect(!idle.idle(for: .seconds(4), now: start + .seconds(3.9)))
    #expect(idle.idle(for: .seconds(4), now: start + .seconds(4)))
  }
}

/// Another app's AI asking to do something (plan 30).
@Suite struct OtherAIApprovalTests {
  static let code = TargetFacts(bundleID: "com.microsoft.VSCode", appName: "Code", role: "AXButton", label: "Yes")
  static func press(_ label: String) -> ProposedAction {
    var target = code
    target.label = label
    return ProposedAction(.element(verb: "press"), target: target, because: .user)
  }

  @Test func approvingAPromptAsksByDefault() {
    let context = SafetyContext(approvals: .standard, otherAI: true)
    guard case .confirm(_, let button, let reason) = RiskRules.evaluate(Self.press("Yes"), context) else {
      Issue.record("expected a confirm")
      return
    }
    #expect(button == "Yes")
    #expect(reason == "another app's AI asks to do something")
  }

  @Test func theOwnerCanLetItThroughButNotTheHardOnes() {
    var approvals = Approvals.standard
    approvals[.otherAI] = .whenRisky
    let context = SafetyContext(
      screenText: "Edit src/app.ts?", approvals: approvals, recentWords: "go ahead and allow it", otherAI: true)
    #expect(RiskRules.evaluate(Self.press("Yes"), context) == .allow)
    let unasked = SafetyContext(screenText: "Edit src/app.ts?", approvals: approvals, otherAI: true)
    #expect(RiskRules.evaluate(Self.press("Yes"), unasked) != .allow)
    let deleting = SafetyContext(
      screenText: "Run rm -rf build?", approvals: approvals, recentWords: "go ahead and allow it", otherAI: true)
    guard case .confirm(_, _, let reason) = RiskRules.evaluate(Self.press("Yes"), deleting) else {
      Issue.record("expected a confirm")
      return
    }
    #expect(reason == "another app's AI asks to delete something")
    let key = SafetyContext(
      screenText: "Paste your API key here", approvals: approvals, recentWords: "allow it", otherAI: true)
    #expect(RiskRules.evaluate(Self.press("Continue"), key) != .allow)
    let ssh = SafetyContext(
      screenText: "Add your SSH key to the agent?", approvals: approvals, recentWords: "allow it", otherAI: true)
    #expect(RiskRules.evaluate(Self.press("Yes"), ssh) != .allow)
  }

  @Test func buttonsThatAlwaysAskStillAskForAnotherAppsAI() {
    var approvals = Approvals.standard
    approvals[.otherAI] = .whenRisky
    let context = SafetyContext(
      screenText: "Continue?", approvals: approvals, recentWords: "allow it, accept it", otherAI: true)
    for label in ["Allow", "Always allow", "Yes, subscribe", "Continue to checkout", "Yes, uninstall", "Yes, restart"] {
      #expect(RiskRules.evaluate(Self.press(label), context) != .allow, "\(label)")
    }
    // A risky kind's label asks as that kind does: posting always asks by default.
    #expect(RiskRules.evaluate(Self.press("Yes, post"), context) != .allow)
  }

  @Test func anAnswerInATerminalIsACommandToo() {
    var approvals = Approvals.standard
    approvals[.otherAI] = .whenRisky
    let terminal = TargetFacts(bundleID: "com.apple.Terminal", appName: "Terminal", role: "AXTextArea", label: "shell")
    let context = SafetyContext(approvals: approvals, recentWords: "allow it", otherAI: true)
    let enter = ProposedAction(.key(KeyChord("return")), target: terminal, because: .user)
    let digit = ProposedAction(.key(KeyChord("1")), target: terminal, because: .user)
    #expect(RiskRules.evaluate(enter, context) != .allow)
    #expect(RiskRules.evaluate(digit, context) != .allow)
    // With the owner's words for both kinds, it goes.
    var both = approvals
    both[.terminal] = .whenRisky
    let said = SafetyContext(approvals: both, recentWords: "allow it to run the command", otherAI: true)
    #expect(RiskRules.evaluate(digit, said) == .allow)
  }

  @Test func keysThatAnswerAPromptCountButReturnAfterTypingSends() {
    let context = SafetyContext(approvals: .standard, otherAI: true)
    let digit = ProposedAction(.key(KeyChord("1")), target: Self.code, because: .user)
    #expect(RiskRules.evaluate(digit, context) != .allow)
    let enter = ProposedAction(.key(KeyChord("return")), target: Self.code, because: .user)
    #expect(RiskRules.otherAIApproval(enter, context)?.button == "Return")
    var typed = context
    typed.typedJustBefore = true
    #expect(RiskRules.otherAIApproval(enter, typed) == nil)
  }

  @Test func onlyTasksMeetTheRuleAndOtherButtonsAreLeftAlone() {
    let conductor = SafetyContext(approvals: .standard)
    #expect(RiskRules.otherAIApproval(Self.press("Yes"), conductor)?.button == "Yes")
    #expect(RiskRules.evaluate(Self.press("Open file"), SafetyContext(otherAI: true)) == .allow)
    #expect(RiskRules.otherAIApproval(Self.press("Open file"), SafetyContext(otherAI: true)) == nil)
  }

  @Test func theKindIsInSettingsAndAlwaysAsksByDefault() {
    #expect(ApprovalKind.allCases.contains(.otherAI))
    // Like terminal commands, never Just do it.
    #expect(ApprovalKind.otherAI.levels == [.alwaysAsk, .whenRisky])
    var approvals = Approvals.standard
    approvals[.otherAI] = .justDoIt
    #expect(approvals[.otherAI] == .whenRisky)
    #expect(Approvals.standard[.otherAI] == .alwaysAsk)
    #expect(ApprovalKind.otherAI.title == "Another app's AI asks to do something")
  }
}

/// Taking the hands for a background task (plan 30).
@Suite struct TaskTakeoverTests {
  @Test func takingTheHandsLiftsAPauseButNotStop() {
    let stop = StopController()
    stop.liftTakeover()
    stop.userInput()
    #expect(stop.halted == .userTookOver)
    stop.liftTakeover()
    #expect(stop.halted == nil)
    stop.stop()
    stop.liftTakeover()
    #expect(stop.halted == .stopped)
  }

  @Test func inputAfterTakingTheHandsPausesBeforeTheStepActs() {
    let stop = StopController()
    stop.liftTakeover()
    // The app comes forward; the step hasn't begun when the owner types.
    #expect(stop.userInput())
    let ticket = stop.begin()
    #expect(throws: StopController.Halt.userTookOver) { try stop.check(ticket) }
    stop.end(ticket)
  }

  @Test func onlyAnswerKeysAnswerAPrompt() {
    #expect(KeyChord("y").answersPrompt)
    #expect(KeyChord("n").answersPrompt)
    #expect(KeyChord("2").answersPrompt)
    #expect(!KeyChord("a").answersPrompt)
    #expect(!KeyChord("y", [.cmd]).answersPrompt)
    #expect(KeyChord("a").typesCharacter)
    #expect(KeyChord("A", [.shift]).typesCharacter)
    #expect(!KeyChord("a", [.cmd]).typesCharacter)
    #expect(!KeyChord("return").typesCharacter)
  }
}
