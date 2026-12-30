import AVFoundation
import Foundation
import Listener
import SpeechModels
import Testing

@testable import SosiaApp

/// Any name the owner gives it, called over its own voice, through the real speech models (plan 111): SOSIA_NAMES=<folder>
/// with `<name>_<voice>-name.wav`, `<voice>-question.wav` and `bed.wav`, some of its own voice, at 16 kHz.
@Suite struct NameOverVoiceTests {
  private static func sound(_ file: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: file)
    let buffer = try #require(
      AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: try #require(buffer.floatChannelData)[0], count: Int(buffer.frameLength)))
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_NAMES"] != nil))
  func anyNameIsHeard() throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_NAMES"]))
    let models = try SpeechModelSet.load(store: ModelStore.standard())
    let bed = try Self.sound(folder.appending(path: "bed.wav"))
    let calls = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix("-name.wav") }
    var hits: [String: [Int]] = [:]
    for call in calls.sorted() {
      let parts = call.dropLast("-name.wav".count).split(separator: "_").map(String.init)
      let name = try #require(CallName(parts[0]))
      let isCalled: (String) -> Bool = { name.contains($0) || CallName.sosia.contains($0) }
      let said = try Self.sound(folder.appending(path: call))
      let question = try Self.sound(folder.appending(path: "\(parts[1])-question.wav"))
      for pause in [0.05, 0.9, 1.5] {
        let quiet = { (seconds: Double) in [Float](repeating: 0, count: Int(seconds * 16_000)) }
        var sound = quiet(2) + said + quiet(pause) + question + quiet(4)
        for i in sound.indices { sound[i] = 0.7 * sound[i] + 0.012 * bed[i % bed.count] }
        for (way, waits) in [false, true].enumerated() {
          var turns: [String] = []
          let listener = try Listener(models: models, vocabulary: Vocabulary([])) {
            if case .turnEnded(_, let text, _) = $0 { turns.append(text) }
          }
          if waits { listener.waitForName(isCalled) }
          listener.assistantSpeaking(true)
          for start in stride(from: 0, to: sound.count, by: 320) {
            try Array(sound[start..<min(start + 320, sound.count)]).withUnsafeBufferPointer { try listener.hear($0) }
            if waits, turns.contains(where: isCalled) { listener.assistantSpeaking(false) }
          }
          hits[parts[0], default: [0, 0, 0]][way] += turns.contains(where: isCalled) ? 1 : 0
          if waits, !turns.contains(where: isCalled) { print("missed", parts, pause, turns) }
        }
        hits[parts[0], default: [0, 0, 0]][2] += 1
      }
    }
    for (name, count) in hits.sorted(by: { $0.key < $1.key }) {
      print("name \(name): \(count[0]) before, \(count[1]) now, of \(count[2])")
    }
  }
}
