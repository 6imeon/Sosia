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
  }

  public var target: Target
  public var ink: Ink?
  /// New words for a writing, a note, or a drawing's label.
  public var text: String?
  public var size: Writing.Size?
  /// How far to move it, in Quartz points: x to the right, y down.
  public var move: CGVector?
  public var sticky: Bool?
  public var remove: Bool

  public init(
    _ target: Target, ink: Ink? = nil, text: String? = nil, size: Writing.Size? = nil, move: CGVector? = nil,
    sticky: Bool? = nil, remove: Bool = false
  ) {
    self.target = target
    self.ink = ink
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

  public init(id: Int, name: String?, made: String, text: String?, ink: Ink?, sticky: Bool) {
    self.id = id
    self.name = name
    self.made = made
    self.text = text
    self.ink = ink
    self.sticky = sticky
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

  public init(missing: [MarkChange.Target] = [], notes: [String] = [], marks: [MarkSummary] = []) {
    self.missing = missing
    self.notes = notes
    self.marks = marks
  }
}

/// Applies changes to marks. Pure, so it is tested without a display.
nonisolated enum MarkEditor {
  struct Outcome: Equatable {
    var marks: [Mark]
    var report: MarkReport
    /// Marks that changed and are still there: their fade timers start again, or stop if they are now sticky.
    var touched: [Int] = []
  }

  /// Every change, in order; or none at all if any change aims at nothing. `screens` (AppKit) keep re-sized words
  /// on the screen they were on.
  static func apply(_ changes: [MarkChange], to marks: [Mark], screens: [CGRect] = []) -> Outcome {
    let missing = changes.map(\.target).filter { target in !marks.contains { matches($0, target) } }
    guard missing.isEmpty else {
      return Outcome(marks: marks, report: MarkReport(missing: missing, marks: list(marks)))
    }
    var marks = marks
    var notes: [String] = []
    var touched: [Int] = []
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
      var resized = false
      for index in marks.indices where matches(marks[index], change.target) {
        var mark = marks[index]
        if change.size != nil, mark.isScreenNote { resized = true }
        if let ink = change.ink {
          if mark.recoloured(ink) { recoloured = true } else { kept = true }
        }
        if change.text != nil || change.size != nil, mark.rewritten(change.text, size: change.size, screens: screens) {
          wrote = true
        }
        if let move = change.move { mark = mark.offsetBy(dx: move.dx, dy: -move.dy) }
        if let sticky = change.sticky { mark.sticky = sticky }
        if mark != marks[index] { touched.append(mark.serial) }
        marks[index] = mark
      }
      if change.text != nil || change.size != nil, !wrote, !resized {
        notes.append("\(change.target) has no words to change; write them as a new mark with the same name")
      }
      if kept, !recoloured { notes.append("\(change.target) keeps its colour (highlights and notes do)") }
      if resized { notes.append("\(change.target) is a note, whose size follows its words") }
    }
    let left = Set(marks.map(\.serial))
    return Outcome(
      marks: marks, report: MarkReport(notes: notes, marks: list(marks)), touched: touched.filter(left.contains))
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
      return MarkSummary(
        id: id, name: tag.name, made: made, text: text, ink: ink, sticky: group.allSatisfy(\.sticky))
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
    case .box, .pointer, .screenNote: nil
    }
  }

  /// A writing's or note's words, or a highlight's or pointer's tag.
  var words: String? {
    switch kind {
    case .note(let note): note.text
    case .screenNote(let note): note.text
    case .box, .pointer, .sketch: label
    }
  }

  /// Recolours it; false for a highlight, pointer or note, which keep their colours.
  mutating func recoloured(_ ink: Ink) -> Bool {
    switch kind {
    case .sketch(var sketch):
      sketch.ink = ink
      kind = .sketch(sketch)
    case .note(var note):
      note.ink = ink
      kind = .note(note)
    case .box, .pointer, .screenNote: return false
    }
    return true
  }

  /// New words or a new size. Written text keeps its centre, so "3" becoming "III" stays round its spot, and stays
  /// on the screen it was on. A note keeps its top left and grows down. A highlight or pointer takes new words as its
  /// tag. False if it has no words, or for a note given only a size.
  mutating func rewritten(_ text: String?, size: Writing.Size?, screens: [CGRect]) -> Bool {
    let text = text?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    switch kind {
    case .note(var note):
      if let text { note.text = String(text.prefix(Writing.limit)) }
      if let size { note.size = size }
      kind = .note(note)
      let centre = CGPoint(x: rect.midX, y: rect.midY)
      let fits = NoteLayout.size(of: note.text, note.size)
      let frame = CGRect(
        x: centre.x - fits.width / 2, y: centre.y - fits.height / 2, width: fits.width, height: fits.height)
      let screen = screens.first { $0.contains(centre) }
      rect = screen.map { NoteLayout.keep(frame, on: $0) } ?? frame
      return true
    case .box, .pointer:
      guard label != nil, let text else { return false }
      label = String(text.prefix(Writing.limit))
      return true
    case .screenNote(var note):
      guard let text else { return false }
      note.text = text
      kind = .screenNote(note)
      let fits = NoteMetrics.size(of: text)
      let frame = CGRect(x: rect.minX, y: rect.maxY - fits.height, width: fits.width, height: fits.height)
      let screen = screens.first { $0.contains(CGPoint(x: rect.minX, y: rect.maxY - 1)) }
      rect = screen.map { NoteLayout.keep(frame, on: $0) } ?? frame
      return true
    case .sketch: return false
    }
  }
}

nonisolated extension String {
  fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
