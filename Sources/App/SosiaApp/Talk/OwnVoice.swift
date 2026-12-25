import Foundation
import Observation
import SpeechModels

/// The owner's voice, for "Only my voice" (plan 83): one file on this Mac with 256 numbers for each time they read the
/// passage. Never the reading itself, and never logged or sent.
nonisolated struct VoiceFile: Sendable {
  struct Reading: Codable, Equatable, Sendable {
    let day: Date
    let voice: VoicePrint
  }

  let url: URL

  static let standard = VoiceFile(url: URL.applicationSupportDirectory.appending(path: "Sosia/My voice.json"))

  /// None without a file. Throws with one that can't be read.
  func readings() throws -> [Reading] {
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    return try JSONDecoder().decode([Reading].self, from: Data(contentsOf: url))
  }

  /// Only the owner's account may read it.
  func save(_ readings: [Reading]) throws {
    let files = FileManager.default
    try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(readings).write(to: url, options: .atomic)
    try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }

  func delete() throws {
    guard FileManager.default.fileExists(atPath: url.path) else { return }
    try FileManager.default.removeItem(at: url)
  }
}

/// Learns the owner's voice from a passage they read out, and says which voice the listener goes by (plan 83). The
/// settings window shows it.
@Observable
final class OwnVoice {
  nonisolated enum Problem: Error, Equatable {
    case microphone, tooQuiet, severalVoices, someoneElse, failed
    /// What was kept of the voice can't be read.
    case lost

    var words: String {
      switch self {
      case .microphone: "The microphone isn’t on. Check that Sosia is allowed to use it."
      case .tooQuiet: "I couldn’t hear enough. Come closer to the microphone and try again."
      case .severalVoices: "I heard more than one voice. Try again somewhere quieter."
      case .someoneElse: "That didn’t sound like the voice I know. To start again with a new one, forget it first."
      case .failed: "That didn’t work. Please try again."
      case .lost: "I can’t read what I kept of your voice, so I hear everyone. Please read to me again."
      }
    }
  }

  /// Gives what the microphone hears until it is stopped; false when it can't be turned on.
  typealias Record = (_ take: @escaping @Sendable ([Float]) -> Void) async -> Bool

  /// Read once more on another day, the voice is surer; more than this many readings add little.
  static let mostReadings = 4
  /// The speech wanted from each reading, in seconds, and the longest wait for it.
  nonisolated static let wanted = 20.0
  nonisolated static let longest = 90.0

  private(set) var readings: [VoiceFile.Reading]
  private(set) var isOn: Bool
  private(set) var isReading = false
  /// How much of the reading is in, from 0 to 1.
  private(set) var progress = 0.0
  private(set) var problem: Problem?

  @ObservationIgnored private let file: VoiceFile
  @ObservationIgnored private let save: (Bool) -> Void
  @ObservationIgnored private let use: (VoicePrint?) -> Void
  @ObservationIgnored private let record: Record
  @ObservationIgnored private let stopRecording: () async -> Void
  @ObservationIgnored private let detector: @Sendable () throws -> any VoiceDetector
  @ObservationIgnored private let printer: @Sendable () throws -> any VoicePrinter
  @ObservationIgnored private var task: Task<Void, Never>?

  init(
    isOn: Bool, file: VoiceFile = .standard, save: @escaping (Bool) -> Void = { _ in },
    use: @escaping (VoicePrint?) -> Void = { _ in }, record: @escaping Record = { _ in false },
    stopRecording: @escaping () async -> Void = {},
    detector: @escaping @Sendable () throws -> any VoiceDetector = {
      try SpeechOnly.detector(store: .standard())
    },
    printer: @escaping @Sendable () throws -> any VoicePrinter = { try VoiceModel(store: .standard()) }
  ) {
    (self.isOn, self.file, self.save, self.use) = (isOn, file, save, use)
    (self.record, self.stopRecording, self.detector, self.printer) = (record, stopRecording, detector, printer)
    do { readings = try file.readings() } catch {
      (readings, problem) = ([], .lost)
    }
  }

  /// The voice the listener goes by: none while this is off or nothing has been read.
  var voice: VoicePrint? { isOn ? VoicePrint.mean(readings.map(\.voice)) : nil }

  /// Read on one day only, and not today: a voice sounds different on another day, so once more would help.
  var wantsAnother: Bool {
    guard let first = readings.first?.day, !Calendar.current.isDateInToday(first) else { return false }
    return readings.allSatisfy { Calendar.current.isDate($0.day, inSameDayAs: first) }
  }

  func turn(_ on: Bool) {
    guard on != isOn else { return }
    isOn = on
    if !on { cancel() }
    save(on)
    use(voice)
  }

  /// Everything known of the voice goes, at once.
  func forget() {
    cancel()
    do { try file.delete() } catch {
      problem = .failed
      return
    }
    readings = []
    problem = nil
    use(voice)
  }

  func read() {
    guard !isReading else { return }
    (isReading, progress, problem) = (true, 0, nil)
    task = Task { [weak self] in
      let result = await self?.listen()
      guard let self, !Task.isCancelled, let result else { return }
      switch result {
      case .success(let voice): keep(voice)
      case .failure(let why): problem = why
      }
      isReading = false
    }
  }

  func cancel() {
    guard isReading else { return }
    task?.cancel()
    isReading = false
    let stopRecording = stopRecording
    Task { await stopRecording() }
  }

  private func keep(_ voice: VoicePrint) {
    var all = readings + [VoiceFile.Reading(day: .now, voice: voice)]
    all.removeFirst(max(0, all.count - Self.mostReadings))
    do { try file.save(all) } catch {
      problem = .failed
      return
    }
    readings = all
    use(self.voice)
  }

  /// Records until there is enough speech. The sound is only ever in memory, and goes when this returns.
  private func listen() async -> Result<VoicePrint, Problem>? {
    let (frames, sink) = AsyncStream.makeStream(of: [Float].self)
    guard await record({ sink.yield($0) }) else { return .failure(.microphone) }
    // No sound at all, say from a microphone that has gone, must not leave this waiting.
    let limit = Task {
      try? await Task.sleep(for: .seconds(Self.longest))
      sink.finish()
    }
    // Away from the main thread: the models take a moment to load.
    let gathering = Task.detached { [detector] in
      try await Self.speech(in: frames, detector) { part in await self.report(part) }
    }
    let speech = await withTaskCancellationHandler {
      await gathering.result
    } onCancel: {
      sink.finish()
    }
    limit.cancel()
    guard !Task.isCancelled else { return nil }
    await stopRecording()
    guard case .success(let speech) = speech else { return .failure(.failed) }
    let known = VoicePrint.mean(readings.map(\.voice))
    return await Task.detached { [printer] in Self.learn(speech, known: known, printer) }.value
  }

  private func report(_ part: Double) { if isReading { progress = part } }

  /// The speech in what the microphone gives, until there is enough or it has gone on too long.
  nonisolated private static func speech(
    in frames: AsyncStream<[Float]>, _ detector: @Sendable () throws -> any VoiceDetector,
    progress: @Sendable (Double) async -> Void
  ) async throws -> [Float] {
    let speech = SpeechOnly(detector: try detector())
    var (heard, looked) = (0, 0)
    for await frame in frames {
      try speech.hear(frame)
      heard += frame.count
      guard heard - looked >= 8_000 else { continue }
      looked = heard
      let seconds = VoiceReading.speech(in: speech.samples)
      await progress(min(seconds / wanted, 1))
      if seconds >= wanted || Double(heard) >= longest * 16_000 { break }
    }
    return speech.samples
  }

  /// Another reading of the same voice is at least this like the ones before: of 66 people, none was below 0.63, and the
  /// most alike two of them were was 0.51 (only-my-voice.md §5.7).
  nonisolated private static let sameVoice: Float = 0.45

  nonisolated private static func learn(
    _ sound: [Float], known: VoicePrint?, _ printer: @Sendable () throws -> any VoicePrinter
  ) -> Result<VoicePrint, Problem> {
    do {
      let model = try printer()
      guard let voice = try VoiceReading.print(of: sound, with: model) else { return .failure(.tooQuiet) }
      guard try VoiceReading.isOneVoice(sound, voice, with: model) else { return .failure(.severalVoices) }
      if let known, known.likeness(voice) < sameVoice { return .failure(.someoneElse) }
      return .success(voice)
    } catch { return .failure(.failed) }
  }

  /// What the owner reads: everyday words with the sounds of English spread through them.
  static let passage =
    "On Thursday morning I pulled the kitchen blind up, put the kettle on and watched the rain come down. The dog next "
    + "door was already barking at the postman. I had two letters, a book about boats and a jar of honey from my cousin. "
    + "By nine the clouds had cleared, so I took the long way round, past the church and the old bridge, and bought "
    + "fresh bread while it was still warm. Nothing much happened, and it was a very good day."
}
