/// Where Sosia hears and speaks: the Mac's microphone and speakers (`AudioEngine`), or a file for tests and the
/// scenario harness (`FileAudioIO`).
public protocol AudioIO: Sendable {
  /// What the microphone hears, 16 kHz mono Float32 in [-1, 1], in pieces as they come. One reader.
  var frames: AsyncStream<[Float]> { get }
  /// What Sosia says, 24 kHz mono.
  var playback: Playback { get }
  /// The input and output levels, for the overlay.
  var levels: VoiceLevels { get }
}

public enum AudioFailure: Error, Equatable {
  /// The input has no channels or no sample rate: no microphone, or no permission to use it.
  case noMicrophone
  case badFormat
  case unreadableFile
}

/// The listener's rate.
public let listeningSampleRate = 16_000
