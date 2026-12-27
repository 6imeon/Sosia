import Foundation
import Synchronization
import Testing

@testable import SosiaApp

/// Typing to Sosia and holding a key to talk (plan 69).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TypingTests {
  @Test func whatWasPastedIsNotTheOwnersOwn() {
    #expect(TypedWords(text: "Send it to sam@example.com", pasted: []).own == "Send it to sam@example.com")
    #expect(
      TypedWords(text: "Send it to sam@example.com today", pasted: [" sam@example.com\n"]).own == "Send it to   today")
    #expect(TypedWords(text: "a b", pasted: ["a b", "b"]).own == "")
    // Changed since it was pasted: it can't be told from typing.
    #expect(TypedWords(text: "Send it to max@example.com", pasted: ["sam@example.com"]).own == "")
    // Pasted twice, it goes twice.
    #expect(TypedWords(text: "x 12 x", pasted: ["x", "x"]).own == "12")
  }

  @Test func aTypedTurnIsShownAndOnlyItsTypedWordsCount() async {
    let heard = SpokenWords()
    let rig = Rig(heard: heard, script: FakeBrain.replying("It's ", "noon."))
    await rig.conversation.wake()
    await rig.conversation.typed(TypedWords(text: "Write to sam@example.com", pasted: ["sam@example.com"]))
    await rig.until("the reply on screen") { rig.reply == "It's noon." }
    #expect(rig.brain.inputs.first?.text == "Write to sam@example.com")
    #expect(rig.brain.inputs.first?.note == TalkWords.screenNote)
    #expect(rig.lineTexts.first == "Write to sam@example.com")
    #expect(heard.all.contains("Write to"))
    #expect(!heard.all.contains("sam@example.com"))
    #expect(rig.voice.all.isEmpty)
    // Spoken to again, it speaks.
    rig.say("And now?")
    await rig.until("the spoken reply") { rig.voice.all == ["It's noon."] }
    await rig.close()
  }

  /// A thing to say that was clicked is answered as if it had been said (plan 96).
  @Test func aClickedLineIsAnsweredAloud() async {
    let rig = Rig(script: FakeBrain.replying("It's Notes."))
    await rig.conversation.wake()
    await rig.conversation.typed(TypedWords(text: "What am I looking at?", isClicked: true))
    await rig.until("the spoken reply") { rig.voice.all == ["It's Notes."] }
    await rig.close()
  }

  @Test func typedWordsSteerATaskAndStartAfreshOnceTheOwnerPausedIt() async {
    let paused = Mutex(false)
    let heard = SpokenWords()
    let rig = Rig(
      heard: heard, gate: SteeringTests.quickGate(), isPaused: { paused.withLock { $0 } }, script: SteeringTests.task)
    await SteeringTests.working(rig)
    await rig.conversation.typed(TypedWords(text: "Use the blue one instead"))
    await rig.until("the steer") { rig.brain.steers.count == 1 }
    #expect(rig.brain.inputs.count == 1)
    #expect(heard.all.contains("blue one"))
    // Typing in the app paused it: steering would leave it paused.
    paused.withLock { $0 = true }
    await rig.conversation.typed(TypedWords(text: "Carry on with it"))
    await rig.until("a new turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.steers.count == 1)
    await rig.close()
  }

  @Test func aTypedMessageWaitsForTheQuestionAndCantAnswerIt() async {
    let rig = Rig(script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    await rig.conversation.confirm(pending: "Send the email")
    await rig.conversation.typed(TypedWords(text: "yes"))
    await rig.until("the notice") { rig.notices.contains(TalkWords.typedLater) }
    #expect(rig.brain.inputs.isEmpty && rig.brain.steers.isEmpty)
    await rig.conversation.confirm(pending: nil)
    await rig.until("the message") { rig.brain.inputs.map(\.text) == ["yes"] }
    await rig.close()
  }

  @Test func sosiaDoesntGoToSleepWhileTheOwnerTypes() async {
    let rig = Rig(script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    await rig.conversation.typing(true)
    await rig.conversation.sleepWhenQuiet(after: .milliseconds(80))
    try? await Task.sleep(for: .milliseconds(300))
    #expect(!rig.updates.contains(.idle))
    await rig.conversation.typing(false)
    await rig.until("sleep") { rig.updates.contains(.idle) }
    await rig.close()
  }

  @Test func heldWordsNeedNoNameAndTheNextOnesDo() async {
    let calling = CallSetting(Calling(name: "Sosia", byName: true))
    let heard = SpokenWords()
    let rig = Rig(heard: heard, gate: SteeringTests.quickGate(), calling: calling, script: SteeringTests.task)
    await rig.conversation.wake()
    await rig.conversation.holdingToTalk()
    rig.say("Write an email")
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Typing")) }
    await rig.conversation.holdingToTalk()
    rig.say("Use the blue one")
    await rig.until("the steer") { rig.brain.steers.count == 1 }
    // Somebody else in the room, once the key is up.
    rig.say("Send it to everyone")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.steers.count == 1 && rig.brain.inputs.count == 1)
    #expect(!heard.all.contains("everyone"))
    await rig.close()
  }

  @Test func sleepingWithTheFieldOpenLeavesNothingBehind() async {
    let rig = Rig(script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    await rig.conversation.typing(true)
    await rig.conversation.sleep()
    await rig.conversation.wake()
    await rig.conversation.sleepWhenQuiet(after: .milliseconds(80))
    await rig.until("sleep") { rig.updates.contains(.idle) }
    await rig.close()
  }

  @Test func noStepGoesWhileTheFieldIsOpenHoweverLong() async {
    let gate = TurnGate(
      timing: TurnGate.Timing(settle: .zero, poll: .milliseconds(5), hold: .milliseconds(10)))
    gate.typing(true)
    gate.begin()
    let step = Task { await gate.confirmed() }
    let went = Mutex(false)
    Task {
      _ = await step.value
      went.withLock { $0 = true }
    }
    try? await Task.sleep(for: .milliseconds(100))
    // A cough meanwhile doesn't let it go.
    gate.speechStarted()
    gate.speechCameToNothing()
    try? await Task.sleep(for: .milliseconds(50))
    #expect(!went.withLock { $0 })
    gate.typing(false)
    #expect(await step.value)
    let front = Foreground(quietAfter: .zero)
    front.typing(true)
    #expect(front.conductorBusy)
    front.typing(false)
    #expect(!front.conductorBusy)
  }

  /// A step let through before the field opened waits for it too.
  @Test func aStepAlreadyLetThroughWaitsForTheField() async {
    let gate = TurnGate(timing: TurnGate.Timing(poll: .milliseconds(5)))
    await gate.typingEnds()
    gate.typing(true)
    let went = Mutex(false)
    let step = Task {
      await gate.typingEnds()
      went.withLock { $0 = true }
    }
    try? await Task.sleep(for: .milliseconds(60))
    #expect(!went.withLock { $0 })
    gate.typing(false)
    await step.value
    #expect(went.withLock { $0 })
  }

  @Test func onlyTheKeysForSosiaAreForSosia() {
    let watch = ShortcutWatch()
    watch.set(HotKeyCenter.ID.stop, .escape)
    watch.set(HotKeyCenter.ID.type, .controlOptionW)
    watch.set(HotKeyCenter.ID.hold, .controlOptionH)
    watch.set(HotKeyCenter.ID.mute, .controlOptionM)
    #expect(watch.isToSosia(.controlOptionW) && watch.isToSosia(.controlOptionH))
    #expect(!watch.isToSosia(.escape) && !watch.isToSosia(.controlOptionM))
  }
}
