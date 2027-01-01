import AVFAudio
import AudioIO
import Foundation
import Synchronization
import Testing

@testable import Speaker

/// A voice that says whatever it's given as a short tone, fails on "fail" and stalls on "slow".
final class ScriptedVoice: TextToSpeech {
  struct Failed: Error {}
  let name = "Scripted"
  let said = Mutex<[String]>([])
  let cancelled = Mutex(0)

  func speak(_ text: String) -> AsyncThrowingStream<[UInt8], any Error> {
    said.withLock { $0.append(text) }
    let (stream, continuation) = AsyncThrowingStream.makeStream(of: [UInt8].self, throwing: (any Error).self)
    let task = Task {
      if text.contains("fail") {
        continuation.finish(throwing: Failed())
        return
      }
      if text.contains("slow") {
        do { try await Task.sleep(for: .seconds(30)) } catch { cancelled.withLock { $0 += 1 } }
      }
      continuation.yield(Self.tone)
      continuation.finish()
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }

  /// 100 ms of a 440 Hz tone at half volume, PCM16 at 24 kHz.
  static let tone = PCM16.bytes(
    (0..<2_400).map { Float(0.5 * sin(2 * Double.pi * 440 * Double($0) / 24_000)) })
}

@Suite struct PCM16Tests {
  @Test func roundTrips() {
    let floats: [Float] = [0, 0.5, -0.5, 1, -1, 0.25]
    let back = PCM16.floats(PCM16.bytes(floats))
    for (a, b) in zip(floats, back) { #expect(abs(a - b) < 1.0 / 16_384) }
  }

  @Test func isLittleEndianAndClamps() {
    #expect(PCM16.bytes([Float(1) / 32_768]) == [1, 0])
    #expect(PCM16.bytes([-Float(1) / 32_768]) == [0xFF, 0xFF])
    #expect(PCM16.bytes([2]) == [0xFF, 0x7F])
    #expect(PCM16.bytes([-2]) == [0x00, 0x80])
    #expect(PCM16.floats([0x00, 0x80, 7]) == [-1])
  }
}

@Suite struct PhononVoiceTests {
  @Test func aMissingModelFailsBeforeAnyAudio() async {
    let nowhere = URL.temporaryDirectory.appending(path: "no-such-phonon-\(UUID().uuidString)")
    let voice = PhononVoice(models: nowhere, voice: "Maeve")
    #expect(!PhononVoice.isInstalled(at: nowhere))
    await #expect(throws: PhononVoice.Failure.notInstalled) { try await voice.prepare() }
    await #expect(throws: PhononVoice.Failure.notInstalled) {
      for try await _ in voice.speak("Hello.") {}
    }
  }

  /// Runs where `scripts/fetch-phonon.sh` has been run. The first run compiles the model for this Mac.
  @Test(
    .enabled(if: PhononVoice.isInstalled()), .timeLimit(.minutes(5)),
    arguments: OwnVoices.all + ["Maeve"])
  func speaksWithTheInstalledModel(name: String) async throws {
    let voice = PhononVoice(voice: name)
    try await voice.prepare()
    var bytes: [UInt8] = []
    for try await piece in voice.speak("Hello there.") { bytes += piece }
    let samples = PCM16.floats(bytes)
    // A short sentence: well over a quarter of a second, with sound in it.
    #expect(samples.count > Playback.sampleRate / 4)
    let rms = (samples.map { $0 * $0 }.reduce(0, +) / Float(samples.count)).squareRoot()
    #expect(rms > 0.01)
  }

  @Test(.enabled(if: PhononVoice.isInstalled()), .timeLimit(.minutes(5)))
  func aVoiceThatIsNotThereFails() async {
    await #expect(throws: PhononVoice.Failure.noSuchVoice) { try await PhononVoice(voice: "Nobody").prepare() }
  }
}

@Suite struct OwnVoicesTests {
  @Test(arguments: OwnVoices.all)
  func goIntoTheModelFolderAndReplaceAnotherFile(name: String) throws {
    let models = URL.temporaryDirectory.appending(path: "sosia-voices-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: models) }
    let expected = try Data(contentsOf: #require(OwnVoices.file(name)))
    let target = models.appending(path: "voices/\(name).safetensors")

    try OwnVoices.install(name, into: models)
    #expect(try Data(contentsOf: target) == expected)

    try Data("old".utf8).write(to: target)
    try OwnVoices.install(name, into: models)
    #expect(try Data(contentsOf: target) == expected)
  }

  @Test func phononsOwnVoicesAreLeftAlone() throws {
    let models = URL.temporaryDirectory.appending(path: "sosia-voices-\(UUID().uuidString)")
    try OwnVoices.install("Maeve", into: models)
    #expect(!FileManager.default.fileExists(atPath: models.path))
  }
}

/// Loads when told to; counts what it says.
final class LoadingVoice: TextToSpeech {
  let name = "Loading"
  let said = Mutex(0)
  /// Yields once it is asked to load.
  let asked: AsyncStream<Void>
  private let askedSink: AsyncStream<Void>.Continuation
  private let loaded: AsyncStream<Void>
  private let loadedSink: AsyncStream<Void>.Continuation
  private let fails: Bool

  init(fails: Bool = false) {
    self.fails = fails
    (asked, askedSink) = AsyncStream.makeStream(of: Void.self)
    (loaded, loadedSink) = AsyncStream.makeStream(of: Void.self)
  }

  func load() { loadedSink.finish() }

  func prepare() async throws {
    askedSink.yield()
    for await _ in loaded {}
    if fails { throw ScriptedVoice.Failed() }
  }

  func speak(_ text: String) -> AsyncThrowingStream<[UInt8], any Error> {
    said.withLock { $0 += 1 }
    return AsyncThrowingStream { continuation in
      continuation.yield(ScriptedVoice.tone)
      continuation.finish()
    }
  }
}

/// Fails, or not, as told; counts its requests.
final class SwitchableVoice: TextToSpeech {
  let name: String
  let failAfterAudio: Bool
  let fail = Mutex(true)
  let requests = Mutex(0)

  init(name: String, failAfterAudio: Bool = false) {
    self.name = name
    self.failAfterAudio = failAfterAudio
  }

  func speak(_ text: String) -> AsyncThrowingStream<[UInt8], any Error> {
    requests.withLock { $0 += 1 }
    let failing = fail.withLock { $0 }
    return AsyncThrowingStream { continuation in
      if failing && !failAfterAudio {
        continuation.finish(throwing: ScriptedVoice.Failed())
        return
      }
      continuation.yield(Array(name.utf8))
      continuation.finish(throwing: failing ? ScriptedVoice.Failed() : nil)
    }
  }
}

/// Counts how often it is told to wake.
final class WarmedVoice: TextToSpeech {
  let name = "Warmed"
  let warmed = Mutex(0)
  let said = Mutex(0)
  let fails = Mutex(false)

  func warm() async { warmed.withLock { $0 += 1 } }

  func speak(_ text: String) -> AsyncThrowingStream<[UInt8], any Error> {
    said.withLock { $0 += 1 }
    let failing = fails.withLock { $0 }
    return AsyncThrowingStream { $0.finish(throwing: failing ? ScriptedVoice.Failed() : nil) }
  }
}

@Suite struct FallbackVoiceTests {
  private func collect(_ voice: some TextToSpeech) async throws -> String {
    var bytes: [UInt8] = []
    for try await piece in voice.speak("Hi") { bytes += piece }
    return String(decoding: bytes, as: UTF8.self)
  }

  @Test func usesThePrimaryWhileItWorks() async throws {
    let primary = SwitchableVoice(name: "primary")
    primary.fail.withLock { $0 = false }
    let voice = FallbackVoice(primary: primary, fallback: SwitchableVoice(name: "fallback"))
    #expect(try await collect(voice) == "primary")
    #expect(!voice.usingFallback)
  }

  @Test func fallsBackAndLeavesTheFailedVoiceAlone() async throws {
    let primary = SwitchableVoice(name: "primary")
    let fallback = SwitchableVoice(name: "fallback")
    fallback.fail.withLock { $0 = false }
    let voice = FallbackVoice(primary: primary, fallback: fallback)

    #expect(try await collect(voice) == "fallback")
    #expect(voice.usingFallback)
    #expect(try await collect(voice) == "fallback")
    #expect(primary.requests.withLock { $0 } == 1)
  }

  @Test func triesThePrimaryAgainAfterTheWait() async throws {
    let primary = SwitchableVoice(name: "primary")
    let fallback = SwitchableVoice(name: "fallback")
    fallback.fail.withLock { $0 = false }
    let voice = FallbackVoice(primary: primary, fallback: fallback, retryAfter: .zero)

    #expect(try await collect(voice) == "fallback")
    primary.fail.withLock { $0 = false }
    #expect(try await collect(voice) == "primary")
  }

  @Test func aFailureAfterAudioIsNotRepeated() async {
    let primary = SwitchableVoice(name: "primary", failAfterAudio: true)
    let fallback = SwitchableVoice(name: "fallback")
    fallback.fail.withLock { $0 = false }
    let voice = FallbackVoice(primary: primary, fallback: fallback)
    await #expect(throws: ScriptedVoice.Failed.self) { _ = try await collect(voice) }
    #expect(fallback.requests.withLock { $0 } == 0)
  }

  @Test func onlyTheVoiceThatWouldSpeakIsWarmed() async throws {
    let (primary, fallback) = (WarmedVoice(), WarmedVoice())
    let voice = FallbackVoice(primary: primary, fallback: fallback)
    await voice.warm()
    #expect(primary.warmed.withLock { $0 } == 1)
    primary.fails.withLock { $0 = true }
    _ = try await collect(voice)
    await voice.warm()
    #expect(primary.warmed.withLock { $0 } == 1)
    #expect(fallback.warmed.withLock { $0 } == 1)
  }

  @Test func theSettingPicksTheVoice() {
    for choice in VoiceChoice.allCases where choice != .apple { #expect(choice.make() is FallbackVoice) }
    #expect(VoiceChoice.apple.make() is AppleVoice)
    #expect(VoiceChoice(rawValue: "anything else") == nil)
  }

  @Test func preparingFallsBackWhenThePrimaryCannotLoad() async throws {
    let fallback = SwitchableVoice(name: "fallback")
    let voice = FallbackVoice(
      primary: PhononVoice(models: URL.temporaryDirectory.appending(path: "none"), voice: "Maeve"), fallback: fallback)
    try await voice.prepare()
    #expect(voice.usingFallback)
  }
}

@Suite(.timeLimit(.minutes(1))) struct SpeakQueueTests {
  /// Events until `replyQueued` for `reply`, or the stream ends.
  private func events(_ queue: SpeakQueue, until reply: Int) async -> [SpeakQueue.Event] {
    var seen: [SpeakQueue.Event] = []
    for await event in queue.events {
      seen.append(event)
      if case .replyQueued(reply, _) = event { break }
    }
    return seen
  }

  private func expectedChunks(_ text: String) -> [String] {
    var chunker = ReplyChunker()
    return (chunker.push(text) + chunker.flush()).map(Speakable.from).filter { !$0.isBlank }
  }

  @Test func speaksAReplyInOrder() async {
    let text = "Right, here is the plan for today. First we open the file. Then we check every line of it."
    let voice = ScriptedVoice()
    let playback = Playback()
    let queue = SpeakQueue(voice: voice, playback: playback)

    let reply = await queue.beginReply()
    for word in text.split(separator: " ", omittingEmptySubsequences: false) {
      await queue.text(word + " ", reply: reply)
    }
    await queue.endOfReply(reply: reply)
    let seen = await events(queue, until: reply)

    let said = voice.said.withLock { $0 }
    #expect(said.count > 1)
    #expect(said == expectedChunks(text + " "))
    #expect(seen.first == .firstAudio(reply: reply))
    guard case .replyQueued(_, let mark) = seen.last else {
      Issue.record("no replyQueued")
      return
    }
    #expect(mark == playback.queued)
    #expect(mark > 0)
  }

  @Test func theVoiceWakesInSilenceAndNotForAShownReply() async {
    let voice = WarmedVoice()
    let playback = Playback()
    let queue = SpeakQueue(voice: voice, playback: playback)
    await queue.warm()
    #expect(voice.warmed.withLock { $0 } == 1)
    await queue.speakWords(false)
    await queue.warm()
    #expect(voice.warmed.withLock { $0 } == 1)
    #expect(voice.said.withLock { $0 } == 0 && playback.queued == 0)
  }

  @Test func eachChunkReportsWhereItsAudioEnds() async {
    let voice = ScriptedVoice()
    let playback = Playback()
    let queue = SpeakQueue(voice: voice, playback: playback)
    let reply = await queue.beginReply()
    await queue.text("Right, here is the plan for today. First we open the file. Then we check it.", reply: reply)
    await queue.endOfReply(reply: reply)
    let seen = await events(queue, until: reply)

    let chunks = seen.compactMap { event -> (String, Int)? in
      if case .chunkQueued(reply, let text, let mark) = event { return (text, mark) }
      return nil
    }
    #expect(chunks.count == voice.said.withLock { $0.count })
    #expect(chunks.map(\.1) == chunks.map(\.1).sorted())
    #expect(chunks.first.map { $0.1 > 0 } == true)
    #expect(chunks.first?.0.hasPrefix("Right, here is the plan") == true)
    guard case .replyQueued(_, let mark) = seen.last else {
      Issue.record("no replyQueued")
      return
    }
    #expect(chunks.last?.1 == mark)
  }

  @Test func aCueIsPartOfTheReplyButNotItsVoice() async {
    let voice = ScriptedVoice()
    let playback = Playback()
    let queue = SpeakQueue(voice: voice, playback: playback)
    let reply = await queue.beginReply()
    await queue.cue(.done, reply: reply)
    await queue.endOfReply(reply: reply)
    let seen = await events(queue, until: reply)
    // The reply ends after the sound, so it counts as heard only once the knock has played.
    #expect(seen == [.replyQueued(reply: reply, mark: Cue.done.samples.count)])
    #expect(voice.said.withLock { $0.isEmpty })
  }

  @Test func aReplyOfSeveralMessagesHasOneFirstAudio() async {
    let voice = ScriptedVoice()
    let queue = SpeakQueue(voice: voice, playback: Playback())
    let reply = await queue.beginReply()
    await queue.text("One two three four, five six seven. ", reply: reply)
    await queue.endOfMessage(reply: reply)
    await queue.text("Another message after a tool ran.", reply: reply)
    await queue.endOfReply(reply: reply)
    let seen = await events(queue, until: reply)
    #expect(seen.filter { $0 == .firstAudio(reply: reply) }.count == 1)
    #expect(voice.said.withLock { $0.last } == "Another message after a tool ran.")
  }

  @Test func aCueIsCutLikeSpeech() async throws {
    let playback = Playback()
    let queue = SpeakQueue(voice: ScriptedVoice(), playback: playback)
    let reply = await queue.beginReply()
    await queue.cue(.done, reply: reply)
    while playback.queued < Cue.done.samples.count { try await Task.sleep(for: .milliseconds(2)) }
    #expect(playback.isPlaying)
    await queue.interrupt()
    #expect(!playback.isPlaying)
    // A cue for a reply that has ended is never played.
    await queue.cue(.done, reply: reply)
    try await Task.sleep(for: .milliseconds(20))
    #expect(playback.queued == Cue.done.samples.count)
  }

  @Test func interruptCancelsTheChunkAndSkipsTheRest() async throws {
    let voice = ScriptedVoice()
    let playback = Playback()
    let queue = SpeakQueue(voice: voice, playback: playback)
    let reply = await queue.beginReply()
    await queue.text("This is slow to say, so it waits. And this is never said. ", reply: reply)
    await queue.endOfMessage(reply: reply)
    while voice.said.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(5)) }

    await queue.interrupt()
    await queue.text("Late text for the old reply.", reply: reply)
    await queue.endOfReply(reply: reply)

    let next = await queue.beginReply()
    await queue.text("A fresh reply.", reply: next)
    await queue.endOfReply(reply: next)
    let seen = await events(queue, until: next)

    let said = voice.said.withLock { $0 }
    #expect(said.first?.contains("slow") == true)
    #expect(!said.contains { $0.contains("never") || $0.contains("Late") })
    #expect(said.last == "A fresh reply.")
    #expect(voice.cancelled.withLock { $0 } == 1)
    #expect(!seen.contains(.replyQueued(reply: reply, mark: 0)))
    #expect(seen.contains(.firstAudio(reply: next)))
  }

  @Test func aFailedChunkIsReportedAndTheReplyGoesOn() async {
    let voice = ScriptedVoice()
    let queue = SpeakQueue(voice: voice, playback: Playback())
    let reply = await queue.beginReply()
    await queue.text("This one will fail to speak.", reply: reply)
    await queue.endOfMessage(reply: reply)
    await queue.text("This one is fine.", reply: reply)
    await queue.endOfReply(reply: reply)
    let seen = await events(queue, until: reply)
    #expect(seen.first == .voiceFailed(reply: reply))
    // The failed chunk queued nothing, so the next one brings the reply's first audio.
    #expect(seen.contains(.firstAudio(reply: reply)))
    #expect(voice.said.withLock { $0.last } == "This one is fine.")
  }

  /// Says one reply of two sentences, and calls `between` once the first is made.
  private func say(_ queue: SpeakQueue, between: () async throws -> Void = {}) async throws {
    let reply = await queue.beginReply()
    await queue.text("First words.", reply: reply)
    await queue.endOfMessage(reply: reply)
    for await event in queue.events {
      if case .chunkQueued(reply, _, _) = event { break }
    }
    try await between()
    await queue.text("Last words.", reply: reply)
    await queue.endOfReply(reply: reply)
    _ = await events(queue, until: reply)
  }

  @Test func anotherVoiceTakesOverAtTheNextReply() async throws {
    let (old, new) = (ScriptedVoice(), ScriptedVoice())
    let queue = SpeakQueue(voice: old, playback: Playback())
    try await say(queue) { try await queue.change(to: new) }
    #expect(old.said.withLock { $0 } == ["First words.", "Last words."])
    #expect(new.said.withLock { $0 } == [])
    try await say(queue)
    #expect(old.said.withLock { $0.count } == 2)
    #expect(new.said.withLock { $0 } == ["First words.", "Last words."])
  }

  /// The owner asked for it aloud, so the answer is in it.
  @Test func aVoiceAskedForTakesOverInTheSameReply() async throws {
    let (old, new) = (ScriptedVoice(), ScriptedVoice())
    let queue = SpeakQueue(voice: old, playback: Playback())
    try await say(queue) { try await queue.change(to: new, atOnce: true) }
    #expect(old.said.withLock { $0 } == ["First words."])
    #expect(new.said.withLock { $0 } == ["Last words."])
  }

  @Test func theOldVoiceSpeaksWhileTheNewOneLoadsAndThenGoes() async throws {
    let new = LoadingVoice()
    var old: ScriptedVoice? = ScriptedVoice()
    weak let before = old
    let queue = SpeakQueue(voice: try #require(old), playback: Playback())
    old = nil
    let change = Task { try await queue.change(to: new) }
    for await _ in new.asked { break }
    try await say(queue)
    #expect(before?.said.withLock { $0.count } == 2)
    new.load()
    try await change.value
    try await say(queue)
    #expect(new.said.withLock { $0 } == 2)
    #expect(before == nil)
  }

  @Test func theLastVoiceChosenWinsWhicheverLoadsFirst() async throws {
    let (slow, quick) = (LoadingVoice(), ScriptedVoice())
    let queue = SpeakQueue(voice: ScriptedVoice(), playback: Playback())
    let change = Task { try await queue.change(to: slow) }
    for await _ in slow.asked { break }
    try await queue.change(to: quick)
    slow.load()
    try await change.value
    try await say(queue)
    #expect(quick.said.withLock { $0.count } == 2)
    #expect(slow.said.withLock { $0 } == 0)
  }

  @Test func aVoiceThatCantLoadStillTakesOver() async throws {
    let new = LoadingVoice(fails: true)
    let queue = SpeakQueue(voice: ScriptedVoice(), playback: Playback())
    new.load()
    await #expect(throws: ScriptedVoice.Failed.self) { try await queue.change(to: new) }
    try await say(queue)
    #expect(new.said.withLock { $0 } == 2)
  }

  /// With the real voices: `SOSIA_LIVE=1 swift test --filter realVoicesChange`.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_LIVE"] == "1" && PhononVoice.isInstalled()))
  func realVoicesChange() async throws {
    let playback = Playback(seconds: 60)
    let queue = SpeakQueue(voice: VoiceChoice.deepCalmMan.make(), playback: playback)
    try await queue.prepare()
    try await say(queue)
    let deep = playback.queued
    for choice in [VoiceChoice.maeve, .lowCalmWoman, .apple] {
      let before = playback.queued
      let time = try await ContinuousClock().measure { try await queue.change(to: choice.make()) }
      try await say(queue)
      print("\(choice.title): ready in \(time), \(playback.queued - before) samples; the first voice's were \(deep)")
      #expect(playback.queued > before)
      #expect(playback.queued - before != deep)
    }
  }

  @Test func textForAnOldReplyIsIgnored() async {
    let voice = ScriptedVoice()
    let queue = SpeakQueue(voice: voice, playback: Playback())
    let old = await queue.beginReply()
    let current = await queue.beginReply()
    await queue.text("Old words.", reply: old)
    await queue.endOfReply(reply: old)
    await queue.text("New words.", reply: current)
    await queue.endOfReply(reply: current)
    _ = await events(queue, until: current)
    #expect(voice.said.withLock { $0 } == ["New words."])
  }
}

/// Apple's synthesiser buffers, made by hand.
@Suite struct BufferConverterTests {
  private func buffer(_ samples: [Float], rate: Double, int16: Bool = false) throws -> AVAudioPCMBuffer {
    let format = try #require(
      AVAudioFormat(
        commonFormat: int16 ? .pcmFormatInt16 : .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false))
    let buffer = try #require(
      AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(1, samples.count))))
    buffer.frameLength = AVAudioFrameCount(samples.count)
    for (i, sample) in samples.enumerated() {
      if int16 {
        buffer.int16ChannelData?[0][i] = Int16(sample * 32_767)
      } else {
        buffer.floatChannelData?[0][i] = sample
      }
    }
    return buffer
  }

  @Test func floatAtPlaybackRatePassesStraightThrough() throws {
    var converter = BufferConverter()
    let samples: [Float] = [0, 0.5, -0.5, 0.25]
    #expect(try converter.take(buffer(samples, rate: 24_000)) == .audio(PCM16.bytes(samples)))
    #expect(try converter.take(buffer([], rate: 24_000)) == .end([]))
  }

  @Test func int16At22kHzComesOutAt24kHz() throws {
    var converter = BufferConverter()
    let tone = (0..<22_050).map { Float(0.5 * sin(2 * Double.pi * 300 * Double($0) / 22_050)) }
    var bytes: [UInt8] = []
    for start in stride(from: 0, to: tone.count, by: 4_096) {
      guard
        case .audio(let piece) = try converter.take(
          buffer(Array(tone[start..<min(start + 4_096, tone.count)]), rate: 22_050, int16: true))
      else {
        Issue.record("expected audio")
        return
      }
      bytes += piece
    }
    // The end flushes what the converter held back.
    guard case .end(let rest) = try converter.take(buffer([], rate: 22_050, int16: true)) else {
      Issue.record("expected the end")
      return
    }
    bytes += rest
    let samples = PCM16.floats(bytes)
    #expect(abs(samples.count - 24_000) <= 24)
    let rms = (samples.map { $0 * $0 }.reduce(0, +) / Float(samples.count)).squareRoot()
    #expect(abs(rms - Float(0.5 / 2.0.squareRoot())) < 0.02)
  }
}
