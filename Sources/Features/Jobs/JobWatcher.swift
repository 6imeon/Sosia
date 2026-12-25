import AXKit
import Eyes
import Foundation

/// When to wake a waiting task (plan 30): once its app's changes have stopped for a while, so a reply still being
/// written wakes it once, at the end, not at every word. Each change says how long to wait after it: a change seen
/// only in a picture waits long enough for the next picture to look the same (plan 38). Pure, so it is tested.
nonisolated struct ChangeSettler: Sendable, Equatable {
  static let standardQuiet: Duration = .seconds(2)
  let quiet: Duration
  /// When the wait after the changes so far ends; the latest end wins.
  private(set) var dueAt: ContinuousClock.Instant?

  init(quiet: Duration = standardQuiet) {
    self.quiet = quiet
  }

  /// A change, after which nothing more may come for `wait` (`quiet` when nil).
  mutating func changed(at now: ContinuousClock.Instant = .now, wait: Duration? = nil) {
    let end = now + (wait ?? quiet)
    dueAt = max(dueAt ?? end, end)
  }

  /// A change came, and nothing since for its wait.
  func due(now: ContinuousClock.Instant = .now) -> Bool {
    dueAt.map { now >= $0 } ?? false
  }

  mutating func fired() {
    dueAt = nil
  }
}

/// Watches a background task's app (plan 30): its accessibility changes, and a tiny picture of its main window
/// every few seconds, for apps whose changes don't reach accessibility. Wakes the task once changes settle. No model
/// calls while nothing changes; pictures are only compared, never kept.
@MainActor
final class JobWatcher {
  static let tick: Duration = .milliseconds(500)
  static let pictureEvery: Duration = .seconds(3)
  /// A change seen only in a picture waits two picture gaps, so the next picture must look the same: an app drawing
  /// progress (a render, say) wakes its task once, at the end, not at every picture (plan 38).
  static let pictureQuiet: Duration = pictureEvery * 2

  private let find: @Sendable () -> pid_t?
  private let settled: @Sendable () -> Void
  private var observer: AppObserver?
  private var settler = ChangeSettler()
  /// The last two pictures: a blinking cursor flips between two, which isn't a change.
  private var lastPictures: [[UInt8]] = []
  private var loop: Task<Void, Never>?

  /// `find` gives the app's process while it runs. `settled` is told once changes stop.
  init(find: @escaping @Sendable () -> pid_t?, settled: @escaping @Sendable () -> Void) {
    self.find = find
    self.settled = settled
    loop = Task { [weak self] in await self?.run() }
  }

  func stop() {
    loop?.cancel()
    loop = nil
    observer?.stop()
    observer = nil
  }

  private func run() async {
    var sincePicture = Self.pictureEvery
    while !Task.isCancelled {
      attach()
      if sincePicture >= Self.pictureEvery, let pid = observer?.pid ?? find() {
        sincePicture = .zero
        await picture(pid)
      }
      if settler.due() {
        settler.fired()
        settled()
      }
      try? await Task.sleep(for: Self.tick)
      sincePicture += Self.tick
    }
  }

  /// Observes the app once it runs, and again if it was started anew.
  private func attach() {
    guard let pid = find() else {
      observer?.stop()
      observer = nil
      return
    }
    guard observer?.pid != pid else { return }
    observer?.stop()
    observer = AppObserver(pid: pid) { [weak self] in self?.changed() }
  }

  private func changed(now: ContinuousClock.Instant = .now) {
    settler.changed(at: now)
  }

  private func picture(_ pid: pid_t) async {
    guard let picture = await WindowPicture.take(pid: pid) else { return }
    if Self.changed(picture, since: lastPictures) { settler.changed(wait: Self.pictureQuiet) }
    lastPictures = Array((lastPictures + [picture]).suffix(2))
  }

  /// A picture is a change when it differs from each of the last two, so a cursor blinking between two looks
  /// isn't one. Pure, so it is tested.
  nonisolated static func changed(_ picture: [UInt8], since last: [[UInt8]]) -> Bool {
    !last.isEmpty && last.allSatisfy { WindowPicture.differs($0, picture) }
  }
}
