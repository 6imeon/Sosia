import Foundation
import Listener
import SpeechModels

/// Scenes of an owner and somebody else through the real Listener, in the pieces the microphone gives, faster than life
/// (plan 83). The folder holds `<number>_<owner>_<kind>.wav` with a .txt of the owner's words (empty when only somebody
/// else speaks), and `readings/<owner>-<n>.wav`, what the owner read out. Each scene prints one line, for a script to add
/// up: kind, words, wrong words and turns without and with the filter, near misses, the last turn's end in ms for each,
/// the slowest 20 ms piece in ms for each, the scene's name, its words and what was heard.
enum VoiceBench {
  struct Heard {
    var turns: [String] = []
    var ended: Int64 = 0
    var near = 0
    var slowest = 0.0
  }

  /// Only the parts of a reading in which somebody speaks, as the app keeps them.
  private static func speech(_ file: URL, _ models: SpeechModelSet) throws -> [Float] {
    let speech = SpeechOnly(detector: try models.newVoiceDetector())
    try speech.hear(resample(file))
    return speech.samples
  }

  /// How like the whole each 4 s of a reading is, for one voice, for two taking turns and for two at once.
  static func readings(folder: URL) throws {
    let models = try SpeechModelSet.load(store: ModelStore.standard())
    let printer = try models.newVoicePrinter()
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "wav" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    let all = try files.map { (name: $0.lastPathComponent, sound: try speech($0, models)) }
    func show(_ kind: String, _ name: String, _ sound: [Float]) throws {
      guard let voice = try VoiceReading.print(of: sound, with: printer) else { return print(kind, name, "too short") }
      let least = try VoiceReading.pieces(sound, voice, with: printer).min() ?? 0
      print(kind, name, String(format: "%.3f", least))
    }
    for (i, one) in all.enumerated() {
      let other = all[(i + all.count / 2) % all.count]
      try show("one", one.name, one.sound)
      let names = "\(one.name)+\(other.name)"
      try show("turns", names, Array(one.sound.prefix(160_000) + other.sound.prefix(160_000)))
      try show("some", names, Array(one.sound.prefix(240_000) + other.sound.prefix(64_000)))
      try show("both", names, zip(one.sound, other.sound).map { $0 + 0.5 * $1 })
    }
  }

  static func run(folder: URL, part: Int, parts: Int) throws {
    let models = try SpeechModelSet.load(store: ModelStore.standard())
    let printer = try models.newVoicePrinter()
    var voices: [String: VoicePrint] = [:]
    let readings = folder.appendingPathComponent("readings")
    for file in try FileManager.default.contentsOfDirectory(at: readings, includingPropertiesForKeys: nil).sorted(by: {
      $0.lastPathComponent < $1.lastPathComponent
    }) where file.pathExtension == "wav" {
      let owner = String(file.deletingPathExtension().lastPathComponent.split(separator: "-")[0])
      let samples = try speech(file, models)
      guard let reading = try VoiceReading.print(of: samples, with: printer) else { continue }
      voices[owner] = VoicePrint.mean([voices[owner], reading].compactMap { $0 })
    }
    let scenes = try load(folder: folder)
    for (index, scene) in scenes.enumerated() where index % parts == part {
      let name = scene.name.split(separator: "_").map(String.init)
      guard name.count == 3, let voice = voices[name[1]] else { continue }
      let all = try play(scene.samples, models, nil)
      let mine = try play(scene.samples, models, voice)
      let a = wordErrors(reference: scene.reference, hypothesis: all.turns.joined(separator: " "))
      let b = wordErrors(reference: scene.reference, hypothesis: mine.turns.joined(separator: " "))
      print(
        [
          name[2], "\(a.words)", "\(a.errors)", "\(b.errors)", "\(all.turns.count)", "\(mine.turns.count)",
          "\(mine.near)", "\(all.ended)", "\(mine.ended)", String(Int(all.slowest)), String(Int(mine.slowest)),
          scene.name, scene.reference, mine.turns.joined(separator: " | "),
        ].joined(separator: "\t"))
    }
  }

  private static func play(_ samples: [Float], _ models: SpeechModelSet, _ voice: VoicePrint?) throws -> Heard {
    var heard = Heard()
    let listener = try Listener(models: models, vocabulary: Vocabulary([])) { event in
      switch event {
      case .turnEnded(let at, let text, _):
        heard.turns.append(text)
        heard.ended = at
      case .someoneElse(_, _, let near): if near { heard.near += 1 }
      default: break
      }
    }
    listener.onlyVoice(voice)
    // A quiet room before and after: a second to settle, and long enough for the last turn to end.
    var random = SystemRandomNumberGenerator()
    let quiet = { (seconds: Double) in
      (0..<Int(seconds * 16_000)).map { _ in Float.random(in: -0.0005...0.0005, using: &random) }
    }
    let sound = quiet(1) + samples + quiet(4)
    for start in stride(from: 0, to: sound.count, by: 320) {
      let began = ContinuousClock.now
      try Array(sound[start..<min(start + 320, sound.count)]).withUnsafeBufferPointer { try listener.hear($0) }
      heard.slowest = max(heard.slowest, ms(since: began))
    }
    return heard
  }
}
