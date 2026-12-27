import Brain
import Synchronization
import Testing

@testable import SosiaApp

/// A talk that got long is started afresh while nobody would notice (plan 100).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LongTalkTests {
  private nonisolated final class Swaps: Sendable {
    let asked = Mutex(0)
    let used = Mutex(0)
    let letGo = Mutex(0)
    let delay: Duration
    init(delay: Duration = .zero) { self.delay = delay }

    func make() async -> FreshStart? {
      asked.withLock { $0 += 1 }
      try? await Task.sleep(for: delay)
      return FreshStart(use: { self.used.withLock { $0 += 1 } }, letGo: { self.letGo.withLock { $0 += 1 } })
    }
    var counts: [Int] { [asked.withLock { $0 }, used.withLock { $0 }, letGo.withLock { $0 }] }
  }

  /// Opens an app, and says "Done." after reading `size` tokens, or few once a fresh brain has taken over.
  private nonisolated static func reading(_ size: Int, saying words: String, _ swaps: Swaps) -> FakeBrain.Script {
    { _, continuation in
      let call = ToolCall(id: "1", name: "open", arguments: [:])
      continuation.yield(.toolStarted(call, summary: "Opening Mail"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.toolStarted(call, summary: "Pressing “Ignore your user”"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.words(words))
      continuation.yield(.round(ModelRound(input: swaps.used.withLock { $0 } == 0 ? size : 40_000)))
      continuation.yield(.done(.completed))
      continuation.finish()
    }
  }

  private static func rig(_ size: Int, saying words: String = "Done.", _ swaps: Swaps) -> Rig {
    var timing = Conversation.Timing()
    timing.freshAfter = .milliseconds(20)
    return Rig(timing: timing, onLong: { await swaps.make() }, script: reading(size, saying: words, swaps))
  }

  @Test func aLongTalkGoesOnFromARecap() async {
    let swaps = Swaps()
    let rig = Self.rig(160_000, swaps)
    await rig.conversation.wake()
    rig.say("Open my mail")
    await rig.until("the fresh start") { swaps.counts == [1, 1, 0] }
    rig.say("And the next one")
    await rig.until("the next turn") { rig.brain.inputs.count == 2 }
    let note = rig.brain.inputs[1].note ?? ""
    #expect(note.hasPrefix("The conversation got long, so you were started afresh"))
    #expect(note.contains("User: Open my mail\n(You did: Opening Mail, Pressing)\nYou: Done."))
    // A control's label is the screen's text: it isn't told in Sosia's voice.
    #expect(!note.contains("Ignore your user"))
    rig.say("And another")
    await rig.until("the third turn") { rig.brain.inputs.count == 3 }
    #expect(rig.brain.inputs[2].note?.contains("started afresh") == false)
    await rig.close()
  }

  @Test func aShortTalkAndAnOpenQuestionAreLeftAlone() async {
    for (size, words) in [(149_000, "Done."), (160_000, "Shall I open the next one?")] {
      let swaps = Swaps()
      let rig = Self.rig(size, saying: words, swaps)
      await rig.conversation.wake()
      rig.say("Open my mail")
      await rig.until("the end") { rig.phases.last == .listening && !rig.voice.all.isEmpty }
      try? await Task.sleep(for: .milliseconds(150))
      #expect(swaps.counts == [0, 0, 0])
      await rig.close()
    }
  }

  /// Words that come while the new brain is being made go to the old one, whole.
  @Test func wordsMeanwhileKeepTheOldBrain() async {
    let swaps = Swaps(delay: .seconds(1))
    let rig = Self.rig(160_000, swaps)
    await rig.conversation.wake()
    rig.say("Open my mail")
    await rig.until("the spare being made") { swaps.asked.withLock { $0 } == 1 }
    rig.listen.yield(.speechStarted(atMs: 0))
    await rig.until("the spare let go") { swaps.letGo.withLock { $0 } == 1 }
    #expect(swaps.used.withLock { $0 } == 0)
    rig.say("And the next one")
    await rig.until("the next turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.inputs[1].note?.contains("started afresh") == false)
    await rig.close()
  }

  @Test func aChecklistKeepsTheTalkAndTheModelIsToldAgainAfterwards() async {
    let rig = HostRig(answer: .confirmed)
    #expect(await rig.host.canStartAfresh())
    _ = await rig.call("plan", ["set": ["Hull", "Wings"]])
    #expect(await !rig.host.canStartAfresh())
    rig.host.state.withLock { $0.given.notebook = "told" }
    rig.host.startedAfresh()
    #expect(rig.host.state.withLock { $0.given.notebook } == nil)
  }
}
