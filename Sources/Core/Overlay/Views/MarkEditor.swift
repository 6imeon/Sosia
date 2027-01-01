import AppKit

/// Who a mark belongs to: the id the tools gave it, and the name of the picture it is part of, such as "clock"
/// (docs/research/marks-and-media.md §1.3).
nonisolated public struct MarkTag: Sendable, Equatable {
  public let id: Int
  public let name: String?

  public init(id: Int, name: String? = nil) {
    self.id = id
    self.name = name
  }

  /// The id as the model sees it: m4.
  public static func word(_ id: Int) -> String { "m\(id)" }
}

/// One change to marks already on the screen.
nonisolated public struct MarkChange: Sendable, Equatable {
  public enum Target: Sendable, Equatable, CustomStringConvertible {
    case id(Int)
    /// Every mark with this name, in any case.
    case name(String)

    public var description: String {
      switch self {
      case .id(let id): MarkTag.word(id)
      case .name(let name): "“\(name)”"
      }
    }

    /// Whether a listed mark is one this target names.
    public func names(_ mark: MarkSummary) -> Bool {
      switch self {
      case .id(let id): mark.id == id
      case .name(let name): mark.name.map { $0.caseInsensitiveCompare(name) == .orderedSame } ?? false
      }
    }
  }

  public var target: Target
  /// A drawing's or writing's colour, or a note's card (plan 27).
  public var ink: Ink?
  /// A note's or writing's words' colour (plan 27).
  public var textInk: Ink?
  /// A note's colours go back to the screen's choice (plan 27).
  public var autoColour: Bool
  /// New words for a writing, a note, or a drawing's label.
  public var text: String?
  /// A size word; it clears a size in points.
  public var size: Writing.Size?
  /// A font, bold, italic or a size in points for a note's or writing's words (plan 27).
  public var style: MarkTextStyle?
  /// How far to move it, in Quartz points: x to the right, y down.
  public var move: CGVector?
  /// A new target, in Quartz points (plan 25): a note is placed again near it, a writing centred on it, a
  /// highlight takes it, anything else moves its centre there.
  public var to: CGRect?
  /// How many times as big a drawing or picture becomes, its words with it (plan 97).
  public var scale: CGFloat?
  public var sticky: Bool?
  public var remove: Bool

  public init(
    _ target: Target, ink: Ink? = nil, textInk: Ink? = nil, autoColour: Bool = false, text: String? = nil,
    size: Writing.Size? = nil, style: MarkTextStyle? = nil, move: CGVector? = nil, to: CGRect? = nil,
    scale: CGFloat? = nil, sticky: Bool? = nil, remove: Bool = false
  ) {
    self.to = to
    self.scale = scale
    self.target = target
    self.ink = ink
    self.textInk = textInk
    self.autoColour = autoColour
    self.style = style.flatMap { $0.isDefault ? nil : $0 }
    self.text = text.map { String($0.prefix(ScreenNote.limit)) }
    self.size = size
    self.move = move
    self.sticky = sticky
    self.remove = remove
  }
}

/// One mark the tools made, as the model is told about it.
nonisolated public struct MarkSummary: Sendable, Equatable {
  public let id: Int
  public let name: String?
  /// "circle", "writing", "highlight" and so on.
  public let made: String
  /// A writing's words, or a drawing's label.
  public let text: String?
  public let ink: Ink?
  public let sticky: Bool
  /// A note's or writing's own colours and font, when the owner chose them: "card #FFD60A, Georgia bold" (plan 27).
  public let style: String?

  public init(
    id: Int, name: String?, made: String, text: String?, ink: Ink?, sticky: Bool, style: String? = nil
  ) {
    self.id = id
    self.name = name
    self.made = made
    self.text = text
    self.ink = ink
    self.sticky = sticky
    self.style = style
  }
}

/// What `changeMarks` did.
nonisolated public struct MarkReport: Sendable, Equatable {
  /// Targets that matched nothing: when there are any, nothing was changed.
  public var missing: [MarkChange.Target] = []
  /// Parts of a change that didn't apply, such as words for a drawing without a label.
  public var notes: [String] = []
  /// Everything now on screen that the tools made.
  public var marks: [MarkSummary] = []
  /// Targets a move or resize would have taken off the one screen Sosia is limited to (plan 28): when there are
  /// any, nothing was changed.
  public var outside: [MarkChange.Target] = []

  public init(
    missing: [MarkChange.Target] = [], notes: [String] = [], marks: [MarkSummary] = [],
    outside: [MarkChange.Target] = []
  ) {
    self.missing = missing
    self.notes = notes
    self.marks = marks
    self.outside = outside
  }
}

/// Applies changes to marks. Pure, so it is tested without a display.
nonisolated enum MarkEditor {
  struct Outcome: Equatable {
    var marks: [Mark]
    var report: MarkReport
    /// Marks that changed and are still there: their fade timers start again, or stop if they are now sticky.
    var touched: [Int] = []
    /// Notes with a new anchor, to be placed again near it.
    var retargeted: [Int] = []
    /// Marks moved, resized or rewritten, which show the dashed frame; not those only recoloured or pinned.
    var reshaped: [Int] = []
  }

  /// Every change, in order; or none at all if any change aims at nothing. `screens` (AppKit) keep re-sized words
  /// on the screen they were on, and `visible` are those screens' visible frames, in the same order, which a
  /// resized note must fit; `primaryHeight` turns a change's `to` into AppKit points. With `keepTo` (AppKit), the one
  /// screen Sosia is limited to (plan 28), a change that would leave a mark's middle off it changes nothing.
  static func apply(
    _ changes: [MarkChange], to marks: [Mark], screens: [CGRect] = [], visible: [CGRect] = [],
    primaryHeight: CGFloat = 0, keepTo: CGRect? = nil
  ) -> Outcome {
    let original = marks
    let missing = changes.map(\.target).filter { target in !marks.contains { matches($0, target) } }
    guard missing.isEmpty else {
      return Outcome(marks: marks, report: MarkReport(missing: missing, marks: list(marks)))
    }
    var marks = marks
    var notes: [String] = []
    var touched: [Int] = []
    var retargeted: [Int] = []
    var reshaped: [Int] = []
    for change in changes {
      guard marks.contains(where: { matches($0, change.target) }) else {
        notes.append("\(change.target) was removed earlier in this change")
        continue
      }
      if change.remove {
        marks.removeAll { matches($0, change.target) }
        continue
      }
      var wrote = false
      var recoloured = false
      var kept = false
      // Several marks under one id or name, such as a drawing and its label, move onto a target together: by the
      // offset that centres them all on it.
      let group = marks.filter { matches($0, change.target) && !$0.isScreenNote }
      let together: CGVector? = change.to.flatMap { to in
        guard group.count > 1, let first = group.first else { return nil }
        let bounds = group.dropFirst().reduce(first.rect) { $0.union($1.rect) }
        let target = ScreenSpace.appKit(fromAX: to, primaryHeight: primaryHeight)
        return CGVector(dx: target.midX - bounds.midX, dy: target.midY - bounds.midY)
      }
      for index in marks.indices where matches(marks[index], change.target) {
        var mark = marks[index]
        var rewritten = false
        if change.ink != nil || change.textInk != nil || change.autoColour {
          if mark.recoloured(change.ink, text: change.textInk, auto: change.autoColour) {
            recoloured = true
          } else {
            kept = true
          }
        }
        if change.text != nil || change.size != nil || change.style != nil,
          mark.rewritten(change.text, size: change.size, style: change.style, screens: screens, visible: visible)
        {
          wrote = change.text != nil || wrote
          rewritten = true
        }
        if let scale = change.scale, let first = group.first {
          // Every part of one picture grows from the same middle, so they stay together.
          let bounds = group.dropFirst().reduce(first.rect) { $0.union($1.rect) }
          mark = mark.scaled(by: scale, from: CGPoint(x: bounds.midX, y: bounds.midY))
        }
        if let move = change.move { mark = mark.offsetBy(dx: move.dx, dy: -move.dy) }
        if let to = change.to {
          if let together, !mark.isScreenNote {
            mark = mark.offsetBy(dx: together.dx, dy: together.dy)
          } else {
            mark = mark.moved(to: to, primaryHeight: primaryHeight, screens: screens)
          }
          if mark.isScreenNote { retargeted.append(mark.serial) }
        }
        if let sticky = change.sticky { mark.sticky = sticky }
        if mark != marks[index] { touched.append(mark.serial) }
        if rewritten || mark.rect != marks[index].rect || mark.isScreenNote && change.to != nil {
          reshaped.append(mark.serial)
        }
        marks[index] = mark
      }
      if change.text != nil, !wrote {
        notes.append("\(change.target) has no words to change; write them as a new mark with the same name")
      }
      notes += Self.styleNotes(change, marks.filter { matches($0, change.target) }, kept: kept && !recoloured)
    }
    if let keepTo {
      let before = Dictionary(original.map { ($0.serial, $0.rect) }, uniquingKeysWith: { first, _ in first })
      let off = marks.filter { mark in
        mark.rect != before[mark.serial] && !keepTo.contains(CGPoint(x: mark.rect.midX, y: mark.rect.midY))
      }
      let targets = changes.map(\.target).filter { target in off.contains { matches($0, target) } }
      if !targets.isEmpty {
        return Outcome(marks: original, report: MarkReport(marks: list(original), outside: targets))
      }
    }
    let left = Set(marks.map(\.serial))
    return Outcome(
      marks: marks, report: MarkReport(notes: notes, marks: list(marks)), touched: touched.filter(left.contains),
      retargeted: retargeted.filter(left.contains), reshaped: reshaped.filter(left.contains))
  }

  /// What a change to a mark's colours, size or font did that the model should know (plan 27): words hard to read
  /// on their card, words made smaller to fit the screen, a mark that can't take a size or font, and one that kept
  /// its colour (`kept`).
  static func styleNotes(_ change: MarkChange, _ marks: [Mark], kept: Bool = false) -> [String] {
    let target = change.target
    var notes: [String] = []
    let resized = change.text != nil || change.size != nil || change.style != nil
    for mark in marks {
      switch mark.kind {
      case .screenNote(let note):
        if change.ink != nil || change.textInk != nil, note.fill != nil || note.ink != nil {
          let contrast = note.look(auto: note.tone ?? .light).contrast
          if contrast < NoteLook.lowContrast {
            notes.append("\(target): " + NotePlaced.hardToReadWords(NoteLook.ratio(contrast)))
          }
        }
        if resized, let shrunk = note.shrunk { notes.append("\(target): " + NotePlaced.shrunkWords(shrunk)) }
      case .note(let note):
        if resized, note.inside == nil, let shrunk = note.shrunk {
          notes.append("\(target): " + NotePlaced.shrunkWords(shrunk))
        }
      case .box, .pointer, .sketch, .picture: break
      }
    }
    if change.size != nil || change.style != nil, !marks.contains(where: \.takesSize) {
      notes.append(
        "\(target) has one size and font (only notes and writing change them); to change them, remove it "
          + "and put a note with the same id or rect in that size and font")
    }
    if change.scale != nil, !marks.contains(where: \.scales) {
      notes.append("\(target) keeps its size (only pictures, drawings and writing take scale)")
    }
    if kept {
      notes.append(
        change.ink == nil && change.textInk == nil
          ? "\(target) has no auto colour to go back to (only notes do); give it a colour"
          : "\(target) keeps its colour (highlights and pointers do)")
    }
    return notes
  }

  /// The marks the tools made, one per id, in the order they were made.
  static func list(_ marks: [Mark]) -> [MarkSummary] {
    var order: [Int] = []
    var parts: [Int: [Mark]] = [:]
    for mark in marks {
      guard let tag = mark.tag else { continue }
      if parts[tag.id] == nil { order.append(tag.id) }
      parts[tag.id, default: []].append(mark)
    }
    return order.compactMap { id in
      guard let group = parts[id], let first = group.first, let tag = first.tag else { return nil }
      let made = group.lazy.compactMap(\.made).first ?? "mark"
      let text = group.lazy.compactMap(\.words).first
      let ink = group.lazy.compactMap(\.ink).first
      let style = group.lazy.compactMap(\.styleSummary).first
      return MarkSummary(
        id: id, name: tag.name, made: made, text: text, ink: ink, sticky: group.allSatisfy(\.sticky), style: style)
    }
  }

  static func matches(_ mark: Mark, _ target: MarkChange.Target) -> Bool {
    guard let tag = mark.tag else { return false }
    switch target {
    case .id(let id): return tag.id == id
    case .name(let name):
      return tag.name.map { $0.caseInsensitiveCompare(name) == .orderedSame } ?? false
    }
  }
}

nonisolated extension Mark {
  /// Its colour, if it can have one: highlights and pointers follow the theme.
  var ink: Ink? {
    switch kind {
    case .note(let note): note.ink
    case .sketch(let sketch): sketch.ink
    // A picture has many colours of its own.
    case .box, .pointer, .screenNote, .picture: nil
    }
  }

  /// A note's or writing's own colours and font, nil when it has none of its own (plan 27).
  var styleSummary: String? {
    var parts: [String] = []
    switch kind {
    case .screenNote(let note):
      if let fill = note.fill { parts.append("card \(fill)") }
      if let ink = note.ink { parts.append("words \(ink)") }
      if let style = note.style.summary { parts.append(style) }
    case .note(let note):
      if let style = note.style.summary { parts.append(style) }
    case .box, .pointer, .sketch, .picture: break
    }
    return parts.isEmpty ? nil : parts.joined(separator: ", ")
  }

  /// A writing's or note's words, or a highlight's or pointer's tag.
  var words: String? {
    switch kind {
    case .note(let note): note.text
    case .screenNote(let note): note.text
    case .box, .pointer, .sketch, .picture: label
    }
  }

  /// Recolours it: a drawing takes `ink`; a writing takes `text`, or else `ink`; a note's card takes `ink` and its
  /// words `text`, and `auto` gives both back to the screen (plan 27). False for a highlight or pointer, which keep
  /// the theme's colour.
  mutating func recoloured(_ ink: Ink?, text: Ink? = nil, auto: Bool = false) -> Bool {
    switch kind {
    case .sketch(var sketch):
      guard let ink else { return false }
      sketch.ink = ink
      kind = .sketch(sketch)
    case .note(var note):
      guard let colour = text ?? ink else { return false }
      note.ink = colour
      kind = .note(note)
    case .screenNote(var note):
      if auto { (note.fill, note.ink) = (nil, nil) }
      if let ink { note.fill = ink }
      if let text { note.ink = text }
      kind = .screenNote(note)
    case .box, .pointer, .picture: return false
    }
    return true
  }

  /// New words or a new size. Written text keeps its centre, so "3" becoming "III" stays round its spot, and stays
  /// on the screen it was on. A note keeps its top left and grows down. A highlight or pointer takes new words as its
  /// tag. False if it has no words.
  /// A size word clears a size in points; a style's choices go on top of the mark's own (plan 27). A note too big
  /// for its screen steps down until it fits.
  mutating func rewritten(
    _ text: String?, size: Writing.Size?, style: MarkTextStyle? = nil, screens: [CGRect], visible: [CGRect] = []
  ) -> Bool {
    let text = text?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    func restyled(_ old: MarkTextStyle) -> MarkTextStyle {
      var new = old
      if size != nil { new.points = nil }
      return style.map { new.merged(with: $0) } ?? new
    }
    switch kind {
    case .note(var note):
      if let text { note.text = String(text.prefix(Writing.limit)) }
      if let size { note.size = size }
      note.style = restyled(note.style)
      // A size the owner asks for is theirs, whether or not the box holds it.
      if note.inside != nil, size != nil || style?.points != nil { (note.inside, note.wrap) = (nil, nil) }
      let centre = CGPoint(x: rect.midX, y: rect.midY)
      let screen = screens.first { $0.contains(centre) }
      let room = screen?.insetBy(dx: NoteLayout.gap, dy: NoteLayout.gap).size
      if room != nil || note.inside != nil { note = NoteLayout.fitted(note, in: room ?? .zero) }
      kind = .note(note)
      let fits = NoteLayout.size(of: note, within: room?.width ?? .infinity)
      let frame = CGRect(
        x: centre.x - fits.width / 2, y: centre.y - fits.height / 2, width: fits.width, height: fits.height)
      rect = screen.map { NoteLayout.keep(frame, on: $0) } ?? frame
      return true
    case .box, .pointer:
      guard label != nil, let text else { return false }
      label = String(text.prefix(Writing.limit))
      return true
    case .screenNote(var note):
      guard text != nil || size != nil || style != nil else { return false }
      if let text { note.text = text }
      if let size { note.size = size }
      note.style = restyled(note.style)
      let topLeft = CGPoint(x: rect.minX, y: rect.maxY - 1)
      let screen = screens.first { $0.contains(topLeft) }
      // The room a note is placed in: the screen's visible frame, less a small margin, as when it was put there.
      let room = screen.map { screen in
        (visible.first { screen.contains(CGPoint(x: $0.midX, y: $0.midY)) } ?? screen)
          .insetBy(dx: NoteLayout.gap, dy: NoteLayout.gap).size
      }
      if let room { note = NoteMetrics.fitted(note, in: room) }
      kind = .screenNote(note)
      let fits = NoteMetrics.size(of: note, within: room.map(NoteMetrics.textRoom) ?? .infinity)
      let frame = CGRect(x: rect.minX, y: rect.maxY - fits.height, width: fits.width, height: fits.height)
      rect = screen.map { NoteLayout.keep(frame, on: $0) } ?? frame
      return true
    case .sketch, .picture: return false
    }
  }

  /// Whether `scaled` changes it.
  var scales: Bool {
    switch kind {
    case .sketch, .picture, .note: true
    case .box, .pointer, .screenNote: false
    }
  }

  /// As many times as big, from `centre`: a drawing, a picture or written words (plan 97). Highlights, pointers and notes
  /// stay as they are.
  func scaled(by scale: CGFloat, from centre: CGPoint) -> Mark {
    func put(_ point: CGPoint) -> CGPoint {
      CGPoint(x: centre.x + (point.x - centre.x) * scale, y: centre.y + (point.y - centre.y) * scale)
    }
    var mark = self
    switch kind {
    case .sketch(var sketch):
      sketch.strokes = sketch.strokes.map { $0.map(put) }
      mark.kind = .sketch(sketch)
    case .picture(var picture):
      picture.parts = picture.parts.map { part in
        var part = part.mapped(put)
        part.width *= scale
        return part
      }
      mark.kind = .picture(picture)
    case .note(var note):
      let wrap = note.wrap ?? NoteLayout.usualWrap(note)
      let points = (note.inside == nil ? note.points : note.asked) * scale
      note.style.points = min(FontChoice.largest, max(FontChoice.smallest, points))
      (note.shrunk, note.wrap, note.inside) = (nil, wrap * scale, note.inside?.scaled(by: scale))
      if note.inside != nil { note = NoteLayout.fitted(note, in: .zero) }
      mark.kind = .note(note)
      // Letters don't grow evenly with their size, so the words are measured again (plan 122).
      let (size, middle) = (NoteLayout.size(of: note), put(CGPoint(x: rect.midX, y: rect.midY)))
      mark.rect = CGRect(
        x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
      return mark
    case .box, .pointer, .screenNote: return self
    }
    let corner = put(rect.origin)
    mark.rect = CGRect(x: corner.x, y: corner.y, width: rect.width * scale, height: rect.height * scale)
    return mark
  }

  /// Moved onto a new target, given in Quartz points (plan 25). A note only takes the target as its anchor: the
  /// overlay places it again, clear of everything.
  func moved(to quartz: CGRect, primaryHeight: CGFloat, screens: [CGRect]) -> Mark {
    let target = ScreenSpace.appKit(fromAX: quartz, primaryHeight: primaryHeight)
    var mark = self
    switch kind {
    case .screenNote(var note):
      // A note given a target becomes a callout, with a line to it.
      note.anchor = quartz
      note.line = true
      mark.kind = .screenNote(note)
    case .note:
      let frame = CGRect(
        x: target.midX - rect.width / 2, y: target.midY - rect.height / 2, width: rect.width, height: rect.height)
      let centre = CGPoint(x: target.midX, y: target.midY)
      mark.rect = screens.first { $0.contains(centre) }.map { NoteLayout.keep(frame, on: $0) } ?? frame
    case .box:
      mark.rect = target
    case .pointer, .sketch, .picture:
      mark = offsetBy(dx: target.midX - rect.midX, dy: target.midY - rect.midY)
    }
    return mark
  }
}

nonisolated extension String {
  fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
