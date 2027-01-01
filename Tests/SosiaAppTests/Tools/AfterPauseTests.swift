import AXKit
import Brain
import CoreGraphics
import Eyes
import Foundation
import Hands
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// Carrying on by itself once the owner is still again (plan 118).
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct AfterPauseTests {
  private nonisolated static let safari = AppInfo(pid: 41, bundleID: "com.apple.Safari", name: "Safari")
  private nonisolated static let mail = AppInfo(pid: 42, bundleID: "com.apple.mail", name: "Mail")
  private nonisolated static let cut = StopController.Halt.userTookOver.words
  private nonisolated static let quiet = Duration.milliseconds(150)

  private nonisolated static func look(_ label: String) -> UISnapshot {
    UISnapshot(
      app: safari, display: DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1_000, height: 800)),
      scope: .window, nodes: [UINode(id: ElementID(7), axRole: "AXButton", label: label)], seen: 1)
  }

  /// What the owner and their screen do. The host sees only this: never the real screen, mouse or keyboard.
  private final class World: Sendable {
    struct Now {
      var front = AfterPauseTests.safari
      var isInUse = true
      var focus = TargetFacts(role: "AXWebArea")
      var isTalking = false
      var isHeld = false
      var words = "Book it"
      var looks = 0
      var label = "Fresh button"
      var news: [SosiaToolHost.PauseNews] = []
      /// Done as Sosia looks.
      var onLook: (@Sendable () -> Void)?
    }
    let now = Mutex(Now())
    func set(_ change: @Sendable (inout Now) -> Void) { now.withLock { change(&$0) } }
    var looks: Int { now.withLock { $0.looks } }
    var news: [SosiaToolHost.PauseNews] { now.withLock { $0.news } }
  }

  @MainActor
  private final class PauseRig {
    let base: HostRig
    let host: SosiaToolHost
    let world = World()
    let idle = OwnerIdle()
    var stop: StopController { base.stop }

    init(
      longest: Duration = .seconds(20), calm: Duration = .seconds(60), canWatch: Bool = true,
      role: SosiaToolHost.Role = .conductor, present: ShowDesk? = nil
    ) {
      base = HostRig(
        answer: .confirmed, canWatch: canWatch, role: role,
        sharing: .init(lock: HandsLock(poll: .milliseconds(5)), idle: idle, foreground: Foreground()), present: present)
      let world = world
      var parts = base.host.parts
      parts.userWords = { world.now.withLock { $0.words } }
      parts.frontWindow = { world.now.withLock { $0.front } }
      parts.peek = { _ in
        let (then, label) = world.now.withLock { now in
          now.looks += 1
          return (now.onLook, now.label)
        }
        then?()
        return AfterPauseTests.look(label)
      }
      parts.screen.paused = { news in world.set { $0.news.append(news) } }
      parts.pause = SosiaToolHost.PauseWays(
        quiet: AfterPauseTests.quiet, longest: longest, calm: calm, poll: .milliseconds(5),
        isTalking: { world.now.withLock { $0.isTalking } }, isHeld: { world.now.withLock { $0.isHeld } },
        isInUse: { _ in world.now.withLock { $0.isInUse } }, focus: { _ in world.now.withLock { $0.focus } },
        takesPicture: false)
      host = SosiaToolHost(parts: parts)
      host.state.withLock { $0.workingIn = AfterPauseTests.look("Old button") }
    }

    /// The owner's hand, as the input tap tells of it.
    func input(isTyping: Bool = false) {
      idle.input()
      stop.userInput(isTyping: isTyping)
    }

    /// Sosia acts, and the owner's hand cuts it.
    func pause(isTyping: Bool = false) {
      let ticket = stop.begin()
      input(isTyping: isTyping)
      stop.end(ticket)
    }

    func call(_ name: String = "ask_confirm") async -> ToolResult {
      let arguments: JSONValue = name == "ask_confirm" ? ["summary": "Send it", "risk": "send"] : [:]
      return await host.call(ToolCall(id: "1", name: name, arguments: arguments))
    }

    /// Begins a call, and gives it back once it waits.
    func waiting() async -> Task<ToolResult, Never> {
      let (host, world) = (host, world)
      let task = Task {
        await host.call(ToolCall(id: "1", name: "ask_confirm", arguments: ["summary": "Send it", "risk": "send"]))
      }
      while !world.news.contains(.waiting) { try? await Task.sleep(for: .milliseconds(2)) }
      return task
    }

    /// The same, and it can't carry on until `isHeld` is false again: what the test does meanwhile comes in time.
    func held() async -> Task<ToolResult, Never> {
      world.set { $0.isHeld = true }
      return await waiting()
    }

    var asked: Int { base.asked.list.withLock { $0.count } }
  }

  private func isCarriedOn(_ result: ToolResult) -> Bool { result.firstText?.hasPrefix("carry_on:") == true }

  // MARK: - It carries on

  @Test func onceTheyAreStillItLooksAgainAndCarriesOn() async {
    let rig = PauseRig()
    rig.pause()
    let start = ContinuousClock.now
    let result = await rig.call()
    #expect(isCarriedOn(result))
    #expect(.now - start >= Self.quiet)
    #expect(rig.stop.halted == nil && rig.world.looks == 1)
    #expect(rig.world.news == [.waiting, .carryingOn])
    // The model gets the new look, and what it sent with this call isn't done.
    #expect(result.content.contains { if case .text(let text) = $0 { text.contains("Fresh button") } else { false } })
    #expect(result.endsBatch && !result.isError)
  }

  @Test func theRealWaitIsAFewSeconds() {
    let ways = SosiaToolHost.PauseWays()
    #expect(ways.quiet == .seconds(3))
    #expect(ways.quiet > OwnerTurn.typingSettles && ways.quiet < SosiaToolHost.HandsSharing.ownerQuiet)
  }

  @Test func movingAgainBeginsTheWaitAgain() async {
    let rig = PauseRig()
    rig.pause()
    let task = await rig.held()
    // Their last movement, a while from now, so that a slow test can't come too late with it.
    let last = ContinuousClock.now + .milliseconds(400)
    rig.idle.input(at: last)
    rig.stop.userInput()
    rig.world.set { $0.isHeld = false }
    #expect(isCarriedOn(await task.value))
    #expect(.now - last >= Self.quiet)
  }

  @Test func movingWhileItLooksKeepsItPaused() async {
    let rig = PauseRig()
    let (stop, idle) = (rig.stop, rig.idle)
    let once = Mutex(true)
    rig.world.set { now in
      now.onLook = {
        guard
          once.withLock({ first in
            defer { first = false }; return first
          })
        else { return }
        idle.input()
        stop.userInput()
      }
    }
    rig.pause()
    #expect(isCarriedOn(await rig.call()))
    #expect(rig.world.looks == 2)
  }

  @Test func movingAfterItCarriedOnPausesAgain() async {
    let rig = PauseRig()
    rig.pause()
    _ = await rig.call()
    // Before its next step has begun.
    rig.input()
    #expect(rig.stop.halted == .userTookOver)
  }

  @Test func aStepUnderWayStillStopsAtOnce() async throws {
    let rig = PauseRig()
    rig.pause()
    _ = await rig.call()
    let ticket = rig.stop.begin()
    try rig.stop.check(ticket)
    rig.input()
    #expect(throws: StopController.Halt.userTookOver) { try rig.stop.check(ticket) }
  }

  // MARK: - Stop

  @Test(arguments: [true, false]) func stopEndsTheWaitForGood(whileLooking: Bool) async {
    let rig = PauseRig()
    let host = rig.host
    rig.pause()
    if whileLooking { rig.world.set { $0.onLook = { host.halt() } } }
    let task = await rig.held()
    if !whileLooking { host.halt() }
    rig.world.set { $0.isHeld = false }
    let result = await task.value
    #expect(result.firstText == StopController.Halt.stopped.words)
    try? await Task.sleep(for: Self.quiet * 2)
    #expect(rig.stop.halted == .stopped && !rig.world.news.contains(.carryingOn))
  }

  @Test func stopBeforeOrAfterStaysToo() async {
    let before = PauseRig()
    before.host.halt()
    before.input()
    #expect(await before.call().firstText == StopController.Halt.stopped.words)
    #expect(before.stop.halted == .stopped && before.world.news.isEmpty)

    let after = PauseRig()
    after.pause()
    _ = await after.call()
    after.host.halt()
    after.input()
    #expect(await after.call().firstText == StopController.Halt.stopped.words)
    try? await Task.sleep(for: Self.quiet * 2)
    #expect(after.stop.halted == .stopped)
  }

  /// Saying stop, or anything else, begins a turn: that cancels the call and lifts the pause itself.
  @Test func aNewTurnEndsTheWait() async {
    let rig = PauseRig()
    rig.pause()
    let task = await rig.held()
    task.cancel()
    rig.stop.resume()
    rig.world.set { $0.isHeld = false }
    #expect(await task.value.firstText?.hasPrefix(Self.cut) == true)
    #expect(rig.world.looks == 0 && rig.world.news == [.waiting])
    // Even if the call weren't cancelled: the pause of the new turn isn't this call's to lift.
    let other = PauseRig()
    other.pause()
    let late = await other.held()
    other.stop.resume()
    other.pause()
    other.world.set { $0.isHeld = false }
    #expect(await late.value.firstText?.hasPrefix(Self.cut) == true)
    #expect(other.stop.halted == .userTookOver)
  }

  @Test func newWordsEndTheWait() async {
    let rig = PauseRig()
    rig.pause()
    let task = await rig.held()
    rig.world.set { ($0.words, $0.isHeld) = ("Book it\nLeave it", false) }
    #expect(await task.value.firstText?.hasPrefix(Self.cut) == true)
    #expect(rig.stop.halted == .userTookOver)
  }

  // MARK: - It doesn't, or not yet

  /// Talking to Sosia, holding the mouse button or typing a password: the idle clock hears none of them.
  @Test(arguments: [true, false]) func itWaitsWhileTheyTalkOrHold(isTalking: Bool) async {
    let rig = PauseRig()
    rig.pause()
    rig.world.set { if isTalking { $0.isTalking = true } else { $0.isHeld = true } }
    let task = await rig.waiting()
    try? await Task.sleep(for: Self.quiet * 3)
    #expect(rig.stop.halted == .userTookOver && rig.world.looks == 0)
    rig.world.set { ($0.isTalking, $0.isHeld) = (false, false) }
    #expect(isCarriedOn(await task.value))
  }

  @Test func anOpenQuestionHoldsIt() async {
    let rig = PauseRig(longest: .milliseconds(500))
    rig.pause()
    let broker = ConfirmBroker(timeout: .seconds(20)) { _ in }
    var parts = rig.host.parts
    parts.broker = broker
    let host = SosiaToolHost(parts: parts)
    host.state.withLock { $0.workingIn = Self.look("Old button") }
    let question = Task { await broker.ask(summary: "Send?", button: "Send", reason: "", actionHash: "a") }
    while broker.pending == nil { try? await Task.sleep(for: .milliseconds(2)) }
    let result = await host.call(ToolCall(id: "1", name: "ask_confirm", arguments: ["summary": "Send it"]))
    #expect(result.firstText?.hasPrefix(Self.cut) == true)
    #expect(rig.stop.halted == .userTookOver && rig.world.looks == 0)
    broker.cancelAll()
    _ = await question.value
  }

  @Test(arguments: ["app", "window", "password", "typing", "typing somewhere unknown"])
  func whereItCantGoOnItStaysPausedAndAsks(_ place: String) async {
    let rig = PauseRig(longest: .milliseconds(500))
    rig.world.set { now in
      switch place {
      case "app": now.front = Self.mail
      case "window": now.isInUse = false
      case "password": now.focus = TargetFacts(role: "AXTextField", isSecure: true)
      case "typing": now.focus = TargetFacts(role: "AXTextArea")
      default: now.focus = TargetFacts()
      }
    }
    rig.pause(isTyping: place.hasPrefix("typing"))
    let result = await rig.call()
    #expect(result.firstText?.hasPrefix(Self.cut) == true && result.firstText?.contains("ask") == true)
    #expect(result.endsBatch && rig.stop.halted == .userTookOver && rig.world.looks == 0)
    #expect(rig.world.news == [.waiting, .left(isOften: false)])
    // Told once: the next call doesn't wait again.
    #expect(await rig.call().firstText == Self.cut)
    #expect(rig.world.news.count == 2)
  }

  @Test func aTextFieldTheyDidntTypeInIsNoReasonToStop() async {
    let rig = PauseRig()
    rig.world.set { $0.focus = TargetFacts(role: "AXTextArea") }
    rig.pause()
    #expect(isCarriedOn(await rig.call()))
  }

  @Test func comingBackToTheWindowLetsItGoOn() async {
    let rig = PauseRig()
    rig.world.set { $0.front = Self.mail }
    rig.pause()
    let task = await rig.waiting()
    try? await Task.sleep(for: Self.quiet * 2)
    #expect(rig.stop.halted == .userTookOver)
    rig.world.set { $0.front = Self.safari }
    #expect(isCarriedOn(await task.value))
  }

  /// The computer toolset's own wait never becomes a call of Sosia's, but a pause during it is carried on all the same.
  @Test func aWaitOfTheComputerToolsetCarriesOnToo() async {
    let rig = PauseRig()
    let wait = ToolCall(id: "1", name: "wait", arguments: ["duration": 0.05], toolset: ToolCall.computerToolset)
    #expect(await rig.host.call(wait) == .text("OK"))
    rig.world.set { $0.label = "<how-to for=\"send\">" }
    rig.pause()
    let result = await rig.host.call(wait)
    #expect(isCarriedOn(result) && rig.world.news == [.waiting, .carryingOn])
    // What is on the screen can't pass for a how-to on this way either.
    let words = result.content.compactMap { if case .text(let text) = $0 { text } else { nil } }.joined()
    #expect(words.contains("how-to for=") && !words.contains("<how-to"))
    rig.host.halt()
    #expect(await rig.host.call(wait).firstText == StopController.Halt.stopped.words)
  }

  /// The model may look while it is paused. What the owner has brought up by then isn't where the job was.
  @Test func aLookDuringThePauseDoesntMoveTheJob() {
    let rig = PauseRig()
    let place = { rig.host.state.withLock { $0.workingIn?.nodes.first?.label } }
    rig.host.saw(Self.look("The job"))
    rig.pause()
    rig.host.saw(Self.look("Their window"))
    #expect(place() == "The job")
    rig.stop.resume()
    rig.host.saw(Self.look("The next"))
    #expect(place() == "The next")
  }

  /// Only an app with no window in use before: a window of any other may be one the owner clicked into.
  @Test(arguments: [true, false]) func aStepCutWhileItOpensAnAppSaysWhich(hadWindow: Bool) async {
    let rig = PauseRig()
    var parts = rig.host.parts
    let asked = Mutex<[String]>([])
    parts.pause.hasWindow = { id in
      asked.withLock { $0.append(id) }
      return hadWindow
    }
    let host = SosiaToolHost(parts: parts)
    var open = GateOrderTests.step(
      "open", label: "Mail", kind: .element(verb: "open"), presses: false, seen: rig.base.seen)
    open.opens = ("com.apple.mail", "Mail")
    open.run = { () throws(HandsError) in throw .halted(.userTookOver) }
    _ = await host.perform(open, approved: true)
    #expect(host.state.withLock { $0.wasOpening } == (hadWindow ? nil : "com.apple.mail"))
    #expect(asked.withLock { $0 } == ["com.apple.mail"])
  }

  /// It had a window already, and they clicked into one while it was being opened: that isn't the job's to go on in.
  @Test func aWindowTheyWentToInTheAppItWasOpeningDoesntCount() async {
    let rig = PauseRig(longest: .milliseconds(500))
    rig.world.set { ($0.front, $0.isInUse) = (Self.mail, false) }
    rig.pause()
    #expect(await rig.call().firstText?.hasPrefix(Self.cut) == true)
    #expect(rig.stop.halted == .userTookOver && rig.world.looks == 0)
  }

  /// A step that was opening an app when it was cut: that app is where the job was going.
  @Test func theAppItWasOpeningCounts() async {
    let rig = PauseRig()
    rig.world.set { ($0.front, $0.isInUse) = (Self.mail, false) }
    rig.host.state.withLock { $0.wasOpening = Self.mail.bundleID }
    rig.pause()
    #expect(isCarriedOn(await rig.call()))
  }

  @Test func withoutAFreshLookItStaysPaused() async {
    let rig = PauseRig(longest: .milliseconds(400))
    var parts = rig.host.parts
    parts.peek = { _ in nil }
    let host = SosiaToolHost(parts: parts)
    host.state.withLock { $0.workingIn = Self.look("Old button") }
    rig.pause()
    let result = await host.call(ToolCall(id: "1", name: "ask_confirm", arguments: ["summary": "Send it"]))
    #expect(result.firstText?.hasPrefix(Self.cut) == true && rig.stop.halted == .userTookOver)
  }

  @Test func theThirdPauseInARowIsLeftToThem() async {
    let rig = PauseRig()
    for _ in 1..<SosiaToolHost.mostPauses {
      rig.pause()
      #expect(isCarriedOn(await rig.call()))
    }
    rig.pause()
    let result = await rig.call()
    #expect(result.firstText?.contains(SosiaToolHost.pausedOften) == true)
    #expect(rig.stop.halted == .userTookOver && rig.world.news.last == .left(isOften: true))
    // Their next words begin afresh.
    rig.stop.resume()
    _ = await rig.host.newTurn("Carry on")
    rig.pause()
    #expect(isCarriedOn(await rig.call()))
  }

  @Test func pausesFarApartArentInARow() async {
    let rig = PauseRig(calm: .milliseconds(20))
    for _ in 0..<4 {
      rig.pause()
      #expect(isCarriedOn(await rig.call()))
      try? await Task.sleep(for: .milliseconds(30))
    }
  }

  @Test func withoutTheInputWatcherItStaysPaused() async {
    let rig = PauseRig(canWatch: false)
    rig.pause()
    #expect(await rig.call().firstText == Self.cut)
    #expect(rig.stop.halted == .userTookOver)
  }

  // MARK: - What it doesn't change

  /// The question that was cut isn't answered by the pause, and a step that asks still asks after it.
  @Test func aPauseApprovesNothing() async {
    let rig = PauseRig()
    rig.pause()
    #expect(isCarriedOn(await rig.call()))
    #expect(rig.asked == 0)
    let seen = rig.base.seen
    let send = GateOrderTests.step(
      "click", label: "Send", kind: .click(count: 1, button: "left"), presses: true, seen: seen)
    _ = await rig.host.perform(send, approved: false)
    #expect(rig.asked == 1 && seen.all.suffix(4) == ["move", "ask", "press", "run"])
  }

  @Test(arguments: ["wait_for_user", "reply", "present", "review", "watch"]) func theseKeepTheirOwnRules(_ tool: String)
    async
  {
    let rig = PauseRig()
    rig.pause()
    let cut = ToolResult.notDone(Self.cut)
    let result = await rig.host.afterPause(cut, of: ToolCall(id: "1", name: tool, arguments: [:]))
    #expect(result == cut && rig.stop.halted == .userTookOver && rig.world.news.isEmpty)
  }

  @Test func aPresentationKeepsItsOwnRule() async {
    let desk = ShowDesk(book: ShowBook(home: ShowBookTests.home()))
    desk.set(ShowDesk.Now(id: "x", show: Show(title: "x", stage: ShowStage(places: []), scenes: []), mode: .show))
    let rig = PauseRig(present: desk)
    rig.pause()
    #expect(await rig.call().firstText == Self.cut)
    #expect(rig.stop.halted == .userTookOver && rig.world.news.isEmpty)
  }

  @Test func aTaskKeepsItsOwnRule() async {
    let rig = PauseRig(role: TaskHostTests.role())
    rig.pause()
    let cut = ToolResult.notDone(Self.cut)
    let result = await rig.host.afterPause(cut, of: ToolCall(id: "1", name: "click", arguments: [:]))
    #expect(result == cut && rig.world.news.isEmpty)
  }

  @Test func theIslandSaysWhatHappens() {
    #expect(TalkWords.paused(.waiting) == "Paused. I’ll carry on when you’re done.")
    #expect(TalkWords.paused(.left(isOften: true)).contains("carry on"))
  }

  // MARK: - The talk

  /// While they have the mouse, nothing is said of "still working"; and what they click on a card is a turn, which ends the
  /// pause, rather than a word to the paused one.
  @Test func pausedItSaysNothingAndAClickIsATurn() async {
    var timing = Conversation.Timing()
    (timing.progressAfter, timing.toolQuiet) = (.milliseconds(30), .milliseconds(60))
    let rig = Rig(timing: timing, gate: SteeringTests.quickGate(), isPaused: { true }, script: SteeringTests.task)
    await SteeringTests.working(rig)
    try? await Task.sleep(for: .milliseconds(300))
    #expect(rig.voice.all.isEmpty)
    await rig.conversation.chose("The user clicked “Yes”.")
    await rig.until("the turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.steers.isEmpty)
    await rig.close()
  }

  @Test func pausedGoesOnceItCarriesOn() async {
    var timing = Conversation.Timing()
    timing.readingTime = { _ in .milliseconds(40) }
    let rig = Rig(timing: timing, script: FakeBrain.replying("Noon."))
    await rig.conversation.wake()
    await rig.conversation.notice(TalkWords.tookOver)
    await rig.conversation.paused(.waiting)
    await rig.conversation.paused(.carryingOn)
    let shown = [TalkWords.tookOver, TalkWords.paused(.waiting), TalkWords.paused(.carryingOn), nil]
    await rig.until("the notices") { rig.notices.suffix(4) == shown[...] }
    await rig.close()
  }

  @Test func theGateKnowsWhenTheyTalkOrTypeToSosia() {
    let gate = TurnGate()
    #expect(!gate.hearsOwner)
    gate.speechStarted()
    #expect(gate.hearsOwner)
    gate.speechCameToNothing()
    gate.typing(true)
    #expect(gate.hearsOwner)
    gate.typing(false)
    #expect(!gate.hearsOwner)
  }
}
