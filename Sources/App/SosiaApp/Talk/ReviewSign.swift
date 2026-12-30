import AXKit
import AppKit
import Overlay

/// Shows how a review stands (plan 106): the frame round its window, the island's count, a pin for each remark, and the list
/// when it is finished. What the owner does to the list by hand comes back through here.
final class ReviewSign {
  private let overlay: Overlay
  private let review: ReviewTalk
  /// A review went on or off, so background tasks wait or go on.
  private let isLooking: (Bool) -> Void
  /// It began: the first time, what goes to the model is said.
  private let began: () -> Void
  /// Who made what a review is about, or "an agent" when nobody knows. Nil when nothing can be handed over.
  private let agent: (Review) -> String?
  /// A click that Sosia is to take further, as words (plan 107).
  var ask: (String) -> Void = { _ in }
  private var following: Task<Void, Never>?
  private var pinned = 0
  private var folder: ReviewFolder?

  /// How often the frame follows the window.
  private static let step: Duration = .milliseconds(200)

  init(
    overlay: Overlay, review: ReviewTalk, isLooking: @escaping (Bool) -> Void, began: @escaping () -> Void,
    agent: @escaping (Review) -> String?
  ) {
    (self.overlay, self.review, self.isLooking, self.began) = (overlay, review, isLooking, began)
    self.agent = agent
  }

  /// Read afresh, so changes that race show the latest.
  func changed() {
    let now = review.desk.current
    review.changed()
    isLooking(review.desk.isOn)
    if now?.folder != folder {
      folder = now?.folder
      // The list of the one before must not be used on this one.
      overlay.showReviewSheet(nil) { _ in }
      pinned = now?.review.nextID ?? 1
      if now?.isFinished == false { began() }
    }
    guard let now, !now.isFinished else {
      following?.cancel()
      following = nil
      overlay.setReview(line: nil, frame: nil)
      overlay.setReviewAside(now.flatMap(Self.asideLine))
      if now == nil { review.ended() } else { review.paused() }
      let shown = now?.folder
      overlay.showReviewSheet(now.flatMap { Self.sheet($0, agent: $0.isChecking ? nil : agent($0.review)) }) {
        [weak self] deed in
        guard let self, review.desk.current?.folder == shown, review.desk.current?.isFinished == true else { return }
        did(deed)
      }
      return
    }
    overlay.setReviewAside(nil)
    show()
    if now.isPaused {
      review.paused()
      following?.cancel()
      following = nil
      return
    }
    if following == nil {
      following = Task { [weak self] in
        while !Task.isCancelled {
          try? await Task.sleep(for: Self.step)
          guard !Task.isCancelled, let self else { return }
          show()
        }
      }
    }
    for item in now.review.items where item.id >= pinned { pin(item) }
    pinned = now.review.nextID
  }

  private func show() {
    guard let now = review.desk.current, !now.isFinished else { return }
    overlay.setReview(line: Self.line(now, isSpared: review.isSpared), frame: review.frame)
  }

  static func line(_ now: ReviewDesk.Running, isSpared: Bool = false) -> String {
    if now.isPaused { return "Review paused" }
    let count = now.review.kept.count
    let line = count == 0 ? "Reviewing" : "Reviewing · \(count) noted"
    // The Mac is hot or saves its battery, so the film has fewer frames.
    return isSpared ? line + " · fewer frames" : line
  }

  /// What the island says between two steps while the list is aside.
  static func asideLine(_ now: ReviewDesk.Running) -> String? {
    guard now.isAside else { return nil }
    let left = now.review.undone.count
    return left == 0 ? "Your list · all changed" : "Your list · \(left) to go"
  }

  /// How long the window below takes to have the keyboard again.
  private static let settles: Duration = .milliseconds(120)

  /// Sosia is about to do something on the screen: the list is gone when this returns (plan 110). False when none was there.
  func makeRoom() async -> Bool {
    guard review.desk.stepAside() else { return false }
    changed()
    try? await Task.sleep(for: Self.settles)
    return true
  }

  private func pin(_ item: ReviewItem) {
    guard let box = item.target?.box, let corner = item.place.corner, let size = item.place.size else { return }
    overlay.reviewPin(
      item.id, at: CGPoint(x: corner.x + box.maxX * size.width, y: corner.y + box.minY * size.height))
  }

  /// Nil while they are on their way to a place, to look at it again.
  static func sheet(_ now: ReviewDesk.Running, agent: String? = nil) -> ReviewSheet? {
    let compared = now.compared.flatMap { one in
      now.review[one.id]?.now.map {
        ReviewSheet.Compared(
          id: one.id, after: now.folder.pictures.appending(path: $0), isSame: one.isSame,
          isResized: one.isResized)
      }
    }
    guard now.isShown, !now.isChecking || compared != nil else { return nil }
    let open = now.review.undone.count
    return ReviewSheet(
      subject: now.review.subject,
      items: now.review.items.map { item in
        // A movement is shown as its strip, in the middle: no place in it is the window's.
        let film = item.movement
        let window = item.place.corner.flatMap { corner in item.place.size.map { CGRect(origin: corner, size: $0) } }
        return ReviewSheet.Item(
          id: item.id, title: item.name, said: item.said, called: item.called, couldBe: item.couldBe,
          place: item.place.words,
          picture: (film ?? item.pictures.first).map { now.folder.pictures.appending(path: $0) },
          box: film == nil ? item.target?.box : nil, window: film == nil ? window : nil,
          isDropped: item.isDropped == true)
      }, send: open > 0 ? agent.map { "Send \(open) to \($0)" } : nil, compared: compared)
  }

  private func did(_ deed: ReviewDeed) {
    let desk = review.desk
    switch deed {
    case .title(let id, let title): try? desk.edit(id) { $0.title = DataWords.plain(title, ReviewItem.titleLimit) }
    case .drop(let id): try? desk.drop(id)
    case .putBack(let id): try? desk.edit(id) { $0.isDropped = nil }
    case .join(let one, let other): try? desk.join(one, into: other)
    case .finder:
      guard let folder = desk.current?.folder else { return }
      desk.close()
      NSWorkspace.shared.activateFileViewerSelecting([folder.url.appending(path: "review.md")])
    case .throwAway:
      if let review = desk.current?.review { SosiaToolHost.removeCopies(of: review) }
      desk.throwAway()
    case .send: ask(TalkWords.sendReview)
    case .settle(let id, let isGood):
      try? desk.settle(id, isGood: isGood)
      let left = SosiaToolHost.settled(desk)
      ask(TalkWords.reviewSettled(id, isGood: isGood, left: left))
    case .later: desk.hideCompared()
    case .close: desk.close()
    }
  }
}
