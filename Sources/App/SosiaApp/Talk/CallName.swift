import Foundation

/// The name the owner calls Sosia by, and how to hear it in Parakeet's words (plan 35; research call-by-name.md §3).
/// Parakeet doesn't know the name and writes what it hears ("Soja" for "Sosia"), so the match weighs sounds: a vowel
/// for a vowel, or a consonant for one that sounds like it, costs 0.5, and any other change 1.5.
nonisolated struct CallName: Sendable, Equatable {
  /// The name as the owner wrote it, trimmed, with single spaces.
  let name: String
  private let sounds: [Character]
  /// The same with its "ch" said as a k, as in Echo; nil without one.
  private let hard: [Character]?
  private let wordCount: Int

  /// The name every install starts with.
  static let standard = "Sosia"

  /// The standard name, used when a saved name isn't valid.
  static let sosia = CallName(valid: standard)

  /// A valid name, else nil (see `check`).
  init?(_ name: String) {
    guard case .success(let valid) = Self.check(name) else { return nil }
    self.init(valid: valid)
  }

  private init(valid: String) {
    name = valid
    let words = Self.words(valid)
    sounds = words.flatMap { $0 }
    let folded = Self.fold(valid)
    hard = folded.contains("ch") ? Self.words(folded.replacing("ch", with: "k")).flatMap { $0 } : nil
    wordCount = words.count
  }

  /// What a turn's words hold of the name.
  enum Heard: Equatable, Sendable {
    /// The name isn't in them.
    case none
    /// Only the name, maybe with a greeting ("Hey Sosia"): Sosia wakes and waits.
    case alone
    /// The name and something more to do.
    case request
  }

  func heard(in text: String) -> Heard {
    let words = Self.words(text)
    guard var found = find(in: words) else { return .none }
    // Called more than once, it is still only the name.
    var rest = words
    while true {
      rest.removeSubrange(found)
      guard let again = find(in: rest) else { break }
      found = again
    }
    return rest.allSatisfy(Self.greetings.contains) ? .alone : .request
  }

  func contains(_ text: String) -> Bool { heard(in: text) != .none }

  /// The words without the name: "Sosia, stop" is a stop.
  func removed(from text: String) -> String {
    var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
    let sounds = words.map { Self.words($0).flatMap { $0 } }
    guard let found = find(in: sounds) else { return text }
    words.removeSubrange(found)
    return words.joined(separator: " ")
  }

  /// Where any of `names` is in a text split at its spaces, each time it is said, in order.
  static func places(of names: [CallName], in words: [String]) -> [Range<Int>] {
    let sounds = words.map { Self.words($0).flatMap { $0 } }
    var out: [Range<Int>] = []
    var from = 0
    while from < words.count {
      let rest = Array(sounds[from...])
      guard let next = names.compactMap({ $0.find(in: rest) }).min(by: { $0.lowerBound < $1.lowerBound }) else { break }
      // A number before the name has no sounds, and is no part of it.
      let start = next.first { !rest[$0].isEmpty } ?? next.lowerBound
      out.append((from + start)..<(from + next.upperBound))
      from += next.upperBound
    }
    return out
  }

  /// The words of the first window that sounds like the name. Windows run from one word fewer than the name has to
  /// one more, as Parakeet may split it ("So see a") or join it to the next word; those are allowed half a step less.
  private func find(in words: [[Character]]) -> Range<Int>? {
    let allowed = Self.allowed(sounds: sounds.count)
    for start in words.indices {
      for size in max(1, wordCount - 1)...(wordCount + 1) where start + size <= words.count {
        let joined = words[start..<(start + size)].flatMap { $0 }
        let limit = size == wordCount ? allowed : allowed - 0.5
        // Costs are halves, so sums are exact; the margin only guards the comparison.
        if limit >= 0,
          min(Self.distance(joined, sounds), hard.map { Self.distance(joined, $0) } ?? .infinity) <= limit + 0.001
        {
          return start..<(start + size)
        }
      }
    }
    return nil
  }

  // MARK: - Validity

  enum Refusal: Error, Equatable, Sendable {
    case empty, tooManyWords, notLetters, notLatin, tooShort, tooLong, commonWord(String)

    /// Said to the owner, or returned to the model.
    var words: String {
      switch self {
      case .empty: "A name is needed."
      case .tooManyWords: "A name can have three words at most."
      case .notLetters: "A name can have only letters, hyphens and apostrophes."
      case .notLatin: "A name needs letters from a to z, accents allowed, as the speech model writes only those."
      case .tooShort: "A name needs at least three letters, so it isn't heard by mistake."
      case .tooLong: "A name can have 30 letters at most."
      case .commonWord(let word): "\"\(word)\" is an everyday word, so Sosia would hear it all the time."
      }
    }
  }

  /// 1–3 words of letters, hyphens and apostrophes, 3–30 letters from a to z (accents allowed) in all, and no
  /// everyday word: an everyday word would be heard all the time.
  static func check(_ raw: String) -> Result<String, Refusal> {
    let parts = raw.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !parts.isEmpty else { return .failure(.empty) }
    guard parts.count <= 3 else { return .failure(.tooManyWords) }
    guard parts.allSatisfy({ $0.allSatisfy { $0.isLetter || $0 == "-" || $0 == "'" || $0 == "’" } }) else {
      return .failure(.notLetters)
    }
    guard fold(parts.joined()).filter(\.isLetter).allSatisfy({ $0.isASCII }) else { return .failure(.notLatin) }
    let letters = parts.joined().filter(\.isLetter).count
    guard letters >= 3 else { return .failure(.tooShort) }
    guard letters <= 30 else { return .failure(.tooLong) }
    if let common = parts.first(where: { everyday.contains(fold($0)) }) { return .failure(.commonWord(common)) }
    return .success(parts.joined(separator: " "))
  }

  /// Words too common to be a name: Sosia would hear them all the time, or they mean something else to it.
  private static let everyday: Set<String> = [
    "yes", "yeah", "yep", "no", "nope", "ok", "okay", "hey", "hi", "hello", "stop", "wait", "thanks", "thank",
    "please", "sorry", "sure", "right", "well", "so", "now", "then", "the", "a", "an", "and", "or", "but", "you",
    "me", "it", "is", "what", "this", "that", "go", "cancel", "help", "done", "next", "back", "open", "close",
    "mail", "send", "one", "two", "three", "all", "here", "there", "good", "great", "fine", "cool", "nice",
  ]

  /// Said before the name without asking for anything ("Hey Sosia"), so they don't make a request.
  /// Compared as sounds, as the heard words are ("hello" is "helo").
  private static let greetings = Set(
    ["hey", "hi", "hello", "ok", "okay", "oh", "um", "uh", "yo"].flatMap { words($0) })

  // MARK: - Sounds

  /// Each word as sounds: lowercase, accents folded, letters only; "sh", "ch" and "zh" one sibilant (S), "ph" an f,
  /// "th" a t-like sound (T), "ck" a k; a doubled consonant once. A possessive "'s" is dropped.
  static func words(_ text: String) -> [[Character]] {
    text.split { !($0.isLetter || $0 == "'" || $0 == "’") }.compactMap { part -> [Character]? in
      var word = fold(String(part)).replacingOccurrences(of: "’", with: "'")
      if word.hasSuffix("'s") { word.removeLast(2) }
      let sounds = Self.sounds(Array(word.filter(\.isLetter)))
      return sounds.isEmpty ? nil : sounds
    }
  }

  private static func fold(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
  }

  private static func sounds(_ letters: [Character]) -> [Character] {
    var out: [Character] = []
    var index = 0
    while index < letters.count {
      let letter = letters[index]
      let next = index + 1 < letters.count ? letters[index + 1] : nil
      var sound = letter
      switch (letter, next) {
      case ("s", "h"), ("c", "h"), ("z", "h"): sound = "S"
      case ("p", "h"): sound = "f"
      case ("t", "h"): sound = "T"
      case ("c", "k"): sound = "k"
      default: break
      }
      index += sound == letter ? 1 : 2
      if let last = out.last, last == sound, !vowels.contains(sound) { continue }
      out.append(sound)
    }
    return out
  }

  private static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]
  /// Consonants that sound alike: one for another costs half.
  private static let alike: [Set<Character>] = [
    ["s", "z", "j", "x", "c", "S"], ["c", "k", "g", "q"], ["b", "p"], ["d", "t", "T"], ["f", "v"], ["m", "n"],
    ["l", "r"],
  ]

  private static func swapCost(_ a: Character, _ b: Character) -> Double {
    if a == b { return 0 }
    if vowels.contains(a) && vowels.contains(b) { return 0.5 }
    return alike.contains { $0.contains(a) && $0.contains(b) } ? 0.5 : 1.5
  }

  /// A vowel or an "h" added or dropped costs half.
  private static func gapCost(_ a: Character) -> Double {
    vowels.contains(a) || a == "h" ? 0.5 : 1.5
  }

  /// The weighted edit distance between two runs of sounds.
  static func distance(_ a: [Character], _ b: [Character]) -> Double {
    var previous = [0.0]
    for sound in b { previous.append(previous[previous.count - 1] + gapCost(sound)) }
    for first in a {
      var row = [previous[0] + gapCost(first)]
      for (index, second) in b.enumerated() {
        row.append(
          min(
            previous[index] + swapCost(first, second),
            previous[index + 1] + gapCost(first),
            row[index] + gapCost(second)))
      }
      previous = row
    }
    return previous[previous.count - 1]
  }

  /// How far a heard name may be from the real one, by how many sounds it has: 0.5 up to 3 sounds, then 1 up to
  /// 5, 1.5 up to 8, and 2 beyond.
  static func allowed(sounds: Int) -> Double {
    switch sounds {
    case ...3: 0.5
    case ...5: 1
    case ...8: 1.5
    default: 2
    }
  }
}
