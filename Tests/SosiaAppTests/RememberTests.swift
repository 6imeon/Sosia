import Brain
import Foundation
import Testing

@testable import SosiaApp

/// Remember across sleep (plan 36): the setting, the board at sleep, the words, and the conversation kept or forgotten.
@Suite @MainActor
struct RememberSettingsTests {
  @Test func theLengthIsSavedAndOldOrOddSettingsTakeTheDefault() throws {
    let defaults = try #require(UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)"))
    let store = SettingsStore(defaults: defaults)
    #expect(store.settings.remember == .hour)
    store.settings.remember = .off
    #expect(SettingsStore(defaults: defaults).settings.remember == .off)
    defaults.set(Data(#"{"effort":"high","remember":"for-ever"}"#.utf8), forKey: SettingsStore.key)
    let odd = SettingsStore(defaults: defaults).settings
    #expect(odd.remember == .hour)
    #expect(odd.pick(for: ClaudeCodeConnection()).effort == "high")
  }

  @Test func eachLengthHasItsDuration() {
    #expect(RememberAfterSleep.off.duration == nil)
    #expect(RememberAfterSleep.tenMinutes.duration == .seconds(600))
    #expect(RememberAfterSleep.hour.duration == .seconds(3_600))
    #expect(RememberAfterSleep.eightHours.duration == .seconds(28_800))
  }
}

@Suite struct StopForSleepTests {
  @Test func openTasksAreStoppedAndKeptAndTheirNamesComeBack() throws {
    var board = JobBoard()
    try board.start(title: "Render", app: "Blender", bundleID: nil, startedBy: "")
    try board.start(title: "Tests", app: "Claude", bundleID: nil, startedBy: "")
    try board.start(title: "Export", app: "Keynote", bundleID: nil, startedBy: "")
    try board.update("t2", step: "Running the tests", state: .needsYou, question: "Which branch?", answers: ["main"])
    try board.finish("t3")
    #expect(board.stopForSleep() == ["t1", "t2"])
    #expect(board.jobs.map(\.state) == [.stopped, .stopped, .done])
    // A task with no step yet says why it stopped; one with a step keeps it, as how far it got.
    #expect(board.jobs[0].step == JobBoard.sleptStep)
    #expect(board.jobs[1].step == "Running the tests")
    #expect(board.jobs[1].question == nil)
    #expect(board.jobs[1].answers.isEmpty)
    #expect(board.open.isEmpty)
    // Ids go on counting, so an old name never means a new task.
    #expect(try board.start(title: "Next", app: "Claude", bundleID: nil, startedBy: "").name == "t4")
  }

  @Test func aBoardWithNothingOpenStaysAsItIs() throws {
    var board = JobBoard()
    try board.start(title: "Render", app: "Blender", bundleID: nil, startedBy: "")
    try board.finish("t1")
    let before = board
    #expect(board.stopForSleep().isEmpty)
    #expect(board == before)
  }
}

@Suite struct AfterSleepWordsTests {
  private func record(
    _ slept: Duration, _ why: SleepReason, turn: Bool = false, tasks: [String] = []
  ) -> (SleepRecord, ContinuousClock.Instant) {
    let now = ContinuousClock.now
    return (SleepRecord(at: now - slept, why: why, stoppedTurn: turn, tasks: tasks), now)
  }

  @Test func everythingStoppedIsNamedAndGoesOnOnlyWhenAsked() {
    let (slept, now) = record(.seconds(240), .stop, turn: true, tasks: ["t1", "t2"])
    #expect(
      TalkWords.afterSleep(slept, now: now)
        == "Sosia slept for about 4 minutes, after the owner stopped it, and has just been woken. Sleeping stopped "
        + "what you were doing and stopped tasks t1, t2. Nothing ran while it slept, and the screen may have "
        + "changed: look before you act. Go on with what was stopped only if the owner asks.")
  }

  @Test func withNothingStoppedTheNoteIsShort() {
    let (slept, now) = record(.seconds(20), .idle)
    let words = TalkWords.afterSleep(slept, now: now)
    #expect(
      words
        == "Sosia slept for less than a minute, after a quiet spell, and has just been woken. Nothing ran while it "
        + "slept, and the screen may have changed: look before you act.")
  }

  @Test func oneTaskAndNoReason() {
    let (slept, now) = record(.seconds(60), .other, tasks: ["t3"])
    #expect(
      TalkWords.afterSleep(slept, now: now).hasPrefix(
        "Sosia slept for about 1 minute, and has just been woken. Sleeping stopped task t3. "))
  }

  @Test func spansReadNaturally() {
    #expect(TalkWords.span(.seconds(29)) == "less than a minute")
    #expect(TalkWords.span(.seconds(30)) == "about 1 minute")
    #expect(TalkWords.span(.seconds(89 * 60)) == "about 89 minutes")
    #expect(TalkWords.span(.seconds(90 * 60)) == "about 2 hours")
    #expect(TalkWords.span(.seconds(8 * 3_600)) == "about 8 hours")
  }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct RememberConversationTests {
  /// A brain that never finishes "Build a starship" and answers anything else at once.
  private static let starship: FakeBrain.Script = { input, continuation in
    if input.text == "Build a starship" {
      continuation.yield(.words("Starting on the hull now, this takes a while. "))
    } else {
      continuation.yield(.words("OK."))
      continuation.yield(.done(.completed))
      continuation.finish()
    }
  }

  @Test func aKeptConversationTellsTheModelWhatSleepStopped() async {
    let rig = Rig(script: Self.starship)
    await rig.conversation.wake()
    rig.say("Build a starship")
    await rig.until("speaking") { rig.phases.last == .speaking }
    await rig.conversation.sleep(remember: true, why: .shortcut, stoppedTasks: ["t1"])
    await rig.until("asleep") { rig.phases.last == .idle }

    await rig.conversation.wake()
    await rig.until("the island line") { rig.notices.contains(TalkWords.remembered) }
    rig.say("Carry on")
    await rig.until("the next turn") { rig.brain.inputs.count == 2 }
    let next = rig.brain.inputs[1]
    let note = next.note ?? ""
    #expect(
      note.hasPrefix("Sosia slept for less than a minute, after the owner put it to sleep, and has just been woken."))
    #expect(note.contains("stopped what you were doing"))
    #expect(note.contains("stopped task t1"))
    #expect(note.contains(TalkWords.voiceNote))
    #expect(!note.contains("You were restarted"))
    // The cut was the sleep, not the owner talking over Sosia.
    #expect(!note.contains("The user cut in"))
    #expect(next.recap?.hasPrefix("User: Build a starship") == true)

    // Only the first turn after the wake carries it.
    rig.say("And the wings")
    await rig.until("the third turn") { rig.brain.inputs.count == 3 }
    #expect(rig.brain.inputs[2].note?.contains("Sosia slept") == false)
    await rig.close()
  }

  @Test func aFirstTurnReplacedBeforeTheBrainAnsweredPassesTheNoteOn() async {
    // "Carry" never gets an answer: the owner's next words replace it, as early start does.
    let rig = Rig { input, continuation in
      switch input.text {
      case "Build a starship": continuation.yield(.words("Starting on the hull now, this takes a while. "))
      case "Carry": break
      default:
        continuation.yield(.words("OK."))
        continuation.yield(.done(.completed))
        continuation.finish()
      }
    }
    await rig.conversation.wake()
    rig.say("Build a starship")
    await rig.until("speaking") { rig.phases.last == .speaking }
    await rig.conversation.sleep(remember: true, why: .stop)
    await rig.conversation.oweRecap()
    await rig.conversation.wake()
    rig.say("Carry")
    await rig.until("the first turn") { rig.brain.inputs.count == 2 }
    rig.say("Carry on please")
    await rig.until("the turn that replaced it") { rig.brain.inputs.count == 3 }
    for input in rig.brain.inputs[1...2] {
      #expect(input.note?.contains("You were restarted while Sosia slept") == true)
      #expect(input.note?.contains("after the owner stopped it") == true)
    }
    // That one was answered: the next has neither.
    await rig.until("the answer") { rig.phases.last == .listening }
    rig.say("And the wings")
    await rig.until("the next turn") { rig.brain.inputs.count == 4 }
    #expect(rig.brain.inputs[3].note?.contains("Sosia slept") == false)
    #expect(rig.brain.inputs[3].note?.contains("You were restarted") == false)
    await rig.close()
  }

  @Test func withNothingStoppedTheIslandSaysNothing() async {
    var timing = Conversation.Timing()
    timing.idleAfter = .milliseconds(30)
    let rig = Rig(timing: timing, script: FakeBrain.replying("Hi."))
    await rig.conversation.wake()
    rig.say("Hello")
    // The quiet spell starts only once the reply is over: the island can say Listening a moment before that.
    await rig.until("the reply is over") { rig.idleAfter(reply: "Hi.") }
    await rig.conversation.sleep(remember: true, why: .idle)
    await rig.conversation.wake()
    rig.say("Again")
    await rig.until("the next turn") { rig.brain.inputs.count == 2 }
    #expect(!rig.notices.contains(TalkWords.remembered))
    let note = rig.brain.inputs[1].note ?? ""
    #expect(note.contains("after a quiet spell"))
    #expect(!note.contains("Go on with"))
    #expect(rig.brain.inputs[1].recap?.hasPrefix("User: Hello") == true)
    await rig.close()
  }

  @Test func withoutRememberingTheNextWakeIsNew() async {
    let rig = Rig(script: Self.starship)
    await rig.conversation.wake()
    rig.say("Build a starship")
    await rig.until("speaking") { rig.phases.last == .speaking }
    #expect(await rig.conversation.sleep())
    await rig.conversation.wake()
    rig.say("Carry on")
    await rig.until("the next turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.inputs[1].recap == nil)
    #expect(rig.brain.inputs[1].note?.contains("Sosia slept") == false)
    #expect(!rig.notices.contains(TalkWords.remembered))
    await rig.close()
  }

  @Test func forgettingDropsWhatWasKept() async {
    let rig = Rig(script: Self.starship)
    await rig.conversation.wake()
    #expect(await rig.conversation.forget() == false)
    rig.say("Build a starship")
    await rig.until("speaking") { rig.phases.last == .speaking }
    await rig.conversation.sleep(remember: true, why: .stop)
    #expect(await rig.conversation.forget())
    #expect(await rig.conversation.forget() == false)
    await rig.conversation.wake()
    rig.say("Carry on")
    await rig.until("the next turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.inputs[1].recap == nil)
    #expect(rig.brain.inputs[1].note?.contains("Sosia slept") == false)
    #expect(!rig.notices.contains(TalkWords.remembered))
    await rig.close()
  }

  @Test func aReplacedBrainGetsTheRecapOnce() async {
    let rig = Rig(script: Self.starship)
    await rig.conversation.wake()
    rig.say("Build a starship")
    await rig.until("speaking") { rig.phases.last == .speaking }
    await rig.conversation.sleep(remember: true, why: .shortcut)
    await rig.conversation.oweRecap()
    await rig.conversation.wake()
    rig.say("Carry on")
    await rig.until("the next turn") { rig.brain.inputs.count == 2 }
    let note = rig.brain.inputs[1].note ?? ""
    #expect(note.hasPrefix("You were restarted while Sosia slept, so you don't have the conversation so far."))
    #expect(note.contains("User: Build a starship"))
    #expect(note.contains("Sosia slept for less than a minute"))
    rig.say("And the wings")
    await rig.until("the third turn") { rig.brain.inputs.count == 3 }
    #expect(rig.brain.inputs[2].note?.contains("You were restarted") == false)
    await rig.close()
  }

  @Test func nothingToRecapOwesNothing() async {
    let rig = Rig(script: FakeBrain.replying("Hi."))
    await rig.conversation.wake()
    await rig.conversation.sleep(remember: true, why: .shortcut)
    await rig.conversation.oweRecap()
    await rig.conversation.wake()
    rig.say("Hello")
    await rig.until("the turn") { rig.brain.inputs.count == 1 }
    #expect(rig.brain.inputs[0].note?.contains("You were restarted") == false)
    await rig.close()
  }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RememberHostTests {
  @Test func aKeptSleepKeepsTheChecklistHiddenAndTheMarkCount() async {
    let rig = HostRig(answer: .confirmed)
    _ = await rig.call("plan", ["set": ["Hull", "Wings"]])
    let first = await rig.call("note", ["text": "Hull here"])
    #expect(first.firstText?.hasPrefix("ok: m1") == true)
    await rig.host.sleep(keeping: true)
    // What the host's wake does, without starting a real screen capture.
    rig.stop.resume()
    // Hidden, as after a cut turn, until the model takes it up again.
    #expect(rig.shown.plans.withLock { $0.last } == .some(nil))
    #expect(await rig.host.newTurn()?.contains("Hull") == true)
    let changed = await rig.call("plan", ["changes": [["change": "done", "item": 1]]])
    #expect(changed.isError == false)
    // Mark ids go on counting, so the model's m1 never means a new mark.
    let second = await rig.call("note", ["text": "Wings here"])
    #expect(second.firstText?.hasPrefix("ok: m2") == true)
  }

  @Test func forgettingDropsWhatWasKept() async {
    let rig = HostRig(answer: .confirmed)
    _ = await rig.call("plan", ["set": ["Hull", "Wings"]])
    _ = await rig.call("note", ["text": "Hull here"])
    await rig.host.sleep(keeping: true)
    rig.host.forget()
    // What the host's wake does, without starting a real screen capture.
    rig.stop.resume()
    #expect(
      await rig.call("plan", ["changes": [["change": "done", "item": 1]]]).firstText?.hasPrefix("no_plan") == true)
    #expect(await rig.call("note", ["text": "Again"]).firstText?.hasPrefix("ok: m1") == true)
  }
}
