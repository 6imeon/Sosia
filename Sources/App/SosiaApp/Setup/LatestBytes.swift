import Synchronization

/// How far a download is: written on its background queue many times a second, and read a few times a second to show.
nonisolated final class LatestBytes: Sendable {
  private let bytes = Mutex<Int?>(nil)
  var value: Int? { bytes.withLock { $0 } }
  func set(_ now: Int) { bytes.withLock { $0 = now } }
}
