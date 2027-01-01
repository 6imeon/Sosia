import Foundation
import Synchronization
import os

/// One voice, and another for when it isn't there: Phonon, falling back to Apple's voice when its model isn't
/// installed or fails. A chunk the first voice fails before any audio is spoken by the second; after a failure the
/// first is left alone for `retryAfter`, so each chunk doesn't wait on it failing again.
public final class FallbackVoice: TextToSpeech {
  public let primary: any TextToSpeech
  public let fallback: any TextToSpeech
  public let retryAfter: Duration
  private let failedAt = Mutex<ContinuousClock.Instant?>(nil)
  private let log = Logger(subsystem: "app.sosia", category: "voice")

  public var name: String { "\(primary.name), else \(fallback.name)" }

  public init(primary: any TextToSpeech, fallback: any TextToSpeech, retryAfter: Duration = .seconds(30)) {
    self.primary = primary
    self.fallback = fallback
    self.retryAfter = retryAfter
  }

  /// Whether the primary voice is being skipped after a recent failure.
  public var usingFallback: Bool {
    failedAt.withLock { at in at.map { ContinuousClock.now - $0 < retryAfter } ?? false }
  }

  /// Readies the primary voice, or the fallback if the primary can't be readied.
  public func prepare() async throws {
    do {
      try await primary.prepare()
    } catch {
      failed(error)
      try await fallback.prepare()
    }
  }

  /// Only the voice that would speak. One that can't isn't found out here, but when there is something to say.
  public func warm() async { await (usingFallback ? fallback : primary).warm() }

  /// Logs the error's kind and number, never its text, which could hold what was being said.
  private func failed(_ error: any Error) {
    let kind = "\((error as NSError).domain) \((error as NSError).code)"
    failedAt.withLock { $0 = .now }
    log.notice(
      "\(self.primary.name, privacy: .public) failed (\(kind, privacy: .public)); using \(self.fallback.name, privacy: .public)."
    )
  }

  public func speak(_ text: String) -> AsyncThrowingStream<[UInt8], any Error> {
    if usingFallback { return fallback.speak(text) }
    let (stream, continuation) = AsyncThrowingStream.makeStream(of: [UInt8].self, throwing: (any Error).self)
    let task = Task {
      var spoke = false
      do {
        for try await piece in primary.speak(text) {
          spoke = true
          continuation.yield(piece)
        }
        continuation.finish()
        return
      } catch {
        if spoke || Task.isCancelled {
          continuation.finish(throwing: error)
          return
        }
        failed(error)
      }
      do {
        for try await piece in fallback.speak(text) { continuation.yield(piece) }
        continuation.finish()
      } catch {
        continuation.finish(throwing: error)
      }
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }
}
