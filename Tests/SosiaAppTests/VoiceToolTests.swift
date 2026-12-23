import Brain
import Foundation
import Speaker
import Testing

@testable import SosiaApp

/// Changing Sosia's voice by asking it.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct VoiceToolTests {
  private let seen = Seen()

  private func setting(ready: Bool = true) -> VoiceSetting {
    VoiceSetting(
      .deepCalmMan,
      load: { [seen] choice, atOnce in
        seen.add("load \(choice.rawValue) \(atOnce ? "at once" : "next reply")")
        return ready
      }, saved: { [seen] choice in seen.add("save \(choice.rawValue)") })
  }

  @Test func askingChangesTheVoiceAtOnceAndSavesIt() async {
    let voice = setting()
    let rig = HostRig(answer: .confirmed, voice: voice)
    let result = await rig.call("voice", ["voice": "maeve"])
    #expect(result.firstText?.hasPrefix("ok: your voice is now Maeve") == true)
    #expect(voice.current == .maeve)
    #expect(seen.all == ["save maeve", "load maeve at once"])
    #expect(await rig.call("voice", ["voice": "robot"]).isError)
    #expect(await rig.call("voice", [:]).isError)
  }

  @Test func theVoiceInUseIsLeftAndTheOthersNamed() async {
    let rig = HostRig(answer: .confirmed, voice: setting())
    let result = await rig.call("voice", ["voice": "deepCalmMan"])
    #expect(result.firstText?.contains("lowCalmWoman, maeve, apple") == true)
    #expect(seen.all == [])
  }

  @Test func applesVoiceStandingInIsSaid() async {
    let rig = HostRig(answer: .confirmed, voice: setting(ready: false))
    #expect(await rig.call("voice", ["voice": "maeve"]).firstText?.contains("Apple's voice speaks for now") == true)
  }

  @Test func withRepliesOnScreenItSaysTheVoiceIsNotHeardYet() async {
    let rig = HostRig(answer: .confirmed, replies: ReplyModeSetting(.onScreen), voice: setting())
    #expect(await rig.call("voice", ["voice": "maeve"]).firstText?.contains("shown on screen") == true)
  }

  @Test func aTurnNeverConfirmedOrStoppedLeavesTheVoiceAlone() async {
    let voice = setting()
    let unconfirmed = HostRig(answer: .confirmed, confirmed: { false }, voice: voice)
    #expect(await unconfirmed.call("voice", ["voice": "maeve"]).firstText?.hasPrefix("superseded") == true)
    let stopped = HostRig(answer: .confirmed, voice: voice)
    stopped.host.halt()
    _ = await stopped.call("voice", ["voice": "maeve"])
    #expect(voice.current == .deepCalmMan)
    #expect(seen.all == [])
  }

  @Test func settingsChangesItFromTheNextReply() async {
    let voice = setting()
    await voice.choose(.apple)
    #expect(voice.current == .apple)
    #expect(seen.all == ["load apple next reply"])
  }

  /// A voice changed by asking shows in the open window, and isn't loaded again.
  @Test func theWindowShowsAVoiceChangedByAsking() {
    let defaults = UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)") ?? UserDefaults()
    let store = SettingsStore(defaults: defaults)
    var used: [VoiceChoice] = []
    let model = SettingsModel(
      store: store, keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), voice: { used.append($0) })
    store.settings.voice = VoiceChoice.maeve.rawValue
    model.refresh()
    #expect(model.voice == .maeve)
    #expect(used == [])
    model.voice = .deepCalmMan
    #expect(used == [.deepCalmMan])
  }
}

/// Does the model use the tool when asked in everyday words? On the owner's Claude plan: six short turns. By hand:
///   SOSIA_LIVE=1 swift test --filter VoiceToolLive
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_LIVE"] == "1"), .timeLimit(.minutes(2)))
struct VoiceToolLive {
  /// Every tool's description, and only `voice` runs: the owner's screen and apps are never touched.
  private struct OnlyVoice: ToolHost {
    let voice: VoiceSetting
    let called = Seen()
    var tools: [ToolSpec] { ToolSchemas.all }

    func call(_ call: ToolCall) async -> ToolResult {
      called.add(call.name)
      guard call.name == "voice", let choice = call.arguments["voice"]?.string.flatMap(VoiceChoice.init(rawValue:))
      else { return .error("not in this test") }
      return .text(await voice.ask(choice))
    }
  }

  @Test func askedInEverydayWords() async throws {
    let host = OnlyVoice(voice: VoiceSetting(.deepCalmMan))
    let connection = Connections.with(.claudeCode)
    let brain = try await connection.makeBrain(BrainRequest(pick: connection.standard, key: { nil }), host: host)
    func ask(_ words: String) async -> VoiceChoice {
      var reply = ""
      for await event in brain.send(TurnInput(text: words, note: TalkWords.voiceNote)) {
        if case .words(let more) = event { reply += more }
      }
      print("LIVE \(words) → \(host.voice.current.title): \(reply)")
      return host.voice.current
    }
    #expect(await ask("What voices do you have?") == .deepCalmMan)
    #expect(await ask("Can you use the woman's voice?") != .deepCalmMan)
    #expect(await ask("Use Maeve.") == .maeve)
    #expect(await ask("Change your voice.") != .maeve)
    #expect(await ask("Go back to the deep one.") == .deepCalmMan)
    #expect(await ask("What's a good voice for a podcast?") == .deepCalmMan)
    await brain.shutdown()
    #expect(host.called.all.allSatisfy { $0 == "voice" })
  }
}
