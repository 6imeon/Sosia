import SpeechModels

/// Asks the voice detector only when its answer can matter (plan 123; not in Spark). A window counts as speech only when it is
/// loud enough too, so in a quiet room the answer changes nothing. The windows passed over are kept, and the detector hears
/// them in order before the next one that matters: it carries what it heard from window to window, so its answers there are
/// the same to the last bit. At most 5 s of them wait, as the detector is reset that often: about 14 ms of work, once, as somebody
/// begins to speak.
final class QuietWindows {
  private let detector: any VoiceDetector
  private var waiting: [Float] = []

  init(_ detector: any VoiceDetector) { self.detector = detector }

  func passOver(_ window: UnsafeBufferPointer<Float>) { waiting.append(contentsOf: window) }

  func confidence(_ window: UnsafeBufferPointer<Float>) throws -> Float {
    // Let go even if one of them fails: the listener drops the turn then, and goes on from here.
    defer { waiting.removeAll(keepingCapacity: true) }
    try waiting.withUnsafeBufferPointer { all in
      for start in stride(from: 0, to: all.count, by: window.count) {
        _ = try detector.confidence(UnsafeBufferPointer(rebasing: all[start..<(start + window.count)]))
      }
    }
    return try detector.confidence(window)
  }

  func reset() {
    waiting.removeAll(keepingCapacity: true)
    detector.reset()
  }
}
