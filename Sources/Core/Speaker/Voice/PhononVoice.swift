import Foundation
import PhononTTS
import Synchronization

/// Gradium's Phonon 31m, run inside Sosia on the Neural Engine through Gradium's `ptts` Swift package
/// (docs/research/speaking-and-audio.md §4). No server and no container: the Core ML model is fetched once, by Sosia
/// (plan 78) or `scripts/fetch-phonon.sh`, and speech stays on the Mac.
public final class PhononVoice: TextToSpeech {
  public enum Failure: Error, Equatable {
    /// The model folder isn't there: run `scripts/fetch-phonon.sh`.
    case notInstalled
    /// The model folder has no voice of that name. Phonon would speak with another without saying so.
    case noSuchVoice
  }

  /// Where `scripts/fetch-phonon.sh` puts the model. Writable, as Core ML compiles the models beside themselves.
  public static var defaultModels: URL {
    URL.applicationSupportDirectory.appending(path: "Sosia/Models/phonon-31m-en-coreml", directoryHint: .isDirectory)
  }

  public static func isInstalled(at models: URL = defaultModels) -> Bool {
    FileManager.default.fileExists(atPath: models.appending(path: "bundle.json").path)
  }

  public let name: String
  public let models: URL
  /// The name of a file in the model folder's `voices/`.
  public let voice: String
  private let loader: Loader
  /// When it last finished making speech.
  private let lastSpoke = Mutex<ContinuousClock.Instant?>(nil)

  public init(models: URL = defaultModels, voice: String) {
    self.models = models
    self.voice = voice
    name = "Phonon (\(voice))"
    loader = Loader(models: models, voice: voice)
  }

  /// Loads the model: about a second, or longer the first time, while Core ML compiles it for this Mac.
  public func prepare() async throws {
    _ = try await loader.phonon()
  }

  /// After some seconds of quiet the first piece takes about 44 ms, not 14 (plan 123). One piece made, and thrown away, has it
  /// quick again.
  public func warm() async {
    guard lastSpoke.withLock({ $0.map { .now - $0 > Self.staysWarm } ?? true }) else { return }
    do { for try await _ in speak("Yes.") { break } } catch {}
  }

  /// Still quick after 2 s, and slow after 10.
  private static let staysWarm: Duration = .seconds(3)

  public func speak(_ text: String) -> AsyncThrowingStream<[UInt8], any Error> {
    let (stream, continuation) = AsyncThrowingStream.makeStream(of: [UInt8].self, throwing: (any Error).self)
    let task = Task { [loader] in
      do {
        let phonon = try await loader.phonon()
        let small = SmallLetters.respell(FileNames.respell(Heteronyms.respell(text)))
        let said = LoneLetters.respell(Pronunciations.respell(OpeningName.respell(small)))
        // Cancelling this task stops generation at the next 80 ms chunk.
        defer { lastSpoke.withLock { $0 = .now } }
        _ = try await phonon.speak(said) { samples in continuation.yield(PCM16.bytes(samples)) }
        try Task.checkCancellation()
        continuation.finish()
      } catch {
        continuation.finish(throwing: error)
      }
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }

  /// Loads the model once, however many ask at the same time; a failed load is tried again next time.
  private actor Loader {
    let models: URL
    let voice: String
    private var loading: Task<Phonon, any Error>?

    init(models: URL, voice: String) {
      self.models = models
      self.voice = voice
    }

    func phonon() async throws -> Phonon {
      let task = loading ?? Task { [models, voice] in try await Self.load(models, voice) }
      loading = task
      do {
        return try await task.value
      } catch {
        loading = nil
        throw error
      }
    }

    private static func load(_ models: URL, _ voice: String) async throws -> Phonon {
      guard PhononVoice.isInstalled(at: models) else { throw Failure.notInstalled }
      // Before loading: Phonon lists the folder's voices once, as it loads, and a load takes about a second.
      try OwnVoices.install(voice, into: models)
      guard FileManager.default.fileExists(atPath: models.appending(path: "voices/\(voice).safetensors").path) else {
        throw Failure.noSuchVoice
      }
      // English normalisation, as Spark's server used; `Speakable` has already written most of it out.
      let phonon = try await Phonon.load(models: models, language: .english)
      if phonon.voice != voice { try await phonon.setVoice(voice) }
      return phonon
    }
  }
}
