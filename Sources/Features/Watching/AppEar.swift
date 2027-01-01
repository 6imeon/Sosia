import AVFoundation
import AXKit
import CoreMedia
import Foundation
import ScreenCaptureKit
import Speech
import os

/// The sound of one app, from ScreenCaptureKit, made into words by Apple's own model on this Mac (plan 119,
/// docs/research/watching-together.md). Sosia's own sound, and every other app's, is left out. Nothing is kept.
actor AppEar: AppHearing {
  private static let log = Logger(subsystem: "app.sosia", category: "watching")
  private var now: (stream: SCStream, tap: AppTap, words: AppWords)?
  /// Counts each stop, so one that comes while it begins isn't missed.
  private var stops = 0

  func listen(to app: AppInfo, fetches: @escaping @Sendable () -> Void) async throws -> AsyncStream<AppHeard> {
    await stop()
    let asked = stops
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    guard let display = content.displays.first,
      let found = content.applications.first(where: { $0.processID == app.pid })
    else { throw HearingFailure(words: "\(app.name) has no window to listen to.") }
    // After all else that can fail: from here on, what goes wrong ends them.
    let words = try await AppWords(fetches: fetches)
    let settings = SCStreamConfiguration()
    settings.capturesAudio = true
    settings.excludesCurrentProcessAudio = true
    (settings.sampleRate, settings.channelCount) = (16_000, 1)
    // There is no sound without a picture: the smallest, as seldom as can be, and nobody takes it.
    (settings.width, settings.height) = (2, 2)
    settings.minimumFrameInterval = CMTime(value: 10, timescale: 1)
    let tap = AppTap(words)
    let stream = SCStream(
      filter: SCContentFilter(display: display, including: [found], exceptingWindows: []), configuration: settings,
      delegate: tap)
    do {
      try stream.addStreamOutput(tap, type: .audio, sampleHandlerQueue: tap.queue)
      try await stream.startCapture()
    } catch {
      words.end()
      throw error
    }
    guard now == nil, stops == asked, !Task.isCancelled else {
      try? await stream.stopCapture()
      words.end()
      throw CancellationError()
    }
    now = (stream, tap, words)
    Self.log.info("listening to an app")
    return words.heard
  }

  func stop() async {
    stops += 1
    guard let old = now else { return }
    now = nil
    old.words.end()
    try? await old.stream.stopCapture()
    Self.log.info("stopped listening")
  }
}

/// Takes the sound as it comes and leaves the silence out.
///
/// Safe to share: `quiet` and `isOn` are only touched on `queue`, and the rest never changes.
private nonisolated final class AppTap: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
  let queue = DispatchQueue(label: "app.sosia.watching", qos: .utility)
  private let words: AppWords
  /// Seconds since the last sound.
  private var quiet = AppTap.pause
  private var isOn = false

  /// Quieter than this is silence.
  private static let floor: Float = 0.0005
  /// A silence this long is a pause: what follows isn't made into words until there is sound again.
  private static let pause = 3.0

  init(_ words: AppWords) { self.words = words }

  func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .audio, let buffer = Self.copy(sample) else { return }
    let length = Double(buffer.frameLength) / buffer.format.sampleRate
    if Self.isSound(buffer) {
      quiet = 0
      if !isOn {
        isOn = true
        words.sound(true)
      }
    } else {
      quiet += length
      if isOn, quiet >= Self.pause {
        isOn = false
        words.sound(false)
      }
    }
    if isOn { words.add(buffer) }
  }

  func stream(_ stream: SCStream, didStopWithError error: any Error) { words.end() }

  private static func isSound(_ buffer: AVAudioPCMBuffer) -> Bool {
    guard let samples = buffer.floatChannelData?[0] else { return false }
    return UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)).contains { abs($0) > floor }
  }

  /// Of its own, as ScreenCaptureKit takes its memory back.
  private static func copy(_ sample: CMSampleBuffer) -> AVAudioPCMBuffer? {
    guard let description = sample.formatDescription, sample.numSamples > 0 else { return nil }
    let format = AVAudioFormat(cmAudioFormatDescription: description)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sample.numSamples)) else {
      return nil
    }
    buffer.frameLength = AVAudioFrameCount(sample.numSamples)
    let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
      sample, at: 0, frameCount: Int32(sample.numSamples), into: buffer.mutableAudioBufferList)
    return status == noErr ? buffer : nil
  }
}

/// Makes sound into words with macOS's `SpeechTranscriber`.
///
/// Safe to share: `converter` is only used by `add`, which its caller calls from one queue, and the rest never changes.
nonisolated final class AppWords: @unchecked Sendable {
  let heard: AsyncStream<AppHeard>
  private let tell: AsyncStream<AppHeard>.Continuation
  private let analyzer: SpeechAnalyzer
  private let sounds: AsyncStream<AnalyzerInput>.Continuation
  private let format: AVAudioFormat
  private var converter: AVAudioConverter?
  private let reader: Task<Void, Never>

  init(fetches: () -> Void = {}) async throws {
    guard SpeechTranscriber.isAvailable, let locale = await Self.locale() else {
      throw HearingFailure(words: "This Mac can’t turn a video’s speech into words.")
    }
    let transcriber = SpeechTranscriber(
      locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults],
      attributeOptions: [.audioTimeRange])
    // Apple's own model, which macOS fetches once.
    do {
      if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
        fetches()
        try await request.downloadAndInstall()
      }
    } catch { throw HearingFailure(words: "macOS couldn’t get its speech model just now.") }
    guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
      throw HearingFailure(words: "This Mac can’t turn a video’s speech into words.")
    }
    self.format = format
    analyzer = SpeechAnalyzer(modules: [transcriber])
    let (input, sounds) = AsyncStream.makeStream(of: AnalyzerInput.self)
    self.sounds = sounds
    let (heard, tell) = AsyncStream.makeStream(of: AppHeard.self)
    (self.heard, self.tell) = (heard, tell)
    try await analyzer.start(inputSequence: input)
    reader = Task {
      do {
        for try await result in transcriber.results {
          let words = String(result.text.characters)
          if result.isFinal {
            tell.yield(.words(words, at: CMTimeRangeGetEnd(result.range).seconds))
          } else {
            tell.yield(.guess(words))
          }
        }
      } catch {}
      tell.finish()
    }
  }

  /// The owner's own language, else English: a video says nowhere which it is in.
  private static func locale() async -> Locale? {
    if let own = await SpeechTranscriber.supportedLocale(equivalentTo: .current) { return own }
    return await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-GB"))
  }

  func sound(_ isOn: Bool) {
    tell.yield(.sound(isOn))
    // What was said before a pause isn't held until after it.
    if !isOn { Task { [analyzer] in try? await analyzer.finalize(through: nil) } }
  }

  func add(_ buffer: AVAudioPCMBuffer) {
    if buffer.format == format { return _ = sounds.yield(AnalyzerInput(buffer: buffer)) }
    if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
    let room = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
    guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
    // Safe: the converter calls the block on this thread, before `convert` returns.
    nonisolated(unsafe) var given = false
    nonisolated(unsafe) let buffer = buffer
    let status = converter.convert(to: out, error: nil) { _, state in
      state.pointee = given ? .noDataNow : .haveData
      defer { given = true }
      return given ? nil : buffer
    }
    if status != .error, out.frameLength > 0 { sounds.yield(AnalyzerInput(buffer: out)) }
  }

  /// All that was given is made into words, and the stream ends. For the tests.
  func finish() async {
    sounds.finish()
    try? await analyzer.finalizeAndFinishThroughEndOfInput()
  }

  func end() {
    tell.finish()
    sounds.finish()
    reader.cancel()
    Task { [analyzer] in await analyzer.cancelAndFinishNow() }
  }
}
