import Brain
import Foundation
import Synchronization
import Testing

@testable import SosiaApp

/// Headlines said by Sosia's own voice (plan 114): the owner hears them, and the model is never told what was said.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ReadAloudTests {
  private static let headlines = [
    "One. Otters are  back in the river.", "Two. The beavers | are pleased about it.",
  ]

  private static func reading(_ replies: ReplyModeSetting = ReplyModeSetting(), pause: Duration = .milliseconds(1))
    async -> Rig
  {
    let rig = Rig(
      gate: SteeringTests.quickGate(), replies: replies, speakerPause: pause,
      script: { input, continuation in
        guard input.text == "Read them to me" else { return }
        continuation.yield(
          .toolStarted(ToolCall(id: "1", name: "news", arguments: ["action": "read"]), summary: "Reading"))
      })
    await rig.conversation.wake()
    rig.say("Read them to me")
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Reading")) }
    return rig
  }

  private static func told(_ rig: Rig) -> String {
    (rig.brain.inputs + rig.brain.steers).map { "\($0)" }.joined(separator: "\n") + rig.lineTexts.joined()
  }

  @Test func cutOffTheModelHearsNoHeadline() async {
    let rig = await Self.reading(pause: .milliseconds(20))
    #expect(await rig.conversation.readAloud(Self.headlines))
    await rig.until("some of it heard") { rig.voice.text.contains("beavers") && rig.playback.played > 0 }
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "stop there please", ms: 1))
    rig.listen.yield(.interrupted(atMs: 0))
    rig.listen.yield(.turnEnded(atMs: 0, text: "stop there please", reason: .smartTurn))
    await rig.until("their words at the brain") { Self.told(rig).contains("stop there please") }
    #expect(!Self.told(rig).lowercased().contains("otter") && !Self.told(rig).contains("beaver"))
    #expect(Self.told(rig).contains("cut in while Sosia read headlines aloud"))
    await rig.close()
  }

  @Test func afterwardsItIsNotInTheRecapEither() async {
    let rig = await Self.reading()
    #expect(await rig.conversation.readAloud(Self.headlines))
    await rig.until("all of it heard") {
      rig.voice.text.contains("pleased") && rig.playback.played >= rig.playback.queued
    }
    _ = await rig.conversation.sleep()
    await rig.conversation.wake()
    rig.say("What did you just do")
    await rig.until("the next turn") { rig.brain.inputs.count == 2 }
    #expect(!Self.told(rig).lowercased().contains("otter") && !Self.told(rig).contains("beaver"))
    await rig.close()
  }

  @Test func withRepliesShownNothingIsRead() async {
    let rig = await Self.reading(ReplyModeSetting(.onScreen))
    #expect(await !rig.conversation.readAloud(Self.headlines))
    #expect(rig.voice.all.isEmpty)
    await rig.close()
  }
}
