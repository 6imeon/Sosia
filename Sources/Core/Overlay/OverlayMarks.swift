import AppKit

/// Marks: pointing, highlights, drawings and notes, and how long each stays.
extension Overlay {
  // MARK: - Marks

  /// Points at an AX point. One pointer mark at a time.
  public func point(at quartz: CGPoint, label: String?) {
    guard isAwake else { return }
    marks.removeAll { $0.kind == .pointer }
    add(.pointer, MarkGeometry.dot(at: quartz, primaryHeight: primaryHeight), label: label, sticky: false)
  }

  /// Draws a box round an AX rect. It fades after 8 s unless `sticky`.
  public func highlight(_ quartz: CGRect, label: String?, sticky: Bool, tag: MarkTag? = nil) {
    guard isAwake else { return }
    add(
      .box, MarkGeometry.cocoa(quartz, primaryHeight: primaryHeight), label: label, sticky: sticky, tag: tag,
      made: "highlight")
  }

  /// Draws a shape that draws itself on, with its label written by it. It fades after 8 s unless sticky.
  public func draw(_ drawing: Drawing) {
    guard isAwake else { return }
    let h = primaryHeight
    let screen = screenFrame(near: drawing) ?? .zero
    let seed = markSerial + 1
    let strokes: [[CGPoint]]
    var labelAt: (tail: CGPoint, head: CGPoint)?
    switch drawing.shape {
    case .arrow(let head, let tail):
      let target: Drawing.Target
      switch head {
      case .point(let point): target = .point(ScreenSpace.appKit(fromAX: point, primaryHeight: h))
      case .rect(let rect): target = .rect(MarkGeometry.cocoa(rect, primaryHeight: h))
      }
      let tail = tail.map { ScreenSpace.appKit(fromAX: $0, primaryHeight: h) }
      strokes = SketchGeometry.arrow(head: target, tail: tail, screen: screen, seed: seed)
      if let shaft = strokes.first, let start = shaft.first, let end = shaft.last { labelAt = (start, end) }
    case .circle(let rect):
      strokes = SketchGeometry.circle(around: MarkGeometry.cocoa(rect, primaryHeight: h), seed: seed)
    case .underline(let rect): strokes = SketchGeometry.underline(MarkGeometry.cocoa(rect, primaryHeight: h))
    case .tick(let rect): strokes = SketchGeometry.tick(in: MarkGeometry.cocoa(rect, primaryHeight: h))
    case .cross(let rect): strokes = SketchGeometry.cross(in: MarkGeometry.cocoa(rect, primaryHeight: h))
    case .line(let points):
      strokes = SketchGeometry.line(through: points.map { ScreenSpace.appKit(fromAX: $0, primaryHeight: h) })
    case .picture(let parts):
      let picture = Picture(parts: parts.map { $0.mapped { ScreenSpace.appKit(fromAX: $0, primaryHeight: h) } })
      guard !picture.bounds.isNull else { return }
      add(
        .picture(picture), picture.bounds, label: nil, sticky: drawing.sticky, tag: drawing.tag, made: drawing.made)
      return
    }
    let sketch = Sketch(strokes: strokes, ink: drawing.ink)
    guard !sketch.bounds.isNull else { return }
    let room = MarkGeometry.haloWidth
    add(
      .sketch(sketch), sketch.bounds.insetBy(dx: -room, dy: -room), label: nil, sticky: drawing.sticky,
      tag: drawing.tag, made: drawing.made)
    guard let label = drawing.label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return }
    let (note, frame) = place(
      Note(text: label, size: .small, ink: drawing.ink), for: drawing, strokes, at: labelAt, screen: screen)
    add(.note(note), frame, label: nil, sticky: drawing.sticky, tag: drawing.tag, life: Self.markLife)
  }

  /// Where a drawing's label goes, and its lines: by the middle of a line or of an arrow between boxes, at another arrow's
  /// tail, under anything else (plan 122).
  private func place(
    _ note: Note, for drawing: Drawing, _ strokes: [[CGPoint]], at ends: (tail: CGPoint, head: CGPoint)?, screen: CGRect
  ) -> (Note, CGRect) {
    let h = primaryHeight
    var around = NoteLayout.Surroundings()
    // Off the words already there.
    around.boxes = marks.compactMap { mark in
      switch mark.kind {
      case .note, .screenNote: mark.rect
      case .pointer, .box, .sketch, .picture: nil
      }
    }
    if case .arrow = drawing.shape, let clear = drawing.labelClears {
      around.boxes += clear.boxes.map { MarkGeometry.cocoa($0, primaryHeight: h) }
      around.lines = clear.lines.map { $0.map { ScreenSpace.appKit(fromAX: $0, primaryHeight: h) } }
      return NoteLayout.beside(strokes, note, over: true, around: around, screen: screen)
    }
    // A line that ends where it began is an outline: its label goes under it.
    if case .line = drawing.shape, let line = strokes.first, let first = line.first, let last = line.last,
      hypot(first.x - last.x, first.y - last.y) > MarkGeometry.haloWidth
    {
      return NoteLayout.beside(strokes, note, over: false, around: around, screen: screen)
    }
    let size = NoteLayout.size(of: note)
    if let ends { return (note, NoteLayout.frame(size: size, atTail: ends.tail, head: ends.head, screen: screen)) }
    let bounds = Sketch(strokes: strokes, ink: note.ink).bounds
    return (note, NoteLayout.frame(size: size, under: bounds, screen: screen))
  }

  /// Writes text on the screen. It fades after 15 s unless sticky. Returns the size its words were made when the
  /// size asked for didn't fit on the screen (plan 27).
  @discardableResult
  public func write(_ writing: Writing) -> CGFloat? {
    guard isAwake else { return nil }
    let text = writing.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    let h = primaryHeight
    var written = Note(text: text, size: writing.size, ink: writing.ink, style: writing.style)
    // The screen it goes on: its words wrap within it, however big the owner asked for them (plan 27).
    let spot: CGPoint
    switch writing.place {
    case .at(let point): spot = ScreenSpace.appKit(fromAX: point, primaryHeight: h)
    case .beside(let rect), .centred(let rect), .inside(let rect, _):
      let target = MarkGeometry.cocoa(rect, primaryHeight: h)
      spot = CGPoint(x: target.midX, y: target.midY)
    }
    switch writing.place {
    case .at, .beside: break
    case .centred: (written.isCentred, written.wrap) = (true, .infinity)
    case .inside(let rect, let outline):
      (written.isCentred, written.inside) = (true, WordShape(outline: outline, size: rect.size))
    }
    let screen = screenFrame(containing: spot)
    let room = screen.insetBy(dx: NoteLayout.gap, dy: NoteLayout.gap).size
    written = NoteLayout.fitted(written, in: room)
    let size = NoteLayout.size(of: written, within: room.width)
    let frame: CGRect
    switch writing.place {
    case .at:
      frame = NoteLayout.frame(size: size, at: spot, screen: screen)
    case .beside(let rect):
      frame = NoteLayout.frame(size: size, beside: MarkGeometry.cocoa(rect, primaryHeight: h), screen: screen)
    case .centred(let rect), .inside(let rect, _):
      frame = NoteLayout.frame(size: size, centredIn: MarkGeometry.cocoa(rect, primaryHeight: h), screen: screen)
    }
    add(
      .note(written), frame, label: nil, sticky: writing.sticky,
      tag: writing.tag, made: "writing", life: Self.noteLife)
    return written.shrunk
  }

  /// Puts a note beside its anchor, or in the emptiest spot near the island (plan 24). It never covers the anchor,
  /// the island, the transcript box, the confirm row or another note. Returns where it went, or nil when asleep or
  /// the text is empty. At most `noteCap` notes show: one more replaces the oldest.
  @discardableResult
  public func note(_ request: NoteRequest) -> NotePlaced? {
    let text = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard isAwake, !text.isEmpty else { return nil }
    makeRoomForNote()
    let asked = Self.note(request, text: text)
    // The owner's size, unless it won't fit on the screen (plan 27).
    let room = noteRoom(anchor: request.anchor, display: request.display)
    var note = NoteMetrics.fitted(asked, in: room.visible.size)
    let spot = placeNote(
      size: NoteMetrics.size(of: note, within: NoteMetrics.textRoom(room.visible.size)), anchor: request.anchor,
      line: note.line, display: request.display, busy: request.busy)
    note.tone = spot.tone
    add(
      .screenNote(note),
      MarkGeometry.cocoa(spot.frame, primaryHeight: primaryHeight), label: nil, sticky: request.sticky,
      tag: request.tag, made: "note", life: NoteMetrics.life(of: text))
    return NotePlaced(
      frame: spot.frame, besideAnchor: spot.besideAnchor,
      shrunkTo: note.shrunk,
      contrast: note.look(auto: tone(of: note)).contrast)
  }

  /// At most `noteCap` notes show: the oldest goes for a new one.
  private func makeRoomForNote() {
    let notes = screenNotes.sorted { $0.serial < $1.serial }
    for old in notes.prefix(max(0, notes.count - Self.noteCap + 1)) { dropMark(old.serial) }
  }

  static func note(_ request: NoteRequest, text: String) -> ScreenNote {
    ScreenNote(
      text: text, tone: nil, anchor: request.anchor, size: request.size, line: request.line, fill: request.fill,
      ink: request.ink, style: request.style)
  }

  // MARK: - A note being written

  /// A note whose words are still coming (plan 54).
  struct WrittenNote {
    let request: NoteRequest
    /// The room found for it, Quartz points: the card grows down from its top left.
    var spot: NotePlacer.Spot
    /// Its mark, once its first word is in.
    var serial: Int?
  }

  /// Finds a place for a note before its words are known: room for a likely one. Nothing shows until its first word.
  /// Returns false when asleep.
  @discardableResult
  public func startNote(_ request: NoteRequest) -> Bool {
    guard isAwake else { return false }
    if let open = writing { endNote(open.request.tag.id) }
    let room = noteRoom(anchor: request.anchor, display: request.display)
    let size = NoteMetrics.likely(
      Self.note(request, text: ""), within: NoteMetrics.textRoom(room.visible.size))
    let spot = placeNote(
      size: size, anchor: request.anchor, line: request.line, display: request.display, busy: request.busy)
    writing = WrittenNote(request: request, spot: spot)
    return true
  }

  /// The words of the note with this id so far. Whole words show; the last may still be half one.
  public func writeNote(_ id: Int, _ text: String) {
    guard isAwake, writing?.request.tag.id == id else { return }
    setWriting(NoteText.whole(String(text.prefix(ScreenNote.limit))))
  }

  /// The note's words are all in. Returns false when there is no such note, as when it was cleared or never had words.
  @discardableResult
  public func endNote(_ id: Int, _ text: String? = nil) -> Bool {
    guard writing?.request.tag.id == id else { return false }
    if let text { setWriting(String(text.prefix(ScreenNote.limit))) }
    let serial = writing?.serial
    if let spot = writing?.spot { settle(serial, in: spot) }
    writing = nil
    guard let mark = marks.first(where: { $0.serial == serial }) else { return false }
    drawMarks()
    if !mark.sticky { fade(mark.serial, after: Self.life(of: mark)) }
    if case .screenNote(let note) = mark.kind { announce("Note: \(NoteText.spoken(note.text))") }
    return true
  }

  /// The reply was cut: a note still being written goes at once.
  public func cutNote(_ id: Int) {
    guard let open = writing, open.request.tag.id == id else { return }
    writing = nil
    guard let serial = open.serial else { return }
    dropMark(serial)
    drawMarks()
  }

  /// A finished callout smaller than the room found for it goes to the side of that room by its control.
  func settle(_ serial: Int?, in spot: NotePlacer.Spot) {
    guard spot.besideAnchor, let index = marks.firstIndex(where: { $0.serial == serial }),
      case .screenNote(let note) = marks[index].kind, let anchor = note.anchor
    else { return }
    let rect = NotePlacer.settled(marks[index].rect.size, in: spot.frame, by: anchor)
    marks[index].rect = MarkGeometry.cocoa(rect, primaryHeight: primaryHeight)
  }

  /// Puts the words on the card, and moves it if it outgrew its room and would cover something.
  private func setWriting(_ text: String) {
    guard var open = writing, !NoteText.paragraphs(text).isEmpty else { return }
    let room = noteRoom(anchor: open.request.anchor, display: open.request.display)
    let width = NoteMetrics.textRoom(room.visible.size)
    var note = NoteMetrics.fitted(Self.note(open.request, text: text), in: room.visible.size)
    let size = NoteMetrics.size(of: note, within: width)
    // Its display may have gone before its first word.
    if !NotePlacer.holds(open.spot.frame, size) || !room.visible.intersects(open.spot.frame) {
      let more = NoteMetrics.grown(size, from: open.spot.frame.size, font: NoteMetrics.font(of: note))
      let now = MarkGeometry.cocoa(open.spot.frame, primaryHeight: primaryHeight)
      let again = placeNote(
        size: more, anchor: open.request.anchor, line: note.line, display: open.request.display,
        busy: open.request.busy, stay: (open.serial, now))
      open.spot = NotePlacer.Spot(
        frame: again.frame, besideAnchor: again.besideAnchor,
        // It keeps its colour while it is written, wherever it goes.
        tone: open.serial == nil ? again.tone : open.spot.tone)
    }
    note.tone = open.spot.tone
    let rect = MarkGeometry.cocoa(CGRect(origin: open.spot.frame.origin, size: size), primaryHeight: primaryHeight)
    if let serial = open.serial {
      // Cleared or replaced while it was being written: it stays gone.
      guard let index = marks.firstIndex(where: { $0.serial == serial }) else {
        writing = nil
        return
      }
      marks[index].kind = .screenNote(note)
      marks[index].rect = rect
      writing = open
      drawMarks()
    } else {
      makeRoomForNote()
      open.serial = markSerial + 1
      writing = open
      // It fades, if it does, once it is finished.
      add(.screenNote(note), rect, label: nil, sticky: true, tag: open.request.tag, made: "note")
      if !open.request.sticky, let index = marks.firstIndex(where: { $0.serial == open.serial }) {
        marks[index].sticky = false
      }
    }
  }

  /// The screen a note will go on (AppKit) and its room there (Quartz points): the visible frame, less a small
  /// margin. On its anchor's screen, else the display asked for, else the active one.
  func noteRoom(anchor: CGRect?, display: CGRect?) -> (screen: CGRect, visible: CGRect) {
    let h = primaryHeight
    let centre = (anchor ?? display).map {
      ScreenSpace.appKit(fromAX: CGPoint(x: $0.midX, y: $0.midY), primaryHeight: h)
    }
    let screenFrame = centre.map { screenFrame(containing: $0) } ?? activeScreenFrame ?? .zero
    let screen = NSScreen.screens.first { $0.frame == screenFrame }
    let visible = ScreenSpace.ax(
      fromAppKit: (screen?.visibleFrame ?? screenFrame).insetBy(dx: NoteLayout.gap, dy: NoteLayout.gap),
      primaryHeight: h)
    return (screenFrame, visible)
  }

  /// Where a note of `size` goes, Quartz points: on its anchor's screen, else the display asked for, else the active
  /// one; clear of its anchor, the island, the transcript box, the confirm row and its target, and the other notes.
  /// `stay` is where a rewritten note is now, AppKit points; that note is left out of the others. `forReply`: it is
  /// the reply's own note, which also keeps off what the notes and highlights are about.
  func placeNote(
    size: CGSize, anchor: CGRect?, line: Bool = false, display: CGRect?, busy: BusyMap?,
    stay: (serial: Int?, rect: CGRect)? = nil, leaving serial: Int? = nil, forReply: Bool = false,
    leavingWidget: Int? = nil
  ) -> NotePlacer.Spot {
    let h = primaryHeight
    let (screenFrame, visible) = noteRoom(anchor: anchor, display: display)
    var keepOut: [CGRect] = screenNotes.filter { $0.serial != stay?.serial && $0.serial != serial }.map { mark in
      // A note being written holds the room found for it.
      guard let open = writing, open.serial == mark.serial else { return mark.rect }
      return MarkGeometry.cocoa(open.spot.frame, primaryHeight: primaryHeight)
    }
    if forReply {
      keepOut += marks.compactMap { mark in
        if case .screenNote(let note) = mark.kind {
          return note.anchor.map { MarkGeometry.cocoa($0, primaryHeight: h) }
        }
        return mark.rect
      }
    } else if let reply = replyNote?.frame(primaryHeight: h) {
      keepOut.append(MarkGeometry.cocoa(reply, primaryHeight: h))
    }
    keepOut += widgets.filter { $0.id != leavingWidget }.compactMap(\.box)
    var home = CGPoint(x: visible.midX, y: visible.minY)
    if let active = activeScreen {
      // The whole island and its card, orb included, though only the pill and the card take clicks.
      let group = islandFrame(on: active)
      keepOut.append(group)
      if active.frame == screenFrame {
        home = ScreenSpace.ax(fromAppKit: CGPoint(x: group.midX, y: group.minY - 12), primaryHeight: h)
      }
    }
    if transcriptShown, let panel = transcriptPanel, panel.isVisible { keepOut.append(panel.frame) }
    if let panel = confirmPanel { keepOut.append(panel.frame) }
    if let confirmTarget { keepOut.append(confirmTarget) }
    return NotePlacer.place(
      size: size, anchor: anchor, line: line, home: home, visible: visible,
      keepOut: keepOut.map { ScreenSpace.ax(fromAppKit: $0, primaryHeight: h) }, busy: busy,
      stay: stay.map { ScreenSpace.ax(fromAppKit: $0.rect, primaryHeight: h) })
  }

  var screenNotes: [Mark] { marks.filter(\.isScreenNote) }

  /// The frame of the screen an AppKit point is on, else the active screen's.
  private func screenFrame(containing point: CGPoint) -> CGRect {
    // Inclusive of the top and right edges: a point at a screen's top (AX y = 0) belongs to it.
    let within = { (frame: CGRect) in
      point.x >= frame.minX && point.x <= frame.maxX && point.y >= frame.minY && point.y <= frame.maxY
    }
    return NSScreen.screens.first { within($0.frame) }?.frame ?? activeScreenFrame ?? .zero
  }

  /// The screen a drawing is mostly on: the one holding its first point.
  private func screenFrame(near drawing: Drawing) -> CGRect? {
    let first: CGPoint
    switch drawing.shape {
    case .arrow(.point(let point), _): first = point
    case .arrow(.rect(let rect), _), .circle(let rect), .underline(let rect), .tick(let rect), .cross(let rect):
      first = CGPoint(x: rect.midX, y: rect.midY)
    case .picture(let parts):
      guard let point = parts.first?.lines.first?.first else { return nil }
      first = point
    case .line(let points):
      guard let point = points.first else { return nil }
      first = point
    }
    return screenFrame(containing: ScreenSpace.appKit(fromAX: first, primaryHeight: primaryHeight))
  }

  public func clearMarks() {
    marks = []
    writing = nil
    fades.values.forEach { $0.cancel() }
    fades = [:]
    frameTimers.values.forEach { $0.task.cancel() }
    frameTimers = [:]
    drawMarks()
  }

  /// Changes marks the tools made, by id or name, all or nothing (plan 14). Only what is named changes; the rest
  /// stays as it is. `busy` are maps of the screens notes may be moved onto, for placing them in quiet space.
  public func changeMarks(_ changes: [MarkChange], busy: [BusyMap] = []) -> MarkReport {
    let outcome = MarkEditor.apply(
      changes, to: marks, screens: NSScreen.screens.map(\.frame), visible: NSScreen.screens.map(\.visibleFrame),
      primaryHeight: primaryHeight,
      keepTo: keepMarksTo.map { ScreenSpace.appKit(fromAX: $0, primaryHeight: primaryHeight) })
    guard outcome.report.missing.isEmpty else { return outcome.report }
    let left = Set(outcome.marks.map(\.serial))
    for (serial, timer) in fades where !left.contains(serial) {
      timer.cancel()
      fades[serial] = nil
    }
    for (serial, timer) in frameTimers where !left.contains(serial) {
      timer.task.cancel()
      frameTimers[serial] = nil
    }
    marks = outcome.marks
    var report = outcome.report
    let crowded = replaceRewrittenNotes(outcome.touched, retargeted: Set(outcome.retargeted), busy: busy)
    report.notes += crowded.map { "\(MarkTag.word($0)) found no room near its new target; it has a long line to it" }
    outcome.reshaped.forEach(showFrame)
    drawMarks()
    // A changed mark that fades gets its full time again, so the change is seen; a pinned one stops fading.
    for serial in outcome.touched {
      guard let mark = marks.first(where: { $0.serial == serial }) else { continue }
      if mark.sticky {
        fades.removeValue(forKey: serial)?.cancel()
      } else {
        fade(serial, after: Self.life(of: mark))
      }
    }
    return report
  }

  /// A rewritten note grew or shrank from its top-left: it stays there if that is still clear of its anchor and of
  /// Sosia's own things, else it is placed again. A note with a new target is placed again near it (plan 25).
  /// Returns the ids of moved notes that found no room near their new target.
  private func replaceRewrittenNotes(_ touched: [Int], retargeted: Set<Int>, busy: [BusyMap]) -> [Int] {
    var crowded: [Int] = []
    for index in marks.indices where touched.contains(marks[index].serial) {
      guard case .screenNote(var note) = marks[index].kind else { continue }
      let serial = marks[index].serial
      let rect = marks[index].rect
      let moving = retargeted.contains(serial)
      // A moved note looks for quiet space by its new target, and takes the tone of what is behind it there.
      let map = note.anchor.flatMap { anchor in
        busy.first { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) }
      }
      let spot = placeNote(
        size: rect.size, anchor: note.anchor, line: note.line,
        display: ScreenSpace.ax(fromAppKit: rect, primaryHeight: primaryHeight), busy: moving ? map : nil,
        stay: moving ? nil : (serial, rect), leaving: serial)
      marks[index].rect = MarkGeometry.cocoa(spot.frame, primaryHeight: primaryHeight)
      if moving, let tone = spot.tone {
        note.tone = tone
        marks[index].kind = .screenNote(note)
      }
      if moving, !spot.besideAnchor, let id = marks[index].tag?.id { crowded.append(id) }
    }
    return crowded
  }

  /// Shows the dashed frame round a mark Sosia just moved, resized or rewrote, once it has glided there, for 900 ms
  /// (plan 25). The frame shows while its entry holds `true`.
  private func showFrame(_ serial: Int) {
    frameTimers[serial]?.task.cancel()
    let glide = model.display.reduceMotion ? Duration.zero : .seconds(Tokens.Time.glide)
    let task = Task { [weak self] in
      guard (try? await Task.sleep(for: glide)) != nil, let self else { return }
      self.frameTimers[serial]?.shown = true
      self.drawMarks()
      guard (try? await Task.sleep(for: Tokens.Callout.frameShown)) != nil else { return }
      self.frameTimers[serial] = nil
      self.drawMarks()
    }
    frameTimers[serial] = (task, false)
  }

  /// How long a mark stays when it isn't sticky: words longer, for reading.
  private static func life(of mark: Mark) -> Duration {
    if case .screenNote(let note) = mark.kind { return NoteMetrics.life(of: note.text) }
    return mark.made == "writing" ? noteLife : markLife
  }

  private func add(
    _ kind: Mark.Kind, _ rect: CGRect, label: String?, sticky: Bool, tag: MarkTag? = nil, made: String? = nil,
    life: Duration = markLife
  ) {
    markSerial += 1
    let serial = markSerial
    marks.append(Mark(serial: serial, kind: kind, rect: rect, label: label, sticky: sticky, tag: tag, made: made))
    drawMarks()
    if !sticky { fade(serial, after: life) }
  }

  /// Removes the mark after `life`. A mark has one timer: a new one replaces the old.
  private func fade(_ serial: Int, after life: Duration) {
    fades[serial]?.cancel()
    fades[serial] = Task { [weak self] in
      guard (try? await Task.sleep(for: life)) != nil else { return }
      self?.removeMark(serial)
    }
  }

  private func removeMark(_ serial: Int) {
    fades[serial] = nil
    let before = marks.count
    marks.removeAll { $0.serial == serial && !$0.sticky }
    if marks.count != before { drawMarks() }
  }

  /// Takes a mark away, sticky or not, without drawing.
  func dropMark(_ serial: Int) {
    marks.removeAll { $0.serial == serial }
    fades.removeValue(forKey: serial)?.cancel()
  }

  /// The owner's click on a note's close button.
  private func closeNote(_ serial: Int) {
    guard let mark = marks.first(where: { $0.serial == serial }) else { return }
    dropMark(serial)
    drawMarks()
    if let id = mark.tag?.id { onNoteClosed?(id) }
  }

  func drawMarks() {
    syncNotes()
    let staged = marks.filter { !$0.isScreenNote }
    // Callouts' lines, note to target, and the frames round marks just changed: AppKit points.
    let callouts: [(serial: Int, note: CGRect, target: CGRect, look: NoteLook)] = screenNotes.compactMap { mark in
      guard case .screenNote(let note) = mark.kind, note.line, let anchor = note.anchor else { return nil }
      return (
        // From the card as it is now, which may still be growing.
        mark.serial, notePanels[mark.serial]?.box ?? mark.rect,
        MarkGeometry.cocoa(anchor, primaryHeight: primaryHeight),
        note.look(auto: tone(of: note))
      )
    }
    let changed = marks.filter { frameTimers[$0.serial]?.shown == true }
    for stage in stages {
      let view = stage.view.marks
      view.reduceMotion = model.display.reduceMotion
      view.show(MarkGeometry.local(staged, on: stage.frame, of: stages.map(\.frame)))
      let (dx, dy) = (-stage.frame.minX, -stage.frame.minY)
      var lines: [Int: CalloutLine.Drawn] = [:]
      for callout in callouts where stage.frame.intersects(callout.note.union(callout.target)) {
        let path = CalloutLine.path(
          from: callout.note.offsetBy(dx: dx, dy: dy), to: callout.target.offsetBy(dx: dx, dy: dy))
        if let path { lines[callout.serial] = CalloutLine.Drawn(path: path, look: callout.look) }
      }
      view.showLines(lines)
      var frames: [Int: CGRect] = [:]
      for mark in changed where mark.rect.intersects(stage.frame) {
        frames[mark.serial] = mark.rect.offsetBy(dx: dx, dy: dy)
      }
      view.showFrames(frames)
    }
  }

  /// A note's tone: from the screen behind it, or the theme's when Sosia couldn't see the screen.
  func tone(of note: ScreenNote) -> NoteTone { note.tone ?? (model.theme.isNight ? .dark : .light) }

  /// Keeps one panel per note mark: new notes write themselves, changed ones follow, gone ones fade out.
  func syncNotes() {
    let notes = screenNotes
    let keep = Set(notes.map(\.serial))
    for (serial, panel) in notePanels where !keep.contains(serial) {
      panel.close()
      notePanels[serial] = nil
    }
    var shown: [ShownNote] = []
    for mark in notes {
      guard case .screenNote(let note) = mark.kind else { continue }
      let serial = mark.serial
      let panel: NotePanel
      if let old = notePanels[serial] {
        panel = old
      } else {
        panel = takeSpareNote { [weak self] in self?.closeNote(serial) }
        notePanels[serial] = panel
      }
      let isOpen = writing?.serial == serial
      let centre = CGPoint(x: mark.rect.midX, y: mark.rect.midY)
      let room = noteRoom(
        anchor: nil,
        display: ScreenSpace.ax(
          fromAppKit: CGRect(origin: centre, size: .zero), primaryHeight: primaryHeight))
      panel.show(
        NoteCard.Content(
          note: note, look: note.look(auto: tone(of: note)), room: NoteMetrics.textRoom(room.visible.size),
          isOpen: isOpen, theme: noteTheme, display: model.display),
        at: CGPoint(x: mark.rect.minX, y: mark.rect.maxY), size: mark.rect.size, on: room.screen)
      // The model hears of a note once it is finished.
      if isOpen { continue }
      if let tag = mark.tag {
        let frame = ScreenSpace.ax(fromAppKit: mark.rect, primaryHeight: primaryHeight)
        shown.append(ShownNote(id: tag.id, name: tag.name, text: note.text, frame: frame, style: mark.styleSummary))
      }
    }
    if shown != shownNotes {
      shownNotes = shown
      onNotesChanged?(shown)
    }
    pace()
    if isAwake { pointerMoved() }
  }

  /// The colours of a note's light, the pill's and the spark: the orb's by day, as they are drawn over the screen.
  var noteTheme: Theme { Theme.day.tinted(orbColour) }

  /// The panel made ahead of time, or a new one.
  func takeSpareNote(onClose: @escaping () -> Void) -> NotePanel {
    let panel = spareNote ?? NotePanel()
    spareNote = nil
    panel.card.close.onClose = onClose
    readySpareNote()
    return panel
  }

  /// Makes the next note's panel once this one is up.
  func readySpareNote() {
    Task { [weak self] in
      guard let self, self.isAwake, self.spareNote == nil else { return }
      let spare = NotePanel()
      spare.standBy()
      self.spareNote = spare
    }
  }

  /// Moves the notes still writing themselves on by a frame. A callout's line follows its card.
  func stepNotes(dt: Double) {
    var grew = false
    var finished = false
    for (serial, panel) in notePanels where !panel.card.isDone {
      if panel.card.step(dt: dt), marks.contains(where: { $0.serial == serial && $0.isCallout }) { grew = true }
      finished = finished || panel.card.isDone
    }
    if let card = replyNote?.panel?.card, !card.isDone {
      card.step(dt: dt)
      finished = finished || card.isDone
    }
    if grew { drawMarks() }
    if finished {
      pace()
      // The pointer may already be over it: from now it takes clicks.
      if isAwake { pointerMoved() }
    }
  }

  /// Every note on screen, the reply's among them.
  var openPanels: [NotePanel] { notePanels.values + [replyNote?.panel].compactMap { $0 } }

  /// The frame clock's speed: full while anything moves quickly.
  func pace() {
    clock.slow = (model.phase == .waiting || model.dozing) && openPanels.allSatisfy(\.card.isDone)
  }
}
