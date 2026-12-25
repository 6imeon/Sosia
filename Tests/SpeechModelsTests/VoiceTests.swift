import Foundation
import SpeechTestSupport
import Testing

@testable import SpeechModels

/// The sound the reference numbers were made from, with kaldi-native-fbank 1.23.3 and onnxruntime 1.32.0 in Python.
private let reference: [Float] = (0..<24_000).map { i in
  let t = Double(i) / 16_000
  let gate: Double = sin(2 * .pi * 3 * t) > 0 ? 1 : 0
  let low = 0.3 * sin(2 * .pi * (180 + 40 * t) * t)
  return Float(low + 0.12 * sin(2 * .pi * 1370 * t) * gate + 0.05 * sin(2 * .pi * 3110 * t))
}

@Suite struct KaldiFeaturesTests {
  @Test func theyMatchKaldis() {
    let features = reference.withUnsafeBufferPointer { KaldiFeatures.compute($0) }
    #expect(features.count == 148 * 80)
    let mels = [0, 1, 10, 40, 79]
    for (frame, want) in [
      (0, [2.2646, -0.6498, -5.5731, 0.1358, 1.0033] as [Float]), (100, [1.6641, -1.2136, 3.0411, 0.1962, 1.1388]),
    ] {
      for (mel, value) in zip(mels, want) { #expect(abs(features[frame * 80 + mel] - value) < 0.01) }
    }
  }

  @Test func lessThanAFrameHasNone() {
    #expect([Float](repeating: 0.1, count: 399).withUnsafeBufferPointer { KaldiFeatures.compute($0) }.isEmpty)
  }
}

@Suite struct VoicePrintTests {
  @Test func itNeeds256RealNumbers() {
    #expect(VoicePrint([1, 2, 3]) == nil)
    #expect(VoicePrint([Float](repeating: 0, count: 256)) == nil)
    #expect(VoicePrint([Float](repeating: .nan, count: 256)) == nil)
    #expect(VoicePrint.mean([]) == nil)
  }

  @Test func itIsSavedAsItsNumbersAndNeverSaysThem() throws {
    let voice = try #require(VoicePrint((0..<256).map(Float.init)))
    let back = try JSONDecoder().decode(VoicePrint.self, from: JSONEncoder().encode(voice))
    #expect(back.likeness(voice) > 0.9999)
    #expect("\(voice)" == "a voice")
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(VoicePrint.self, from: Data("[1,2]".utf8)) }
  }

  @Test(.enabled(if: RealModels.wanted, "set SOSIA_TEST_MODELS=1 and run scripts/fetch-fixtures.sh"))
  func theModelGivesTheReferencesVoice() throws {
    let model = try VoiceModel(store: .standard())
    let voice = try reference.withUnsafeBufferPointer { try model.print($0) }
    let want: [Float] = [0.0691, 0.0839, -0.0062, -0.0091, -0.0213, -0.036, 0.0668, 0.0434]
    for (got, want) in zip(voice.values, want) { #expect(abs(got - want) < 0.005) }
  }
}

@Suite struct SecondTryTests {
  private func hiss(_ seconds: Double, _ level: Float = 0.0003) -> [Float] {
    var random = SplitMix64(seed: 3)
    return (0..<Int(seconds * 16_000)).map { _ in Float.random(in: -level...level, using: &random) }
  }
  private func speech(_ seconds: Double) -> [Float] {
    (0..<Int(seconds * 16_000)).map { 0.1 * Float(sin(Double($0) * 0.1)) }
  }
  /// The words, and how much sound each hearing had, in tenths of a second.
  private func hear(_ sound: [Float], _ answers: [String]) -> (words: String, heard: [Int]) {
    var (left, heard) = (answers, [Int]())
    let words = sound.withUnsafeBufferPointer {
      SecondTry.words(in: $0) { audio in
        heard.append(Int((Double(audio.count) / 1_600).rounded()))
        return left.isEmpty ? "" : left.removeFirst()
      }
    }
    return (words, heard)
  }

  @Test func theQuietRoundTheWordsIsCutOff() {
    let (words, heard) = hear(hiss(1) + speech(0.5) + hiss(0.6), ["Yes."])
    #expect(words == "Yes.")
    // The half second, a tenth before it and three after: with less, a sentence broken off sounds finished.
    #expect(heard == [9])
  }

  @Test func enoughWordsAreHeardOnce() {
    #expect(hear(speech(2), ["Open my calendar for tomorrow."]).heard.count == 1)
  }

  @Test func nothingForPlainSpeechIsHeardAgainInTwoPieces() {
    let (words, heard) = hear(speech(2), ["", "Open my work", "calendar for tomorrow."])
    #expect(words == "Open my work calendar for tomorrow.")
    #expect(heard.count == 3)
    // The two pieces are the whole of it, and neither overlaps.
    #expect(abs(heard.dropFirst().reduce(0, +) - heard[0]) <= 1)
  }

  @Test func theFullerAnswerWins() {
    #expect(hear(speech(1), ["Open.", ""]).words == "Open.")
    #expect(hear(speech(1), ["", "Open it."]).words == "Open it.")
  }

  @Test func itGivesUp() {
    let (words, heard) = hear(speech(20), [])
    #expect(words == "")
    #expect(heard.count <= 11)
  }

  @Test func silenceAndScrapsAreLeftAlone() {
    #expect(hear([], []).words == "")
    #expect(hear([0.1, 0.2], ["x"]).heard == [0])
  }
}

@Suite struct VoiceReadingTests {
  /// Says every sound is the same voice, or that later ones differ.
  private final class Printer: VoicePrinter {
    var voices: [[Float]] = []
    func print(_ audio: UnsafeBufferPointer<Float>) throws -> VoicePrint {
      let next = voices.isEmpty ? [1, 0] : voices.removeFirst()
      return VoicePrint(next + [Float](repeating: 0, count: 254))!
    }
  }
  /// Anything louder than 0.05 is speech.
  private final class Detector: VoiceDetector {
    func confidence(_ window: UnsafeBufferPointer<Float>) throws -> Float { window[0] > 0.05 ? 1 : 0 }
    func reset() {}
  }
  private let speech = (0..<(16 * 16_000)).map { 0.1 * Float(sin(Double($0) * 0.1)) }

  @Test func aRoomWithNobodySpeakingIsNoSpeech() throws {
    // However steady its hiss: loudness alone can't tell.
    let speech = SpeechOnly(detector: Detector())
    try speech.hear([Float](repeating: 0.01, count: 160_000))
    #expect(speech.samples.isEmpty)
    // Whatever pieces the sound comes in.
    for start in stride(from: 0, to: 51_200, by: 700) {
      try speech.hear([Float](repeating: 0.1, count: min(700, 51_200 - start)))
    }
    #expect(speech.samples.count >= 51_200 - 512)
  }

  @Test func onlySpeechCounts() throws {
    let padded = [Float](repeating: 0, count: 80_000) + speech
    #expect(abs(VoiceReading.speech(in: padded) - 16) < 0.1)
    #expect(try VoiceReading.print(of: padded, with: Printer()) != nil)
    #expect(try VoiceReading.print(of: Array(speech[..<100_000]), with: Printer()) == nil)
  }

  @Test func aSecondVoiceIsNoticed() throws {
    let voice = try #require(VoicePrint([1] + [Float](repeating: 0, count: 255)))
    #expect(try VoiceReading.isOneVoice(speech, voice, with: Printer()))
    let printer = Printer()
    printer.voices = [[1, 0], [0, 1]]
    #expect(try !VoiceReading.isOneVoice(speech, voice, with: printer))
  }
}
