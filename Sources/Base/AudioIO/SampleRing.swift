import Synchronization

/// A ring of samples with one writer and one reader, for passing audio to and from audio threads without locks or
/// allocation. Positions count samples since the start and never wrap; a slot is `position & mask`.
public final class SampleRing: @unchecked Sendable {
  // @unchecked Sendable: one writer at a time (advancing `written`) and one reader at a time (advancing `consumed`),
  // as the methods' docs say; callers with several writers serialise them (`Playback` holds a mutex). The writer fills slots only outside [consumed, written) and publishes them with a releasing
  // store of `written`; the reader sees them after an acquiring load. The reader frees slots the same way through
  // `consumed`. So no slot is ever touched by both at once, and `storage` itself never changes.
  private let storage: UnsafeMutableBufferPointer<Float>
  private let mask: Int
  private let written = Atomic<Int>(0)
  private let consumed = Atomic<Int>(0)

  /// How many samples it holds: the size asked for, rounded up to a power of two.
  public let capacity: Int

  public init(capacity minimum: Int) {
    var capacity = 1
    while capacity < max(1, minimum) { capacity <<= 1 }
    self.capacity = capacity
    mask = capacity - 1
    storage = .allocate(capacity: capacity)
    storage.initialize(repeating: 0)
  }

  deinit { storage.deallocate() }

  /// Where the next sample written will go.
  public var writePosition: Int { written.load(ordering: .acquiring) }

  /// Where the next sample read will come from.
  public var readPosition: Int { consumed.load(ordering: .acquiring) }

  /// Writer only. Copies as many samples as fit; returns how many.
  @discardableResult
  public func write(_ samples: UnsafeBufferPointer<Float>) -> Int {
    let w = written.load(ordering: .relaxed)
    let r = consumed.load(ordering: .acquiring)
    let n = min(samples.count, capacity - (w - r))
    var i = 0
    while i < n {
      storage[(w + i) & mask] = samples[i]
      i += 1
    }
    written.store(w + n, ordering: .releasing)
    return n
  }

  /// Reader only. Copies up to `out.count` samples; returns how many.
  public func read(into out: UnsafeMutableBufferPointer<Float>) -> Int {
    let r = consumed.load(ordering: .relaxed)
    let w = written.load(ordering: .acquiring)
    let n = min(out.count, w - r)
    var i = 0
    while i < n {
      out[i] = storage[(r + i) & mask]
      i += 1
    }
    consumed.store(r + n, ordering: .releasing)
    return n
  }

  /// Reader only. Moves the read position on to `position`, never back and never past what's written.
  public func skip(to position: Int) {
    let r = consumed.load(ordering: .relaxed)
    let w = written.load(ordering: .acquiring)
    consumed.store(min(max(position, r), w), ordering: .releasing)
  }
}
