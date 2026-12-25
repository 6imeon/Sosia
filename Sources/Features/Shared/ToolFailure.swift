import AXKit
import Eyes
import Hands
import Safety

/// A tool that couldn't, in words for the model.
nonisolated struct ToolFailure: Error {
  let words: String
  init(_ words: String) { self.words = words }

  /// What any tool's error says to the model. One Sosia doesn't know says only that it failed.
  static func words(_ error: any Error) -> String {
    switch error {
    case let error as ToolFailure: error.words
    case let error as ToolArgs.Bad: error.words
    case let error as TaskPlan.Bad: error.words
    case let error as SnapshotError: error.words
    case let error as HandsError: error.words
    case let error as CaptureError: error.words
    case let error as AXFailure: error.words
    case is CancellationError: StopController.Halt.stopped.words
    default: "failed"
    }
  }
}
