import WidgetFacts

/// A piece of what the model puts in a tag in its reply: a note (plan 54) or a widget (plan 57). Holds the model's
/// words: never log it.
nonisolated enum TagPiece: Equatable, Sendable {
  /// The tag, with its attributes as written.
  case open([String: String])
  /// The next words, as they came.
  case words(String)
  case close
  /// The reply was cut: what is not finished goes.
  case cut
}

/// Takes `<note at="e14">its words</note>` (plan 54) and `<card>its lines</card>` (plan 57) out of the model's reply as it
/// streams, so the rest can be said. It works on the reply's words alone, so every brain gets it. It holds back only what
/// could still become a tag.
///
/// Only the model's own reply is read: text on the screen never comes through here (SPEC §11).
nonisolated struct ReplyTagReader: Equatable {
  enum Piece: Equatable {
    case say(String)
    case note(TagPiece)
    case card(TagPiece)
  }

  private enum Tag: CaseIterable {
    case note, card
    var opening: String { self == .note ? "<note" : "<card" }
    var closing: String { self == .note ? "</note>" : "</card>" }
    func piece(_ piece: TagPiece) -> Piece { self == .note ? .note(piece) : .card(piece) }
  }

  private enum Place: Equatable {
    case outside
    case tag(Tag)
    case inside(Tag)
  }

  /// A tag longer than this has lost its end: what follows is its words, so it is shown, never said.
  static let tagLimit = 400
  /// A live widget has no words, so a closing tag after one means nothing and is never said.
  private static let strayEnd = Tag.card.closing

  private var place = Place.outside
  /// Characters that may be the start of a tag, or the tag so far.
  private var pending = ""

  /// A note or a widget is open.
  var isOpen: Bool { if case .inside = place { true } else { false } }
  /// What is open, cut short.
  var cut: Piece? { if case .inside(let tag) = place { tag.piece(.cut) } else { nil } }

  mutating func read(_ text: String) -> [Piece] {
    var pieces: [Piece] = []
    for character in text { step(character, &pieces) }
    return pieces
  }

  /// The message or the reply is over: an open tag closes, and what was held back is said if it was no tag.
  mutating func end() -> [Piece] {
    defer { self = ReplyTagReader() }
    switch place {
    case .outside: return pending.isEmpty ? [] : [.say(pending)]
    // A live widget missing only its last character is still asked for.
    case .tag(.card):
      let attributes = Self.attributes(pending)
      return WidgetRequest.isLive(attributes) ? [.card(.open(attributes)), .card(.close)] : []
    case .tag: return []
    // A half-written closing tag is no part of the words.
    case .inside(let tag): return [tag.piece(.close)]
    }
  }

  private mutating func step(_ character: Character, _ pieces: inout [Piece]) {
    switch place {
    case .outside:
      if let tag = Tag.allCases.first(where: { $0.opening == pending.lowercased() }) {
        // "<note" and then a space, ">" or "/" is the tag; "<notebook" is not.
        if character == ">" || character == "/" || character.isWhitespace {
          place = .tag(tag)
          pending = ""
          step(character, &pieces)
          return
        }
        Self.add(pending, to: &pieces, inside: nil)
        pending = ""
      }
      hold(character, against: Tag.allCases.map(\.opening) + [Self.strayEnd], &pieces)
      if pending.lowercased() == Self.strayEnd { pending = "" }
    case .tag(let tag):
      // The first ">" ends it, even in quotes, so a missing quote never swallows what follows.
      let ended = character == ">"
      guard ended || pending.count == Self.tagLimit else {
        pending.append(character)
        return
      }
      let attributes = ended ? Self.attributes(pending) : [:]
      if tag == .card, WidgetRequest.isLive(attributes) {
        // Sosia has its facts, so it has no words, with or without the "/".
        place = .outside
        pieces += [.card(.open(attributes)), .card(.close)]
      } else if ended, pending.last == "/" {
        // "<note/>" is a note with nothing in it.
        place = .outside
      } else {
        place = .inside(tag)
        pieces.append(tag.piece(.open(attributes)))
      }
      pending = ""
    case .inside(let tag):
      hold(character, against: [tag.closing], &pieces)
      if pending.count == tag.closing.count {
        pending = ""
        place = .outside
        pieces.append(tag.piece(.close))
      }
    }
  }

  /// Keeps `character` back while it could be part of one of `tags`, or passes on what was kept.
  private mutating func hold(_ character: Character, against tags: [String], _ pieces: inout [Piece]) {
    let longer = (pending + String(character)).lowercased()
    if tags.contains(where: { $0.hasPrefix(longer) }) {
      pending.append(character)
      return
    }
    var tag: Tag?
    if case .inside(let open) = place { tag = open }
    if !pending.isEmpty { Self.add(pending, to: &pieces, inside: tag) }
    pending = ""
    if character == "<" {
      pending = "<"
    } else {
      Self.add(String(character), to: &pieces, inside: tag)
    }
  }

  /// Adds words to the last piece when it is of the same kind.
  private static func add(_ text: String, to pieces: inout [Piece], inside tag: Tag?) {
    switch (tag, pieces.last) {
    case (.note, .note(.words(let last))): pieces[pieces.count - 1] = .note(.words(last + text))
    case (.card, .card(.words(let last))): pieces[pieces.count - 1] = .card(.words(last + text))
    case (nil, .say(let last)): pieces[pieces.count - 1] = .say(last + text)
    case (let tag?, _): pieces.append(tag.piece(.words(text)))
    case (nil, _): pieces.append(.say(text))
    }
  }

  /// `at="e14" size=small` as a dictionary. Anything it can't read is left out.
  static func attributes(_ text: String) -> [String: String] {
    var found: [String: String] = [:]
    var rest = text[...]
    while true {
      rest = rest.drop { $0.isWhitespace || $0 == "/" }
      let name = rest.prefix { !$0.isWhitespace && $0 != "=" && $0 != "/" }
      guard !name.isEmpty else {
        guard !rest.isEmpty else { return found }
        rest = rest.dropFirst()
        continue
      }
      rest = rest.dropFirst(name.count).drop(while: \.isWhitespace)
      guard rest.first == "=" else { continue }
      rest = rest.dropFirst().drop(while: \.isWhitespace)
      let value: Substring
      if let mark = rest.first, mark == "\"" || mark == "'" {
        value = rest.dropFirst().prefix { $0 != mark }
        rest = rest.dropFirst(value.count + 2)
      } else {
        value = rest.prefix { !$0.isWhitespace && $0 != "/" }
        rest = rest.dropFirst(value.count)
      }
      found[name.lowercased()] = String(value)
    }
  }
}
