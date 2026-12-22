import Foundation

/// The voices made for Sosia (plan 45, docs/research/custom-voice.md): Phonon voice files built into the app. Phonon
/// only finds voices in its model folder, which `scripts/fetch-phonon.sh` replaces whole, so each is put there before
/// the model loads.
enum OwnVoices {
  static let deepCalmMan = "DeepCalmMan"
  static let lowCalmWoman = "LowCalmWoman"
  static let all = [deepCalmMan, lowCalmWoman]

  /// The voice's file in the app, or nil if it isn't one of Sosia's own.
  static func file(_ voice: String) -> URL? {
    guard all.contains(voice) else { return nil }
    return Bundle.module.url(forResource: voice, withExtension: "safetensors", subdirectory: "Voices")
  }

  /// Puts the voice in the model folder unless the same file is already there. Phonon's own voices are left alone.
  static func install(_ voice: String, into models: URL) throws {
    guard let file = file(voice) else { return }
    let folder = models.appending(path: "voices", directoryHint: .isDirectory)
    let target = folder.appending(path: "\(voice).safetensors")
    let data = try Data(contentsOf: file)
    if (try? Data(contentsOf: target)) == data { return }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try data.write(to: target, options: .atomic)
  }
}
