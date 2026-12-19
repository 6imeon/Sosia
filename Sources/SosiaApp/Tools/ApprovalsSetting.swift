import Safety
import Synchronization

/// The owner's approval choices (plan 23), shared by the settings window and the tools. Read at each step, so a
/// change in Settings applies from the next step.
nonisolated final class ApprovalsSetting: Sendable {
  private let value: Mutex<Approvals>

  /// Strict unless the caller knows the owner's choice: every kind asks.
  init(_ approvals: Approvals = .strict) {
    value = Mutex(approvals)
  }

  var current: Approvals { value.withLock { $0 } }

  func set(_ approvals: Approvals) { value.withLock { $0 = approvals } }
}
