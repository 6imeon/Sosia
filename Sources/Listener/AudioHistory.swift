// Ported from Spark: backend/src/Spark.Speech/Listening/AudioHistory.cs.

/// Recent audio, addressed by sample number since listening began; older samples are let go.
struct AudioHistory {
  private var buffer: [Float] = []

  /// The first sample still held.
  private(set) var start: Int64 = 0

  /// One past the last sample heard.
  var end: Int64 { start + Int64(buffer.count) }

  init() { buffer.reserveCapacity(16_000 * 4) }

  mutating func append(_ samples: UnsafeBufferPointer<Float>) { buffer.append(contentsOf: samples) }

  func withRange<Result>(
    from: Int64, to: Int64, _ body: (UnsafeBufferPointer<Float>) throws -> Result
  ) rethrows -> Result {
    precondition(from >= start && to <= end && from <= to, "Samples \(from) to \(to) aren't held (\(start) to \(end)).")
    return try buffer.withUnsafeBufferPointer { all in
      try body(UnsafeBufferPointer(rebasing: all[Int(from - start)..<Int(to - start)]))
    }
  }

  /// Lets go of samples before `sample`, a second's worth or more at a time.
  mutating func forgetBefore(_ sample: Int64) {
    let drop = Int(min(sample - start, Int64(buffer.count)))
    if drop < 16_000 { return }
    buffer.removeFirst(drop)
    start += Int64(drop)
  }
}
