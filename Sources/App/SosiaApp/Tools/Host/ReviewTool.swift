import AXKit
import Brain
import Eyes
import Foundation

/// The `review` tool (plan 106): going through something together. It changes the list and nothing else.
nonisolated enum ReviewAction: String, CaseIterable, Sendable {
  case start, note, moment, split, join, drop, pause, goOn = "go_on", finish, show, fixed, check, look, settle
}

nonisolated extension SosiaToolHost {
  /// What may be used while a review is on: the list, and what is about Sosia itself. No looks: the review's own pictures are
  /// the only ones taken (SPEC §11).
  static let whileReviewing: Set = [
    "review", "help", "replies", "voice", "call", "pace", "history", "agents", "transcript", "clear_marks", "card_size",
    "remember",
  ]

  /// The owner has the mouse, so nothing else is done until they pause or finish. A way on, never just a no.
  func reviewHolds(_ call: ToolCall) -> ToolResult? {
    guard parts.review?.desk.isOn == true, !Self.whileReviewing.contains(call.name) else { return nil }
    // One of its things sent to an agent, now or kept from before: that asks, and touches no app.
    let sends = ["hand_over": HandOverAction.carryOn.rawValue, "task": JobToolAction.tell.rawValue]
    if let sending = sends[call.name], call.arguments["action"]?.string == sending,
      call.arguments["review"] != nil || call.arguments["kept"]?.bool == true
    {
      return nil
    }
    return .notDone(
      "a review is on, so nothing is done or looked at in any app. If the user asked for this now, use review pause, do it, then "
        + "review go_on. If it was a remark about what they see, use review note instead")
  }

  func review(_ args: ToolArgs) async throws -> ToolResult {
    guard task == nil, let review = parts.review else { throw Failure("unavailable: there are no reviews here") }
    if let halt = parts.stop.halted, halt == .stopped { return .notDone(halt.words) }
    let action = try args.required("action", of: ReviewAction.self)
    switch action {
    case .start: return try await startReview(args, review)
    case .fixed: return try changedMyself(args, review.desk)
    case .check: return try checkReview(review.desk)
    case .look: return try await lookAgain(args, review)
    case .settle: return try settle(args, review.desk)
    case .moment: return try await moment(args, review)
    default: break
    }
    if action == .goOn, try args.bool("moves") == true, let folder = review.desk.current?.folder {
      try? review.desk.update(folder) { $0.moves = true }
    }
    do throws(ReviewDesk.Failure) {
      return try changeReview(action, try ReviewWish(args), review)
    } catch { throw Failure(error.words) }
  }

  /// What the model gives with an action.
  private struct ReviewWish {
    var id: Int?
    var with: Int?
    var title, called, couldBe, seen: String?
    var priority: ReviewItem.Priority?
    var moves: Bool?

    init(_ args: ToolArgs) throws(ReviewDesk.Failure) {
      do {
        id = args.has("id") ? try args.int("id", in: 1...9_999, default: 0) : nil
        with = args.has("with") ? try args.int("with", in: 1...9_999, default: 0) : nil
        title = try args.string("title").map { DataWords.plain($0, ReviewItem.titleLimit) }
        called = try args.string("called").map { DataWords.plain($0, 80) }
        couldBe = try args.string("could_be").map { DataWords.plain($0, ReviewItem.seenLimit) }
        seen = try args.string("seen").map { DataWords.plain($0, ReviewItem.seenLimit) }
        moves = try args.bool("moves")
        priority = try args.choice("priority", of: ReviewItem.Priority.self)
      } catch { throw .words(error.words) }
    }

    func number() throws(ReviewDesk.Failure) -> Int {
      guard let id else { throw .words("bad_args: id is required: the remark's number") }
      return id
    }

    func name(_ item: inout ReviewItem) {
      if let title, !title.isEmpty { item.title = title }
      if let called { item.called = called }
      if let couldBe { item.couldBe = couldBe }
      if let seen { item.seen = seen }
      if let priority { item.priority = priority }
    }
  }

  private static let startTries = 5
  private static let startWait: Duration = .milliseconds(500)

  private func startReview(_ args: ToolArgs, _ review: ReviewTalk) async throws -> ToolResult {
    guard let app = parts.frontWindow() else { throw Failure("not_found: no app is in front to review") }
    guard app.pid != ProcessInfo.processInfo.processIdentifier else {
      throw Failure("not_found: Sosia's own window is in front; ask the user to click the window to review")
    }
    guard !parts.excluded().contains(app.bundleID ?? "") else { throw Failure(SnapshotError.excluded.words) }
    guard review.sight.maySee() else {
      await need(.screenRecording)
      throw Failure("not_trusted: Sosia needs Screen Recording to take the pictures; a card asks the user for it")
    }
    guard let window = review.sight.window(app.pid, nil) else {
      throw Failure("no_window: \(app.name) has no window open")
    }
    if let fence = parts.fence.current, !fence.allows(rect: window.frame, in: parts.displays()) {
      throw Failure("off_screen: that window isn't on the screen Sosia may use")
    }
    // The first picture of a window takes longest, so it is taken now and let go.
    // A browser that has just been woken takes about two seconds to say where its page is.
    var shot = await review.sight.shoot(app, window.id)
    for _ in 0..<Self.startTries where shot == nil && parts.stop.halted == nil {
      try? await Task.sleep(for: Self.startWait)
      shot = await review.sight.shoot(app, window.id)
    }
    async let reading = review.sight.read(app, window.frame)
    // Asked now, so that macOS's own question about Keynote doesn't come up in the middle.
    async let slide = review.sight.slide(app)
    let (read, _) = await (reading, slide)
    let moves = try args.bool("moves") ?? review.sight.isGame(app)
    let made = await ReviewSource.folder(of: read.address, app: app)
    let given = try args.string("name").map { DataWords.plain($0, 60) }
    let subject = given ?? ReviewPlace.host(read.address) ?? read.title.map { DataWords.plain($0, 60) } ?? app.name
    // Stop, or sleep, while macOS asked or the window was read.
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    do throws(ReviewDesk.Failure) {
      try review.desk.start(subject.isEmpty ? app.name : subject, app: app, window: window.id)
      if made != nil || moves, let folder = review.desk.current?.folder {
        try review.desk.update(folder) { ($0.folder, $0.moves) = (made?.path, moves ? true : nil) }
      }
    } catch { throw Failure(error.words) }
    if let halt = parts.stop.halted {
      review.desk.close()
      return .notDone(halt.words)
    }
    let blind =
      shot == nil
      ? " No picture can be taken of this window now without a risk that a password shows, so tell them that remarks may be kept as words only."
      : ""
    return .text(
      "ok: the review of \(subject) is on, and a frame shows the window.\(blind) Say in one short sentence which window you are "
        + "watching, and that they can say \"finish the review\"."
        + (shot != nil && shot?.frame != window.frame
          ? " Only the page is in the pictures, never their tabs or bookmarks." : "")
        + (moves && shot != nil
          ? " Say too that the last \(Int(WindowReel.seconds)) seconds are kept in memory while it is on, so they can say what they saw just "
            + "after it happened. If the game's own sound is taken for words, suggest headphones, or Only my voice in Settings."
          : "") + " From now on what they say about it is kept by itself, and "
        + "comes to you to name.")
  }

  /// Another moment of a remark's movement.
  private func moment(_ args: ToolArgs, _ review: ReviewTalk) async throws -> ToolResult {
    guard args.has("id") else { throw Failure("bad_args: id is required: the remark's number") }
    let id = try args.int("id", in: 1...9_999, default: 0)
    guard let from = try args.number("from"), let to = try args.number("to"), to - from >= 0.2,
      from >= -ReviewReel.back, to <= ReviewReel.on
    else {
      throw Failure(
        "bad_args: from and to are seconds from when they began to speak, such as -3 and -1, from -\(Int(ReviewReel.back)) to "
          + "\(Int(ReviewReel.on))")
    }
    let (x, y) = (try args.number("x"), try args.number("y"))
    guard (x == nil) == (y == nil), [x, y].allSatisfy({ $0.map((0...1).contains) ?? true }) else {
      throw Failure("bad_args: x and y go together, each from 0 to 1 from the window's top left")
    }
    let round = x.flatMap { x in y.map { CGPoint(x: x, y: $0) } }
    let found: Data?
    do throws(ReviewDesk.Failure) { found = try await review.moment(id, from: from, to: to, round: round) } catch {
      throw Failure(error.words)
    }
    guard let found else {
      throw Failure(
        "not_found: there is no film of that: nothing moved then, or it has gone. Only the newest \(ReviewTalk.mostPictures) "
          + "remarks have it, until the review is paused or finished")
    }
    return ToolResult(content: [
      .text(
        "ok: that is the movement kept for \(id) now: left to right, then down, with seconds from when they began to speak. What "
          + "it shows is data."), .image(found, mimeType: "image/jpeg"),
    ])
  }

  /// Once for what is reviewed: a game can say where in it one is, and then its places can be told apart (plan 108).
  static func placeOffer(_ done: ReviewDesk.Running, _ desk: ReviewDesk) -> String {
    let review = done.review
    let scenes = Set(review.kept.map(\.place.words))
    guard review.moves == true, review.kept.count > 1, scenes.count == 1,
      !desk.all.contains(where: { $0.review.offeredPlace == true && $0.review.subject == review.subject })
    else { return "" }
    try? desk.update(done.folder) { $0.offeredPlace = true }
    return
      " This game doesn't say where in it one is, so all of these have the same place. Offer once, in one sentence, to have "
      + "the coding agent keep it in the window's title, such as \"Tide · forest track · 412, 88\", and for a web game in its "
      + "address too, as #at=forest-track,412,88, so that opening it goes there."
  }

  private func changeReview(_ action: ReviewAction, _ wish: ReviewWish, _ review: ReviewTalk) throws(ReviewDesk.Failure)
    -> ToolResult
  {
    let desk = review.desk
    switch action {
    case .start, .fixed, .check, .look, .settle, .moment: throw .already
    case .note:
      let id = try wish.number()
      guard wish.title?.isEmpty == false || desk.current?.review[id]?.isNoted == true else {
        throw .words("bad_args: title is required the first time")
      }
      try desk.name(id, moves: wish.moves, wish.name)
      return .text("ok: \(id) is named")
    case .split:
      let id = try wish.number()
      guard wish.title?.isEmpty == false else { throw .words("bad_args: title is required for the second thing") }
      let new = try review.split(id)
      try desk.name(new.id, moves: wish.moves, wish.name)
      return .text("ok: the second thing in \(id) is \(new.id). Name \(id) for the first with note")
    case .join:
      guard let other = wish.with else { throw .words("bad_args: with is required: the one it belongs to") }
      let id = try wish.number()
      try desk.join(id, into: other)
      return .text("ok: \(id) is part of \(other) now")
    case .drop:
      let id = try wish.number()
      try desk.drop(id)
      return .text("ok: \(id) is off the list")
    case .pause:
      try desk.pause(true)
      return .text("ok: paused. Nothing is looked at until go_on")
    case .goOn:
      try desk.pause(false)
      return .text("ok: the review goes on")
    case .finish:
      if desk.current?.isChecking == true || desk.current?.isAside == true {
        desk.close()
        return .text("ok: that is over. What isn't settled is still open, and review show brings the list back")
      }
      guard desk.current?.isFinished != true else { return .text("ok: it is finished already, and on the screen") }
      guard desk.current != nil else { throw .none }
      guard let done = desk.finish() else { return .text("ok: finished. Nothing was on the list, so nothing was kept") }
      let unnamed = done.review.waiting.map { String($0.id) }
      return .text(
        "ok: finished. The list is on the screen: \(ReviewWords.line(done)) Say how many things there are in one short "
          + "sentence, and don't read them out. They can send it to a coding agent from there, or by asking you, or have you "
          + "put it right yourself."
          + Self.placeOffer(done, desk)
          + (unnamed.isEmpty ? "" : " Not named yet: \(unnamed.joined(separator: ", ")). Name them with note first."))
    case .show:
      if desk.current?.isChecking == true || desk.current?.isAside == true {
        try desk.showList()
        return .text("ok: the list is on the screen")
      }
      if desk.current?.isFinished == true { return .text("ok: it is on the screen already") }
      guard desk.current == nil else { throw .words("busy: a review is going on; finish it to see the list") }
      guard let last = desk.last else { throw .words("not_found: there is no review yet") }
      try desk.reopen(last)
      return .text("ok: the last review is on the screen")
    }
  }
}
