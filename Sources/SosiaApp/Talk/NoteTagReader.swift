/// A piece of a note the model is writing in its reply (plan 54). Holds the model's words: never log it.
nonisolated enum NoteInReply: Equatable, Sendable {
  /// The tag, with its attributes as written.
  case open([String: String])
  /// The next words, as they came.
  case words(String)
  case close
  /// The reply was cut: a note not finished goes.
  case cut
}

/// Takes `<note at="e14">its words</note>` out of the model's reply as it streams (plan 54), so the rest can be said.
/// It works on the reply's words alone, so every brain gets it. It holds back only what could still become a tag.
///
/// Only the model's own reply is read: text on the screen never comes through here (SPEC §11).
nonisolated struct NoteTagReader: Equatable {
  enum Piece: Equatable {
    case say(String)
    case note(NoteInReply)
  }

  private enum Place {
    case outside, tag, inside
  }

  /// A tag longer than this has lost its end: what follows is the note's words, so it is shown, never said.
  static let tagLimit = 400
  private static let opening = "<note"
  private static let closing = "</note>"

  private var place = Place.outside
  /// Characters that may be the start of a tag, or the tag so far.
  private var pending = ""

  /// A note is open.
  var isOpen: Bool { place == .inside }

  mutating func read(_ text: String) -> [Piece] {
    var pieces: [Piece] = []
    for character in text { step(character, &pieces) }
    return pieces
  }

  /// The message or the reply is over: an open note closes, and what was held back is said if it was no tag.
  mutating func end() -> [Piece] {
    defer { self = NoteTagReader() }
    switch place {
    case .outside: return pending.isEmpty ? [] : [.say(pending)]
    case .tag: return []
    // A half-written closing tag is no part of the note's words.
    case .inside: return [.note(.close)]
    }
  }

  private mutating func step(_ character: Character, _ pieces: inout [Piece]) {
    switch place {
    case .outside:
      if pending.count == Self.opening.count {
        // "<note" and then a space, ">" or "/" is the tag; "<notebook" is not.
        if character == ">" || character == "/" || character.isWhitespace {
          place = .tag
          pending = ""
          step(character, &pieces)
          return
        }
        Self.add(pending, to: &pieces, inside: false)
        pending = ""
      }
      hold(character, against: Self.opening, &pieces)
    case .tag:
      // The first ">" ends it, even in quotes, so a missing quote never swallows the note.
      let ended = character == ">"
      guard ended || pending.count == Self.tagLimit else {
        pending.append(character)
        return
      }
      // "<note/>" is a note with nothing in it.
      if ended, pending.last == "/" {
        place = .outside
      } else {
        place = .inside
        pieces.append(.note(.open(ended ? Self.attributes(pending) : [:])))
      }
      pending = ""
    case .inside:
      hold(character, against: Self.closing, &pieces)
      if pending.count == Self.closing.count {
        pending = ""
        place = .outside
        pieces.append(.note(.close))
      }
    }
  }

  /// Keeps `character` back while it could be part of `tag`, or passes on what was kept.
  private mutating func hold(_ character: Character, against tag: String, _ pieces: inout [Piece]) {
    let next = tag[tag.index(tag.startIndex, offsetBy: pending.count)]
    if character.lowercased() == String(next) {
      pending.append(character)
      return
    }
    let inside = place == .inside
    if !pending.isEmpty { Self.add(pending, to: &pieces, inside: inside) }
    pending = ""
    if character == tag.first {
      pending = String(character)
    } else {
      Self.add(String(character), to: &pieces, inside: inside)
    }
  }

  /// Adds words to the last piece when it is of the same kind.
  private static func add(_ text: String, to pieces: inout [Piece], inside: Bool) {
    switch (inside, pieces.last) {
    case (true, .note(.words(let last))): pieces[pieces.count - 1] = .note(.words(last + text))
    case (false, .say(let last)): pieces[pieces.count - 1] = .say(last + text)
    case (true, _): pieces.append(.note(.words(text)))
    case (false, _): pieces.append(.say(text))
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
