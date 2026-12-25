import Foundation
import SpeechModels
import SpeechTestSupport
import Testing

@testable import Listener

/// "Only my voice" with the real models and two of the Mac's own voices (plan 83).
@Suite(.enabled(if: RealModels.wanted, "set SOSIA_TEST_MODELS=1 and run scripts/fetch-fixtures.sh"), .serialized)
struct TwoVoicesTests {
  private static let reading =
    "On Thursday morning I pulled the kitchen blind up, put the kettle on and watched the rain come down. The dog next "
    + "door was already barking at the postman. I had two letters, a book about boats and a jar of honey from my cousin. "
    + "By nine the clouds had cleared, so I took the long way round, past the church and the old bridge."

  /// What a voice of the Mac's says, as 16 kHz samples.
  private static func say(_ words: String, _ voice: String) throws -> [Int16] {
    let file = FileManager.default.temporaryDirectory.appending(path: "say-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: file) }
    let say = Process()
    say.executableURL = URL(filePath: "/usr/bin/say")
    say.arguments = ["-v", voice, "-o", file.path, "--data-format=LEI16@16000", words]
    try say.run()
    say.waitUntilExit()
    let data = try Data(contentsOf: file)
    let start = try #require(data.range(of: Data("data".utf8))).upperBound + 4
    return data[start...].withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
  }

  @Test func onlyTheOwnersPartIsHeard() throws {
    try RealModels.with { models in try check(models) }
  }

  private func check(_ models: SpeechModelSet) throws {
    let speech = SpeechOnly(detector: try models.newVoiceDetector())
    try speech.hear(Self.say(Self.reading, "Daniel").map { Float($0) / 32768 })
    let owner = try #require(try VoiceReading.print(of: speech.samples, with: models.newVoicePrinter()))
    #expect(try VoiceReading.isOneVoice(speech.samples, owner, with: models.newVoicePrinter()))

    let mine = try Self.say("What is the weather like in Paris tomorrow?", "Daniel")
    let theirs = try Self.say("Did you remember to put the bins out this morning, or shall I do it again?", "Samantha")
    let call = try TestCall(models)
    call.listener.onlyVoice(owner)
    try call.hear(Fixtures.withRoomNoise(Fixtures.join(Fixtures.silence(1), theirs, Fixtures.silence(4))))
    #expect(call.ended.isEmpty)
    for scene in [[theirs, Fixtures.silence(0.3), mine], [mine, Fixtures.silence(0.3), theirs]] {
      let before = call.ended.count
      try call.hear(Fixtures.withRoomNoise(([Fixtures.silence(1)] + scene + [Fixtures.silence(4)]).flatMap { $0 }))
      #expect(call.ended.dropFirst(before).map(\.text) == ["What is the weather like in Paris tomorrow?"])
    }
  }
}
