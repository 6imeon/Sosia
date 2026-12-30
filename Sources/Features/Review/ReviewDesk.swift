import AXKit
import CoreGraphics
import Foundation
import Synchronization

/// The review going on now (plan 106). A remark is on disk before the model hears of it, so nothing said is lost when the
/// connection drops. What it holds is what was said and seen: never logged.
nonisolated final class ReviewDesk: Sendable {
  /// What was on the screen when the owner began to speak.
  struct Look: Sendable {
    var place: ReviewPlace
    var target: ReviewTarget?
    /// Nil when no picture could be taken: the words are kept all the same.
    var jpeg: Data?
    var closer: Data?
    /// A second one, when the window had changed by the end.
    var after: Data?
    /// The movement round it, when that was filmed.
    var film: Data?
    /// The first, smaller and with a box round what was pointed at: the one the model gets.
    var forModel: Data?
  }

  struct Running: Sendable {
    var review: Review
    let folder: ReviewFolder
    /// The app being reviewed, and its window; no other is ever looked at.
    let app: AppInfo
    var window: CGWindowID?
    var isPaused = false
    /// The list is on the screen, to be put right.
    var isFinished = false
    /// They are going back over it, one place after another (plan 107): the list isn't on the screen then.
    var isChecking = false
    /// Those they go back to, in order.
    var round: [Int] = []
    /// The one shown before and after.
    var compared: Compared?
    /// Off the screen while Sosia puts things right itself (plan 110). It is still the one going on.
    var isAside = false
    /// The list, or a place before and after, is on the screen.
    var isShown: Bool { isFinished && (isChecking ? compared != nil : !isAside) }
  }

  struct Compared: Sendable, Equatable {
    var id: Int
    /// No difference can be seen there.
    var isSame: Bool
    /// The window has another size now, so what was pointed at may be somewhere else in it.
    var isResized = false
  }

  enum Failure: Error, Equatable {
    case none, already, disk
    /// Any other reason, in the tool's own words.
    case words(String)
    case item(Review.Failure)
    var words: String {
      switch self {
      case .none: "not_found: no review is going on"
      case .already: "busy: a review is going on already; finish it first"
      case .disk: "unavailable: the review couldn't be written to disk"
      case .item(let failure): failure.words
      case .words(let words): words
      }
    }
  }

  private let home: URL
  private let running = Mutex<Running?>(nil)
  /// One change at a time, held while files are written; `running` never is, as the main thread reads it.
  private let writing = Mutex(())
  /// Told of each change, for the island and the list.
  private let changed: @Sendable (Running?) -> Void

  init(home: URL = ReviewFolder.home, changed: @escaping @Sendable (Running?) -> Void = { _ in }) {
    (self.home, self.changed) = (home, changed)
  }

  var current: Running? { running.withLock { $0 } }
  /// It watches and listens now.
  var isOn: Bool { running.withLock { $0.map { !$0.isPaused && !$0.isFinished } ?? false } }

  /// A finished one still on the screen makes room.
  func start(_ subject: String, app: AppInfo, window: CGWindowID? = nil, at now: Date = .now) throws(Failure) {
    if current?.isFinished == true { close() }
    let made: Result<Running, Failure> = writing.withLock { _ in
      guard current == nil else { return .failure(.already) }
      do {
        let new = Running(
          review: Review(of: subject, began: now), folder: try ReviewFolder.make(for: now, in: home), app: app,
          window: window)
        try new.folder.save(new.review)
        running.withLock { $0 = new }
        return .success(new)
      } catch { return .failure(.disk) }
    }
    changed(try made.get())
  }

  func pause(_ isPaused: Bool) throws(Failure) {
    try change { running throws(Failure) in
      guard !running.isFinished else { throw .none }
      running.isPaused = isPaused
    }
  }

  /// Written down at once: the words, the picture and the place.
  func remark(_ said: String, _ look: Look, at now: Date = .now) throws(Failure) -> ReviewItem {
    try change { running throws(Failure) in
      var item = running.review.add(said: said, place: look.place, target: look.target, at: now)
      do {
        var names: [String] = []
        if let jpeg = look.jpeg { names.append(try running.folder.keep(jpeg, for: item.id)) }
        if let closer = look.closer { names.append(try running.folder.keep(closer, for: item.id, "closer")) }
        if let after = look.after { names.append(try running.folder.keep(after, for: item.id, "after")) }
        item.pictures = names
        if let film = look.film { item.film = try running.folder.keep(film, for: item.id, "strip-1") }
        let film = item.film
        try running.review.change(item.id) { ($0.pictures, $0.film) = (names, film) }
      } catch { throw .disk }
      return item
    }
  }

  /// What the model or the owner makes of it.
  func edit(_ id: Int, _ body: (inout ReviewItem) -> Void) throws(Failure) {
    try change { running throws(Failure) in
      do throws(Review.Failure) { try running.review.change(id, body) } catch { throw .item(error) }
    }
  }

  /// The model has understood it. `moves`: it is about a movement; without that its strip goes, unless it was said before.
  func name(_ id: Int, moves: Bool?, _ body: (inout ReviewItem) -> Void) throws(Failure) {
    let (folder, gone) = try change { running throws(Failure) in
      let old = running.review[id]?.film
      do throws(Review.Failure) {
        try running.review.change(id) { item in
          body(&item)
          item.moves = moves ?? item.moves ?? false
          if item.moves != true { item.film = nil }
        }
      } catch { throw .item(error) }
      return (running.folder, running.review.unused([old].compactMap { $0 }))
    }
    folder.remove(gone)
  }

  /// Another strip for it: that is the movement they mean.
  func film(_ id: Int, _ jpeg: Data) throws(Failure) {
    let (folder, gone) = try change { running throws(Failure) in
      guard let item = running.review[id] else { throw .item(.unknown(id)) }
      // Another thing may still have the one before, split from this.
      let number = (1...999).first { !running.folder.has(id, "strip-\($0)") } ?? 1_000
      guard let name = try? running.folder.keep(jpeg, for: id, "strip-\(number)") else { throw .disk }
      try? running.review.change(id) { ($0.film, $0.moves) = (name, true) }
      return (running.folder, running.review.unused([item.film].compactMap { $0 }))
    }
    folder.remove(gone)
  }

  /// While it goes on, the item and its pictures go. From the finished list it can be put back until that is closed.
  func drop(_ id: Int) throws(Failure) {
    if current?.isFinished == true { return try edit(id) { $0.isDropped = true } }
    let (folder, gone) = try change { running throws(Failure) in
      do throws(Review.Failure) { return (running.folder, try running.review.drop(id)) } catch { throw .item(error) }
    }
    // Their names are never used again.
    folder.remove(gone)
  }

  func join(_ other: Int, into id: Int) throws(Failure) {
    let (folder, gone) = try change { running throws(Failure) in
      let film = running.review[id]?.film
      do throws(Review.Failure) {
        let gone = try running.review.join(other, into: id)
        return (running.folder, gone + running.review.unused([film].compactMap { $0 }))
      } catch { throw .item(error) }
    }
    folder.remove(gone)
  }

  func split(_ id: Int) throws(Failure) -> ReviewItem {
    try change { running throws(Failure) in
      do throws(Review.Failure) { return try running.review.split(id) } catch { throw .item(error) }
    }
  }

  /// "Finish the review": the list is there to be put right. Nil when there was nothing in it; that one goes.
  @discardableResult
  func finish() -> Running? {
    guard let now = current, !now.review.kept.isEmpty else {
      close()
      return nil
    }
    return try? change { running throws(Failure) in
      (running.isFinished, running.isPaused) = (true, false)
      return running
    }
  }

  // MARK: Sent, and looked at again (plan 107)

  /// The one going on or on the screen, else the newest on disk.
  var latest: (review: Review, folder: ReviewFolder)? {
    if let now = current { return (now.review, now.folder) }
    return last.flatMap { folder in (try? folder.read()).map { ($0, folder) } }
  }

  /// Changes one that may be closed.
  func update(_ folder: ReviewFolder, _ body: (inout Review) -> Void) throws(Failure) {
    if current?.folder == folder {
      try change { running throws(Failure) in body(&running.review) }
      return
    }
    let isKept = writing.withLock { _ in
      guard var review = try? folder.read() else { return false }
      body(&review)
      return (try? folder.save(review)) != nil
    }
    guard isKept else { throw .disk }
  }

  /// All there are on disk, the newest first.
  var all: [(review: Review, folder: ReviewFolder)] {
    ReviewFolder.all(in: home).compactMap { folder in (try? folder.read()).map { ($0, folder) } }
  }

  /// They go back over these things of a review: the list makes room. What wasn't right last time is looked at afresh.
  func check(_ folder: ReviewFolder, _ round: [Int]) throws(Failure) {
    if current?.folder != folder {
      if current?.isFinished == true { close() }
      try reopen(folder)
    }
    try change { running throws(Failure) in
      guard running.isFinished else { throw .already }
      (running.isChecking, running.round, running.compared, running.isAside) = (true, round, nil, false)
      for id in round { try? running.review.change(id) { $0.isGood = nil } }
    }
  }

  /// Back to the list.
  func showList() throws(Failure) {
    try change { running throws(Failure) in
      guard running.isFinished else { throw .none }
      (running.isChecking, running.compared, running.isAside) = (false, nil, false)
    }
  }

  /// Sosia is about to do something in an app: what covers the screen makes room. False when nothing did.
  @discardableResult
  func stepAside() -> Bool {
    do throws(Failure) {
      try change { running throws(Failure) in
        guard running.isShown else { throw .none }
        if running.isChecking { running.compared = nil } else { running.isAside = true }
      }
      return true
    } catch { return false }
  }

  /// The place as it is now, kept beside the picture from before.
  func compare(_ id: Int, _ jpeg: Data, isSame: Bool, isResized: Bool = false) throws(Failure) {
    let old = try change { running throws(Failure) in
      guard running.isChecking else { throw .none }
      guard let item = running.review[id] else { throw .item(.unknown(id)) }
      // A name of its own each time, so the one before is never shown for it.
      let number = (item.now?.firstMatch(of: #/now-(\d+)/#).flatMap { Int($0.1) } ?? 0) + 1
      guard let name = try? running.folder.keep(jpeg, for: id, "now-\(number)") else { throw .disk }
      try? running.review.change(id) { $0.now = name }
      running.compared = Compared(id: id, isSame: isSame, isResized: isResized)
      return (running.folder, item.now)
    }
    if let name = old.1 { old.0.remove([name]) }
  }

  func hideCompared() {
    _ = try? change { running throws(Failure) in running.compared = nil }
  }

  /// The owner's word on it. Not yet: what was done goes with it next time, and so does what they say now.
  func settle(_ id: Int, isGood: Bool, said: String? = nil) throws(Failure) {
    try change { running throws(Failure) in
      do throws(Review.Failure) {
        try running.review.change(id) { item in
          item.isGood = isGood
          guard !isGood else { return }
          if let done = item.outcome, item.tried?.last != done.line { item.tried = (item.tried ?? []) + [done.line] }
          item.outcome = nil
          if let said, !said.isEmpty, item.said.last != said { item.said.append(said) }
        }
      } catch { throw .item(error) }
      if running.compared?.id == id { running.compared = nil }
    }
  }

  /// The newest on disk.
  var last: ReviewFolder? { ReviewFolder.all(in: home).first }

  /// One made before, back on the screen.
  func reopen(_ folder: ReviewFolder) throws(Failure) {
    guard let review = try? folder.read() else { throw .none }
    let old = Running(
      review: review, folder: folder, app: AppInfo(pid: 0, bundleID: nil, name: review.subject), isFinished: true)
    let isFree = writing.withLock { _ in
      guard current == nil else { return false }
      running.withLock { $0 = old }
      return true
    }
    guard isFree else { throw .already }
    changed(old)
  }

  /// It is over: the list was closed, or Stop or quitting ended it. What was noted stays on disk, without what was
  /// dropped; one with nothing in it goes.
  func close() {
    let wasOpen = writing.withLock { _ in
      guard var done = taken() else { return false }
      for item in done.review.items where item.isDropped == true {
        if let gone = try? done.review.drop(item.id) { done.folder.remove(gone) }
      }
      // Nobody said these are about a movement.
      for item in done.review.items where item.moves != true {
        guard let film = item.film else { continue }
        try? done.review.change(item.id) { $0.film = nil }
        done.folder.remove(done.review.unused([film]))
      }
      if done.review.items.isEmpty {
        try? FileManager.default.removeItem(at: done.folder.url)
      } else {
        try? done.folder.save(done.review)
      }
      return true
    }
    if wasOpen { changed(nil) }
  }

  /// The whole review to the Bin.
  func throwAway() {
    let wasOpen = writing.withLock { _ in
      guard let gone = taken() else { return false }
      try? FileManager.default.trashItem(at: gone.folder.url, resultingItemURL: nil)
      return true
    }
    if wasOpen { changed(nil) }
  }

  private func taken() -> Running? {
    running.withLock { running in
      defer { running = nil }
      return running
    }
  }

  /// Changes it and writes it, or neither.
  @discardableResult
  private func change<T: Sendable>(_ body: (inout Running) throws(Failure) -> T) throws(Failure) -> T {
    let result: Result<(T, Running), Failure> = writing.withLock { _ in
      guard var new = current else { return .failure(.none) }
      do {
        let value = try body(&new)
        do { try new.folder.save(new.review) } catch { return .failure(.disk) }
        running.withLock { $0 = new }
        return .success((value, new))
      } catch let error as Failure { return .failure(error) } catch { return .failure(.disk) }
    }
    let (value, new) = try result.get()
    changed(new)
    return value
  }
}
