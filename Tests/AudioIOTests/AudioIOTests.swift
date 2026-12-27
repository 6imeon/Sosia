import Foundation
import Testing

@testable import AudioIO

@Suite struct SampleRingTests {
  @Test func capacityRoundsUpToAPowerOfTwo() {
    #expect(SampleRing(capacity: 1_000).capacity == 1_024)
    #expect(SampleRing(capacity: 1_024).capacity == 1_024)
  }

  @Test func samplesComeOutInOrderAcrossTheWrap() {
    let ring = SampleRing(capacity: 8)
    var out = [Float](repeating: 0, count: 8)
    for round in 0..<5 {
      let samples = (0..<6).map { Float(round * 10 + $0) }
      #expect(samples.withUnsafeBufferPointer { ring.write($0) } == 6)
      #expect(out.withUnsafeMutableBufferPointer { ring.read(into: $0) } == 6)
      #expect(Array(out[..<6]) == samples)
    }
    #expect(ring.readPosition == 30)
  }

  @Test func aFullRingTakesOnlyWhatFits() {
    let ring = SampleRing(capacity: 4)
    #expect([Float](repeating: 1, count: 6).withUnsafeBufferPointer { ring.write($0) } == 4)
    #expect([Float](repeating: 1, count: 1).withUnsafeBufferPointer { ring.write($0) } == 0)
  }

  @Test func skipNeverPassesWhatIsWritten() {
    let ring = SampleRing(capacity: 16)
    _ = [Float](repeating: 1, count: 5).withUnsafeBufferPointer { ring.write($0) }
    ring.skip(to: 3)
    #expect(ring.readPosition == 3)
    ring.skip(to: 99)
    #expect(ring.readPosition == 5)
    ring.skip(to: 1)
    #expect(ring.readPosition == 5)
  }
}

@Suite struct ResamplerTests {
  private func sine(_ frequency: Double, rate: Double, seconds: Double) -> [Float] {
    (0..<Int(rate * seconds)).map { Float(0.5 * sin(2 * .pi * frequency * Double($0) / rate)) }
  }

  // Upward zero crossings per second: the frequency, for a clean sine.
  private func frequency(_ samples: ArraySlice<Float>, rate: Double) -> Double {
    var crossings = 0
    var i = samples.startIndex + 1
    while i < samples.endIndex {
      if samples[i - 1] < 0 && samples[i] >= 0 { crossings += 1 }
      i += 1
    }
    return Double(crossings) / (Double(samples.count) / rate)
  }

  @Test func fortyEightKilohertzBecomesSixteenWithTheSamePitch() throws {
    let resampler = try Resampler(from: 48_000, to: 16_000)
    let input = sine(440, rate: 48_000, seconds: 1)

    // In pieces, as a tap gives them.
    var output: [Float] = []
    var at = 0
    while at < input.count {
      let end = min(at + 1_024, input.count)
      output += try resampler.process(Array(input[at..<end]))
      at = end
    }
    output += try resampler.finish()

    #expect(abs(output.count - 16_000) <= 32)
    #expect(abs(frequency(output[1_000..<15_000], rate: 16_000) - 440) < 3)
  }

  @Test func appleVoiceRateBecomesPlaybackRate() throws {
    let resampler = try Resampler(from: 22_050, to: 24_000)
    let output = try resampler.process(sine(300, rate: 22_050, seconds: 0.5)) + resampler.finish()

    #expect(abs(output.count - 12_000) <= 32)
    #expect(abs(frequency(output[500..<11_500], rate: 24_000) - 300) < 3)
  }
}

@Suite struct PlaybackTests {
  private static let block = 240  // 10 ms at 24 kHz
  private static let fadeFrames = Int(Double(Playback.sampleRate) * (Playback.fade / .seconds(1)))

  private func render(_ playback: Playback, _ count: Int) -> [Float] {
    var out = [Float](repeating: 9, count: count)
    out.withUnsafeMutableBufferPointer { playback.render(into: $0) }
    return out
  }

  private func render(_ playback: Playback, blocks: Int) -> [Float] {
    (0..<blocks).flatMap { _ in render(playback, Self.block) }
  }

  @Test func queuedAudioPlaysInOrderThenSilence() async throws {
    let playback = Playback(seconds: 1)
    let first = (0..<300).map { Float($0) / 1_000 }
    let second = (300..<400).map { Float($0) / 1_000 }

    await playback.play(first)
    let mark = try #require(await playback.play(second))
    let out = render(playback, 500)

    #expect(mark == 400)
    #expect(Array(out[..<400]) == first + second)
    #expect(out[400...].allSatisfy { $0 == 0 })
    #expect(!playback.isPlaying)
  }

  @Test func anInterruptFadesLinearlyOver150msThenDropsTheRest() async {
    let playback = Playback(seconds: 2)
    await playback.play([Float](repeating: 1, count: Playback.sampleRate))  // a second of full scale
    _ = render(playback, blocks: 10)

    playback.interrupt()
    // As in Spark's player, it stops "playing" at once; only the sound takes the fade.
    #expect(!playback.isPlaying)
    let out = render(playback, blocks: 20)

    // Gain falls by 1/3600 each sample, from 1 to 0 over exactly 150 ms, then silence.
    #expect(Self.fadeFrames == 3_600)
    #expect(out[0] == 1)
    #expect(abs(out[Self.fadeFrames / 2] - 0.5) < 0.001)
    #expect(out[Self.fadeFrames - 1] > 0)
    #expect(out[Self.fadeFrames...].allSatisfy { $0 == 0 })
    #expect(zip(out.dropFirst(), out).allSatisfy { $0 <= $1 })
    #expect(!playback.isPlaying)
  }

  @Test func audioQueuedAfterAnInterruptPlaysAtFullVolumeOnceTheFadeEnds() async {
    let playback = Playback(seconds: 2)
    await playback.play([Float](repeating: 1, count: Playback.sampleRate))
    playback.interrupt()
    await playback.play([Float](repeating: 0.5, count: 480))

    let out = render(playback, blocks: 20)

    #expect(abs(out[Self.fadeFrames - 1] - 1 / Float(Self.fadeFrames)) < 0.0001)
    #expect(Array(out[Self.fadeFrames..<(Self.fadeFrames + 480)]) == [Float](repeating: 0.5, count: 480))
    #expect(out[(Self.fadeFrames + 480)...].allSatisfy { $0 == 0 })
  }

  @Test func aShortQueueFadesOnlyWhatIsLeft() async {
    let playback = Playback(seconds: 1)
    await playback.play([Float](repeating: 1, count: 100))
    playback.interrupt()

    let out = render(playback, blocks: 2)

    #expect(out[0] == 1)
    #expect(out[99] < 1)
    #expect(out[100...].allSatisfy { $0 == 0 })
  }

  @Test func anInterruptWithNothingQueuedChangesNothing() async {
    let playback = Playback(seconds: 1)
    playback.interrupt()
    await playback.play([Float](repeating: 0.25, count: 240))

    #expect(render(playback, 240) == [Float](repeating: 0.25, count: 240))
  }

  @Test func aSecondInterruptDuringAFadeNeverRaisesTheGain() async {
    let playback = Playback(seconds: 2)
    await playback.play([Float](repeating: 1, count: Playback.sampleRate))
    playback.interrupt()
    let before = render(playback, 1_800)
    await playback.play([Float](repeating: 1, count: Playback.sampleRate))
    playback.interrupt()
    let after = render(playback, 4_800)

    let all = before + after
    #expect(zip(all.dropFirst(), all).allSatisfy { $0 <= $1 })
    #expect(after.suffix(1_000).allSatisfy { $0 == 0 })
  }

  @Test func anInterruptStopsAPlayStillWaitingForRoom() async {
    let playback = Playback(seconds: 1)  // 32,768 samples after rounding
    let waiting = Task { await playback.play([Float](repeating: 1, count: 50_000)) }
    try? await Task.sleep(for: .milliseconds(50))

    playback.interrupt()
    let end = await waiting.value

    #expect(end == nil)
    #expect(playback.queued == playback.ring.capacity)
    #expect(!playback.isPlaying)
  }

  @Test func anInterruptReleasesWaitingMarksAtOnce() async throws {
    let playback = Playback(seconds: 2)
    let mark = try #require(await playback.play([Float](repeating: 1, count: Playback.sampleRate)))
    playback.interrupt()
    await playback.waitUntilPlayed(mark)  // returns without any rendering
    #expect(playback.played == 0)
  }

  @Test func waitUntilPlayedReturnsOncePlaybackPassesTheMark() async throws {
    let playback = Playback(seconds: 1)
    let mark = try #require(await playback.play([Float](repeating: 1, count: 480)))
    let waiter = Task { await playback.waitUntilPlayed(mark) }

    _ = render(playback, 240)
    try? await Task.sleep(for: .milliseconds(30))
    #expect(playback.isPlaying)
    _ = render(playback, 240)
    await waiter.value

    #expect(!playback.isPlaying)
  }

  @Test func theLevelIsWhatIsPlaying() async {
    let playback = Playback(seconds: 1)
    await playback.play([Float](repeating: 0.5, count: 240))

    _ = render(playback, 240)
    #expect(abs(playback.level.value - 0.5) < 0.0001)
    _ = render(playback, 240)
    #expect(playback.level.value == 0)
  }
}

@Suite struct FileAudioIOTests {
  @Test func aFileIsHeardAt16kHzInListenerFramesWhilePlaybackIsRecorded() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "sosia-fileio-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    // A second of tone, recorded through one FileAudioIO as a 24 kHz WAV, then heard through another.
    let tone = (0..<24_000).map { Float(0.3 * sin(2 * .pi * 500 * Double($0) / 24_000)) }
    let writer = FileAudioIO(playback: Playback(seconds: 1))
    await writer.playback.play(tone)
    await writer.run(samples: [], tail: .milliseconds(1_024))
    try writer.writeRecording(to: url)

    let io = FileAudioIO()
    await io.playback.play([Float](repeating: 0.1, count: 2_400))
    let reader = Task {
      var count = 0
      var sizes = Set<Int>()
      for await frame in io.frames {
        count += frame.count
        sizes.insert(frame.count)
      }
      return (count, sizes)
    }
    try await io.run(file: url, tail: .milliseconds(320))
    let (count, sizes) = await reader.value

    // 32 blocks of 768 at 24 kHz written, read back at 16 kHz.
    #expect(abs(count - 32 * 768 * 2 / 3) <= 32)
    #expect(sizes.max() == FileAudioIO.frameSamples)
    #expect(io.recorded.prefix(2_400).allSatisfy { $0 == Float(0.1) })
    #expect(!io.playback.isPlaying)
  }
}

@Suite(.timeLimit(.minutes(1))) struct CaptureTests {
  /// Opens the real microphone for two seconds, four times, so only when asked. It counts pieces, and keeps no sound.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_TEST_MICROPHONE"] == "1"))
  func aConversationHearsInSmallPieces() async throws {
    // Falling asleep and waking swap the engines, and one kept alive leaves the next deaf.
    for mode in [AudioEngine.Mode.talk, .listen, .talk, .listen] {
      let engine = AudioEngine(mode: mode)
      try await engine.start()
      let counter = Task {
        var sizes: [Int] = []
        for await frame in engine.frames { sizes.append(frame.count) }
        return sizes
      }
      try await Task.sleep(for: .seconds(2))
      await engine.stop()
      let sizes = await counter.value.sorted()
      print(
        "\(mode): \(sizes.count) pieces, middle \(sizes.isEmpty ? 0 : sizes[sizes.count / 2]), most \(sizes.last ?? 0) samples at 16 kHz"
      )
      #expect(sizes.reduce(0, +) > 16_000)
      if mode == .talk, !sizes.isEmpty { #expect(sizes[sizes.count / 2] <= 400) }
    }
  }

  /// The size of the pieces changes when the sound comes, not the sound (plan 100).
  @Test func smallPiecesGiveTheSameSound() throws {
    let tone = (0..<48_000).map { Float(0.5 * sin(2 * Double.pi * 440 * Double($0) / 48_000)) }
    func heard(in size: Int) throws -> [Float] {
      let resampler = try Resampler(from: 48_000, to: 16_000)
      return try stride(from: 0, to: tone.count, by: size).flatMap {
        try resampler.process(Array(tone[$0..<min($0 + size, tone.count)]))
      } + resampler.finish()
    }
    let (small, big) = (try heard(in: 512), try heard(in: 4_800))
    #expect(small.count == big.count)
    #expect(zip(small, big).allSatisfy { abs($0 - $1) < 0.000_1 })
  }

  @Test func whatTheTapWritesComesOutAt16kHz() async throws {
    let (frames, continuation) = AsyncStream.makeStream(of: [Float].self)
    let capture = try Capture(rate: 48_000, level: Level(), continuation: continuation)
    // Half a second of a 440 Hz tone, written as the tap would, in 1,024-sample buffers.
    let tone = (0..<24_000).map { Float(0.5 * sin(2 * Double.pi * 440 * Double($0) / 48_000)) }
    capture.start()
    for start in stride(from: 0, to: tone.count, by: 1_024) {
      tone[start..<min(start + 1_024, tone.count)].withUnsafeBufferPointer { _ = capture.ring.write($0) }
      try await Task.sleep(for: .milliseconds(2))
    }

    var received: [Float] = []
    for await frame in frames {
      received += frame
      // The converter holds back a few samples until more come; nearly all of 8,000 is enough.
      if received.count >= 7_900 { break }
    }
    capture.stop()
    #expect(received.count <= 8_000)
    let rms = (received.map { $0 * $0 }.reduce(0, +) / Float(received.count)).squareRoot()
    #expect(abs(rms - Float(0.5 / 2.0.squareRoot())) < 0.05)
  }
}
