import AppKit

/// A message of Sosia's reply, shown on the screen rather than spoken (plans 19 and 56). Holds what was said: never
/// log it.
nonisolated public struct ShownReply: Sendable, Equatable {
  /// Each message has its own number, so one that has gone or was closed is known if it comes again.
  public var id: Int
  /// Its words so far.
  public var text: String
  /// Its words are all in.
  public var isDone: Bool
  /// It asks something, and Sosia waits for the answer.
  public var asks: Bool

  public init(id: Int, text: String, isDone: Bool = false, asks: Bool = false) {
    self.id = id
    self.text = text
    self.isDone = isDone
    self.asks = asks
  }

  /// What the note shows: whole words only until they are all in, and cut at the limit.
  var words: String {
    let limit = Tokens.Reply.limit
    guard text.count <= limit else { return NoteText.whole(String(text.prefix(limit))) + "…" }
    return isDone ? text : NoteText.whole(text)
  }
}

/// Room found for a reply, and the map it was found with, for when something has taken it since.
struct ReplyRoom {
  var spot: NotePlacer.Spot
  var map: BusyMap?
}

/// The note a reply is shown in. Not a mark: the model isn't told of it, and clearing the marks leaves it.
final class ReplyNote {
  var reply: ShownReply
  /// The room found for it, Quartz points; nil until Sosia knows where the screen is quiet.
  var spot: NotePlacer.Spot?
  /// Where the screen was busy when it was placed.
  var map: BusyMap?
  /// Counts the looks for its room, so an answer about a screen that has gone is dropped.
  var looks = 0
  /// Its panel, from its first whole word on.
  var panel: NotePanel?

  init(_ reply: ShownReply) { self.reply = reply }

  /// What other notes keep clear of, Quartz points: the room it may grow into while it is written, then the note.
  func frame(primaryHeight: CGFloat) -> CGRect? {
    guard let panel, reply.isDone else { return spot?.frame }
    return ScreenSpace.ax(fromAppKit: panel.box, primaryHeight: primaryHeight)
  }
}

extension Overlay {
  /// Shows the reply's message in a note where there's room, or takes it away with nil (plan 56). The spark leaves on
  /// the first letters; the note opens on the first whole word and never waits for the spark.
  public func showReply(_ reply: ShownReply?) {
    guard let reply, isAwake, !model.dozing else {
      endReply(flyingHome: true)
      return
    }
    guard reply.id != closedReply else { return }
    if let note = replyNote {
      if note.reply.id != reply.id, let spot = note.spot {
        // The next message may be longer, and a note may have come up beside the last one.
        note.spot = room(busy: note.map, stay: spot)
      }
      note.reply = reply
      writeReply(note)
      replyChanged()
    } else {
      let note = ReplyNote(reply)
      replyNote = note
      findRoom(for: note)
    }
  }

  /// The pill's word and light follow the reply.
  private func replyChanged() {
    let replying = replyNote.map { !$0.reply.isDone } ?? false
    let asking = replyNote?.reply.asks ?? false
    guard replying != model.replying || asking != model.asking else { return }
    model.replying = replying
    model.asking = asking
    lightPill()
    layoutIsland()
  }

  /// Takes the reply away. `flyingHome`: it shrinks and the spark goes back to the orb; else it only fades.
  func endReply(flyingHome: Bool) {
    guard let note = replyNote else { return }
    replyNote = nil
    let home = flyingHome && !model.display.reduceMotion
    if let panel = note.panel {
      panel.close(shrinking: home)
      if home, let orbCentre { flySpark(from: landing(in: panel.corner), to: orbCentre, over: Tokens.Reply.flightHome) }
    }
    replyChanged()
    pace()
  }

  /// The owner's click on its close button: that message stays closed.
  private func closeReply() {
    closedReply = replyNote?.reply.id
    endReply(flyingHome: true)
  }

  // MARK: - Its place

  /// The bar's screen, Quartz points.
  private var barScreen: CGRect? {
    activeScreenFrame.map { ScreenSpace.ax(fromAppKit: $0, primaryHeight: primaryHeight) }
  }

  /// Finds room for the reply while the model thinks, so its first word waits for nothing.
  public func readyReply() {
    replyRoom = nil
    replyRoomLooks += 1
    guard isAwake, model.quiet, let quietSpace, let screen = barScreen else { return }
    let look = replyRoomLooks
    Task { [weak self] in
      let map = await quietSpace(screen)
      guard let self, self.isAwake, look == self.replyRoomLooks else { return }
      self.replyRoom = ReplyRoom(spot: self.room(busy: map), map: map)
    }
  }

  /// Opens the note where room was found ahead, or asks where the screen is quiet and goes ahead without the answer
  /// if it takes too long.
  private func findRoom(for note: ReplyNote) {
    if let ready = replyRoom, screenHolds() {
      replyRoom = nil
      // It moves only if something has come up there since.
      return place(note, at: room(busy: ready.map, stay: ready.spot), map: ready.map)
    }
    guard let quietSpace, let screen = barScreen else { return place(note, at: room(busy: nil), map: nil) }
    note.looks += 1
    let look = note.looks
    let late = Task { [weak self] in
      guard (try? await Task.sleep(for: Tokens.Reply.mapWait)) != nil else { return }
      self?.found(nil, for: note, look: look)
    }
    Task { [weak self] in
      let map = await quietSpace(screen)
      late.cancel()
      self?.found(map, for: note, look: look)
    }
  }

  private func found(_ map: BusyMap?, for note: ReplyNote, look: Int) {
    guard note.spot == nil, note.looks == look else { return }
    place(note, at: room(busy: map), map: map)
  }

  /// Room for a likely reply on the bar's screen; `stay` is where it is or would be, kept if it is still free.
  private func room(busy: BusyMap?, stay: NotePlacer.Spot? = nil, size: CGSize? = nil) -> NotePlacer.Spot {
    let likely = {
      NoteMetrics.likely(
        ScreenNote(text: ""),
        within: NoteMetrics.textRoom(self.noteRoom(anchor: nil, display: self.barScreen).visible.size))
    }
    return placeNote(
      size: size ?? stay?.frame.size ?? likely(), anchor: nil, display: barScreen, busy: busy,
      stay: stay.map { (nil, MarkGeometry.cocoa($0.frame, primaryHeight: primaryHeight)) }, forReply: true)
  }

  /// The screens changed: its room may have gone, so it finds another.
  func replaceReply() {
    replyRoom = nil
    replyRoomLooks += 1
    guard let note = replyNote else { return }
    note.spot = nil
    findRoom(for: note)
  }

  private func place(_ note: ReplyNote, at spot: NotePlacer.Spot, map: BusyMap?) {
    guard replyNote === note else { return }
    note.spot = spot
    note.map = map
    let isNew = note.panel == nil
    writeReply(note)
    // The words go to the screen now; the spark and the pill can be a moment behind them.
    CATransaction.flush()
    if isNew, !model.display.reduceMotion, let orbCentre {
      let corner = ScreenSpace.appKit(fromAX: spot.frame.origin, primaryHeight: primaryHeight)
      flySpark(from: orbCentre, to: landing(in: corner), over: Tokens.Reply.flight)
    }
    replyChanged()
  }

  // MARK: - Its words

  private func writeReply(_ note: ReplyNote) {
    guard let spot = note.spot, let screen = activeScreenFrame else { return }
    let words = note.reply.words
    guard !NoteText.paragraphs(words).isEmpty else { return }
    let room = noteRoom(anchor: nil, display: barScreen)
    let drawn = NoteMetrics.fitted(ScreenNote(text: words, tone: spot.tone), in: room.visible.size)
    let width = NoteMetrics.textRoom(room.visible.size)
    let size = NoteMetrics.size(of: drawn, within: width)
    if !NotePlacer.holds(spot.frame, size) {
      let grown = NoteMetrics.grown(size, from: spot.frame.size, font: NoteMetrics.font(of: drawn))
      note.spot = NotePlacer.Spot(
        frame: self.room(busy: note.map, stay: spot, size: grown).frame, besideAnchor: false, tone: spot.tone)
    }
    let corner = ScreenSpace.appKit(fromAX: note.spot?.frame.origin ?? spot.frame.origin, primaryHeight: primaryHeight)
    let panel = note.panel ?? takeSpareNote { [weak self] in self?.closeReply() }
    note.panel = panel
    panel.show(
      NoteCard.Content(
        note: drawn, look: drawn.look(auto: tone(of: drawn)), room: width, isOpen: !note.reply.isDone,
        asks: note.reply.asks, theme: noteTheme, display: model.display),
      at: corner, size: size, on: screen)
    pace()
    pointerMoved()
  }

  /// Draws it again after the display settings changed.
  func redrawReply() {
    if let replyNote { writeReply(replyNote) }
  }

  // MARK: - The spark

  /// Where the spark lands in, or leaves, a note with this top-left corner (AppKit).
  private func landing(in corner: CGPoint) -> CGPoint {
    CGPoint(x: corner.x + Tokens.Reply.landing.x, y: corner.y - Tokens.Reply.landing.y)
  }

  private func flySpark(from start: CGPoint, to end: CGPoint, over seconds: Double) {
    guard let stage = activeStage, let layer = stage.view.layer else { return }
    let local = { (point: CGPoint) in CGPoint(x: point.x - stage.frame.minX, y: point.y - stage.frame.minY) }
    Spark.fly(Spark.path(from: local(start), to: local(end)), over: seconds, in: layer, theme: noteTheme)
  }
}
