import AXKit
import Safety

/// Keeps the owner's app in front while a task's step opens or changes something in another (plan 76). macOS is asked to
/// leave that app behind, but an app can bring itself forward all the same, as browsers do with a link. The owner's next
/// key would land in it, so theirs goes back at once, whichever app it was.
struct FrontKeeper: Sendable {
  /// The app in front.
  var front: @Sendable () -> AppInfo?
  var giveBack: @Sendable (AppInfo) async -> Void
  var idle: OwnerIdle
  /// Stopped, or another has the hands: which app is in front is no longer this step's to say.
  var isOver: @Sendable () -> Bool

  /// In a step's first moments, its app in front is the step's doing, whatever the owner has just clicked.
  var early: Duration = .milliseconds(500)
  /// How long after their click, Return or switch an app in front is the owner's doing.
  var reach: Duration = .milliseconds(700)
  /// A slow app may come forward well after the step: how long after its end to watch.
  static let longest: Duration = .seconds(3)
  /// An app that comes back more often than this is let be.
  static let most = 5

  /// Watches until cancelled. `taken` is told when the app came forward by itself.
  func keep(_ owners: AppInfo, over app: AppInfo, taken: @Sendable () -> Void) async {
    let start = ContinuousClock.now
    var given = 0
    while !Task.isCancelled, given < Self.most, !isOver() {
      let now = ContinuousClock.now
      if let front = front(), front.pid != owners.pid,
        front.pid == app.pid || (app.bundleID != nil && front.bundleID == app.bundleID)
      {
        // The owner came to it themselves: they stay.
        if now - start >= early, idle.reached(within: reach, now: now) { return }
        taken()
        given += 1
        await giveBack(owners)
      }
      try? await Task.sleep(for: .milliseconds(10))
    }
  }
}
