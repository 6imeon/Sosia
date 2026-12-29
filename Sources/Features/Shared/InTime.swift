import Synchronization

/// An answer worth waiting for only so long.
nonisolated enum InTime {
  /// `work`'s answer if it comes within `limit`, else nil at the limit, after `onLate`. Late work runs on and is
  /// dropped.
  static func within<T: Sendable>(
    _ limit: Duration, _ work: @escaping @Sendable () async -> T?, onLate: @escaping @Sendable () -> Void = {}
  ) async -> T? {
    let waiting = Mutex<CheckedContinuation<T?, Never>?>(nil)
    return await withCheckedContinuation { continuation in
      waiting.withLock { $0 = continuation }
      Task {
        let answer = await work()
        waiting.withLock { $0.take() }?.resume(returning: answer)
      }
      Task {
        try? await Task.sleep(for: limit)
        guard let late = waiting.withLock({ $0.take() }) else { return }
        onLate()
        late.resume(returning: nil)
      }
    }
  }
}
