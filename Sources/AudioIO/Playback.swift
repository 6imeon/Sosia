import Synchronization

// The behaviour of Spark's browser player: frontend/src/lib/voice/play.ts (docs/research/speaking-and-audio.md §3).

/// What Sosia says, queued back to back at 24 kHz mono and read through `render(into:)`. Sosia's voice plays without
/// gaps, says when it is playing, can wait until what was queued has played, and stops with a 150 ms fade when
/// interrupted. As in `play.ts`, an interrupt stops "playing" and releases waiting marks at once; only the sound
/// takes the fade's 150 ms to go.
///
/// The queue side (`play`, `interrupt`) may be called from any task; the render side by one caller at a time (the
/// audio thread, or a test or tool rendering by hand).
public final class Playback: Sendable {
  public static let sampleRate = 24_000
  /// The fade when the person interrupts, so Sosia's voice stops without a click.
  public static let fade = Duration.milliseconds(150)

  let ring: SampleRing
  /// How many interrupts there have been. The render side fades when it sees this change.
  private let interrupts = Atomic<Int>(0)
  /// Where the audio queued before the last interrupt ends: the render side fades it out, then skips to here.
  private let dropUntil = Atomic<Int>(0)
  /// Serialises writers, so an interrupt and a write never interleave. Never taken on the render side.
  private let writing = Mutex<Void>(())
  private let renderer: Renderer
  /// What is playing now, after any fade.
  public let level = Level()

  /// - Parameter seconds: How much audio may be queued ahead of playback.
  public init(seconds: Int = 60) {
    ring = SampleRing(capacity: Self.sampleRate * seconds)
    renderer = Renderer(fadeFrames: Int(Double(Self.sampleRate) * (Self.fade / .seconds(1))))
  }

  // MARK: Queue side

  /// Where the audio queued so far ends.
  public var queued: Int { ring.writePosition }

  /// How far playback has got.
  public var played: Int { ring.readPosition }

  /// True while queued audio is still to play. False from an interrupt on, until more is queued.
  public var isPlaying: Bool { played < queued && queued > dropUntil.load(ordering: .relaxed) }

  /// Queues `samples` after what's queued, waiting while the queue is full. Returns where the queued audio ends: a
  /// mark for `waitUntilPlayed`. If `interrupt()` is called meanwhile, or the task is cancelled, the rest is dropped
  /// and it returns nil.
  @discardableResult
  public func play(_ samples: [Float]) async -> Int? {
    let start = interrupts.load(ordering: .acquiring)
    var at = 0
    // Checked before each write: a caller that cancels its task and then interrupts can't have a stale write slip in
    // between, as either the cancel or the new interrupt count is seen.
    while !Task.isCancelled {
      let mark: Int?? = writing.withLock { _ in
        if interrupts.load(ordering: .relaxed) != start { return .some(nil) }
        at += samples.withUnsafeBufferPointer { ring.write(UnsafeBufferPointer(rebasing: $0[at...])) }
        return at == samples.count ? .some(ring.writePosition) : nil
      }
      if let mark { return mark }
      try? await Task.sleep(for: .milliseconds(10))
    }
    return nil
  }

  /// Stops Sosia's voice: what's queued fades out over 150 ms and the rest of it is dropped. Audio queued after this
  /// plays at full volume once the fade is over.
  public func interrupt() {
    writing.withLock { _ in
      dropUntil.store(ring.writePosition, ordering: .relaxed)
      // Releasing: the render side loads this acquiring, then reads `dropUntil`.
      interrupts.add(1, ordering: .releasing)
    }
  }

  /// Returns once playback has passed `position`, or an interrupt has dropped it, or the task is cancelled.
  public func waitUntilPlayed(_ position: Int) async {
    while played < position && position > dropUntil.load(ordering: .relaxed) && !Task.isCancelled {
      try? await Task.sleep(for: .milliseconds(10))
    }
  }

  // MARK: Render side

  /// Audio thread only: fills `out` with what plays next, silence when nothing is queued. No allocation, locks or
  /// logging.
  public func render(into out: UnsafeMutableBufferPointer<Float>) {
    let count = interrupts.load(ordering: .acquiring)
    renderer.render(
      into: out, ring: ring, interrupts: count, dropUntil: count == 0 ? 0 : dropUntil.load(ordering: .relaxed))
    level.set(Level.rms(UnsafeBufferPointer(out)))
  }

  /// The render side's own state.
  private final class Renderer: @unchecked Sendable {
    // @unchecked Sendable: its vars are touched only by `Playback.render(into:)`, which has one caller at a time (the
    // audio thread in the app; a single task in FileAudioIO, tests and sosia-say).
    let fadeFrames: Int
    private var seen = 0
    private var fadeLeft = 0
    private var fadeUntil = 0

    init(fadeFrames: Int) { self.fadeFrames = fadeFrames }

    func render(into out: UnsafeMutableBufferPointer<Float>, ring: SampleRing, interrupts: Int, dropUntil: Int) {
      if interrupts != seen {
        seen = interrupts
        // A newer interrupt during a fade fades from where it is: the gain never jumps up.
        let gainNow = fadeLeft > 0 ? fadeLeft : fadeFrames
        fadeUntil = dropUntil
        fadeLeft = ring.readPosition < fadeUntil ? gainNow : 0
      }
      var written = 0
      if fadeLeft > 0 {
        let old = fadeUntil - ring.readPosition
        let n = min(out.count, fadeLeft, max(0, old))
        let got = ring.read(into: UnsafeMutableBufferPointer(rebasing: out[0..<n]))
        var i = 0
        while i < got {
          out[i] *= Float(fadeLeft - i) / Float(fadeFrames)
          i += 1
        }
        fadeLeft -= got
        written = got
        if fadeLeft == 0 || ring.readPosition >= fadeUntil || got < n {
          fadeLeft = 0
          ring.skip(to: fadeUntil)
        }
      }
      if fadeLeft == 0 && written < out.count {
        written += ring.read(into: UnsafeMutableBufferPointer(rebasing: out[written...]))
      }
      var i = written
      while i < out.count {
        out[i] = 0
        i += 1
      }
    }
  }
}
