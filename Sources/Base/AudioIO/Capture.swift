import AVFAudio
import os

/// The microphone side of `AudioEngine`. The input tap copies channel 0 into a ring and sets the input level; a timer
/// on its own queue drains the ring, converts to 16 kHz and publishes the frames.
final class Capture: @unchecked Sendable {
  // @unchecked Sendable: `ring` and `level` are Sendable. `resampler`, `scratch`, `pieces` and `timer` are touched only on
  // `queue` (the timer's handler, `start` and `stop` all run there), so no two threads use them at once.
  let ring: SampleRing
  private let level: Level
  private let continuation: AsyncStream<[Float]>.Continuation
  private let queue = DispatchQueue(label: "app.sosia.capture", qos: .userInteractive)
  private let resampler: Resampler
  private var scratch: [Float]
  private var timer: DispatchSourceTimer?
  private var failing = false
  /// How many pieces have come, and the biggest: said once in the log, as a big one is a wait before every word (plan 100).
  private var pieces = (count: 0, most: 0)
  private let log = Logger(subsystem: "app.sosia", category: "audio")

  init(rate: Double, level: Level, continuation: AsyncStream<[Float]>.Continuation) throws(Resampler.Failure) {
    // Two seconds at the device's rate: the timer drains it every 10 ms.
    ring = SampleRing(capacity: Int(rate) * 2)
    self.level = level
    self.continuation = continuation
    resampler = try Resampler(from: rate, to: Double(listeningSampleRate))
    scratch = [Float](repeating: 0, count: ring.capacity)
  }

  /// The tap's block, made outside any actor so it carries no isolation onto the tap's thread. It copies and measures
  /// only: no allocation, locks or logging.
  static func tapBlock(_ capture: Capture) -> AVAudioNodeTapBlock {
    { buffer, _ in
      guard let channel = buffer.floatChannelData?[0] else { return }
      let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
      capture.ring.write(samples)
      capture.level.set(Level.rms(samples))
    }
  }

  func start() {
    queue.sync {
      let timer = DispatchSource.makeTimerSource(queue: queue)
      timer.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
      timer.setEventHandler { [weak self] in self?.drain() }
      timer.resume()
      self.timer = timer
    }
  }

  func stop() {
    queue.sync {
      timer?.cancel()
      timer = nil
    }
    level.set(0)
  }

  // On `queue`, never the tap's thread: it allocates and may log.
  private func drain() {
    let n = scratch.withUnsafeMutableBufferPointer { ring.read(into: $0) }
    if n == 0 { return }
    if pieces.count < 100 {
      pieces = (pieces.count + 1, max(pieces.most, n))
      if pieces.count == 100 {
        log.notice("The microphone comes in pieces of up to \(self.pieces.most, privacy: .public) samples")
      }
    }
    do {
      let frames = try scratch.withUnsafeBufferPointer { (all) throws(Resampler.Failure) in
        try resampler.process(UnsafeBufferPointer(rebasing: all[..<n]))
      }
      failing = false
      if !frames.isEmpty { continuation.yield(frames) }
    } catch {
      // Once per run of failures, so a broken converter can't flood the log. The audio is dropped.
      if !failing { log.error("Microphone audio couldn't be converted to 16 kHz; dropping it.") }
      failing = true
    }
  }
}
