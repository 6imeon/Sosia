import Foundation

/// The documents and the code a presentation may answer from, to search in while somebody waits (plan 111). All of it on the
/// Mac: only the passages that fit go to the model.
nonisolated struct ShowLibrary: Sendable {
  struct Passage: Sendable, Equatable {
    /// The file, from the folder the owner named.
    var name: String
    var text: String
  }

  static let mostLetters = 4_000_000
  /// Of one passage, about. Code has shorter words and needs more of them round it.
  static let (paperSize, codeSize) = (1_100, 1_700)
  static let answerLimit = 12_000
  static let shapeLimit = 2_500

  private let passages: [Passage]
  /// How often each word is in each passage, by the passage's place.
  private let places: [String: [Int: Int]]
  private let lengths: [Int]
  let names: [String]
  private let codeNames: Set<String>
  /// How the code is laid out and what it is built with, where there is some.
  let shape: String?

  /// `slides`: the deck's pages.
  init(_ sources: [ShowPapers], slides: URL? = nil) {
    var (passages, names, letters) = ([Passage](), [String](), 0)
    var codeNames: Set<String> = []
    func add(_ file: URL, as name: String, size: Int) {
      guard letters < Self.mostLetters, let text = ShowPapers.text(of: file).map(ShowPapers.withoutKeys), !text.isEmpty
      else { return }
      letters += text.count
      names.append(name)
      passages += Self.parts(text, size).map { Passage(name: name, text: $0) }
    }
    if let slides { add(slides, as: "the slides", size: Self.paperSize) }
    // Every document before any code: they say it in words.
    for isCode in [false, true] {
      for source in sources {
        for file in isCode ? source.code : source.files {
          let name = source.name(file)
          let isAlone = file == source.root
          if isCode { codeNames.insert("\(source.root.lastPathComponent)/\(name)") }
          add(
            file, as: isAlone ? name : "\(source.root.lastPathComponent)/\(name)",
            size: isCode ? Self.codeSize : Self.paperSize)
        }
      }
    }
    var (places, lengths) = ([String: [Int: Int]](), [Int]())
    for (index, passage) in passages.enumerated() {
      let words = Self.words(passage.text)
      // A file's name says what it is about.
      for word in words + Self.words(passage.name) { places[word, default: [:]][index, default: 0] += 1 }
      lengths.append(words.count)
    }
    (self.passages, self.names, self.places, self.lengths) = (passages, names, places, lengths)
    self.codeNames = codeNames
    let shapes = sources.compactMap { $0.shape() }
    shape = shapes.isEmpty ? nil : String(shapes.joined(separator: "\n").prefix(Self.shapeLimit))
  }

  /// A whole file, or its beginning.
  func whole(_ name: String) -> Passage? {
    let parts = passages.filter { $0.name == name }
    guard !parts.isEmpty else { return nil }
    return Passage(name: name, text: String(parts.map(\.text).joined(separator: "\n").prefix(Self.answerLimit)))
  }

  /// The passages that say most of `query`, the best first (BM25), no more than three of one file.
  func find(_ query: String, most: Int = 8) -> [Passage] {
    guard !passages.isEmpty else { return [] }
    let usual = Double(lengths.reduce(0, +)) / Double(lengths.count) + 1
    var scores: [Int: Double] = [:]
    for word in Set(Self.words(query)) {
      guard let found = places[word] else { continue }
      let rare = log(1 + (Double(passages.count - found.count) + 0.5) / (Double(found.count) + 0.5))
      for (index, count) in found {
        let often = Double(count)
        scores[index, default: 0] += rare * often * 2.2 / (often + 1.2 * (0.25 + 0.75 * Double(lengths[index]) / usual))
      }
    }
    var (best, ofFile, letters) = ([Passage](), [String: Int](), 0)
    for (index, _) in scores.sorted(by: { ($1.value, $0.key) < ($0.value, $1.key) }) {
      let passage = passages[index]
      guard ofFile[passage.name, default: 0] < 3 else { continue }
      guard best.count < most, letters + passage.text.count <= Self.answerLimit else { break }
      ofFile[passage.name, default: 0] += 1
      letters += passage.text.count
      best.append(passage)
    }
    return best
  }

  // MARK: Before it is asked

  static let (briefPapers, briefCode, briefFile) = (16_000, 9_000, 8_000)

  /// What a presenter has read before they stand up: the first documents, then the code that says most, each whole or its
  /// beginning. `whole`: the files that are all there.
  func brief() -> (text: String, whole: Set<String>) {
    var (text, whole) = ("", Set<String>())
    var room = [false: Self.briefPapers, true: Self.briefCode]
    var files: [String: String] = [:]
    for passage in passages { files[passage.name, default: ""] += passage.text + "\n" }
    for name in names {
      let isCode = codeNames.contains(name)
      guard let left = room[isCode], left > 400, let all = files[name] else { continue }
      let part = all.prefix(min(left, Self.briefFile))
      if part.count == all.count { whole.insert(name) }
      room[isCode] = left - part.count
      text += "<document name=\"\(name)\"\(part.count == all.count ? "" : " cut=\"true\"")>\n\(part)</document>\n"
    }
    return (text, whole)
  }

  /// What a question may be about in the words that documents and code use: nobody writes "architecture" in a file.
  private static let meant: [(asked: Set<String>, words: String)] = [
    (
      "architecture architected stack technology tech built build",
      "framework language server database backend frontend hosting api"
    ),
    ("secure security safe privacy private gdpr", "encryption login password permission personal data access"),
    ("cost price pricing charge expensive", "price fee budget free plan"),
    ("scale scaling load users busy", "limit performance users concurrent"),
    ("roadmap next future planned when", "planned next later release"),
    ("integrate integration connect", "api export import connect"),
    ("competitor competition rival alternative different", "alternative different compared"),
  ].map { (asked: Set(words($0.0)), words: $0.1) }

  /// The passages for a question as somebody asked it, to go with it. `but`: files the model has already.
  func forQuestion(_ question: String, but known: Set<String>) -> [Passage] {
    let asked = Set(Self.words(question))
    let more = Self.meant.filter { !$0.asked.isDisjoint(with: asked) }.map(\.words)
    var letters = 0
    return find(([question] + more).joined(separator: " ")).filter { !known.contains($0.name) }.prefix {
      letters += $0.text.count
      return letters <= Self.questionLimit
    }
  }

  static let questionLimit = 6_000

  /// Cut between lines, near `size`. One longer than that is cut in itself.
  static func parts(_ text: String, _ size: Int) -> [String] {
    var (parts, now) = ([String](), "")
    func close() {
      let part = now.trimmingCharacters(in: .whitespacesAndNewlines)
      if !part.isEmpty { parts.append(part) }
      now = ""
    }
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
      var line = line[...]
      if now.count + line.count > size { close() }
      while line.count > size {
        parts.append(String(line.prefix(size)))
        line = line.dropFirst(size)
      }
      now += line + "\n"
    }
    close()
    return parts
  }

  /// Said all the time, so they find nothing.
  private static let common: Set = [
    "the", "and", "for", "with", "what", "how", "does", "is", "it", "of", "to", "in", "on", "at", "or", "be", "are",
    "we",
    "you", "that", "this", "can", "do", "an", "as", "by", "our",
  ]

  /// Lower case, without their endings: "invoices" finds "invoice", and "sendInvoice" is two words.
  static func words(_ text: String) -> [String] {
    var (words, now, wasSmall) = ([String](), "", false)
    func close() {
      if now.count > 1, !common.contains(now) { words.append(stem(now)) }
      now = ""
    }
    for letter in text.unicodeScalars {
      let isBig = letter.properties.isUppercase
      guard letter.properties.isAlphabetic || ("0"..."9").contains(letter) else {
        close()
        wasSmall = false
        continue
      }
      if isBig, wasSmall { close() }
      now += letter.properties.lowercaseMapping
      wasSmall = !isBig
    }
    close()
    return words
  }

  private static func stem(_ word: String) -> String {
    for (ending, least) in [("ings", 7), ("ing", 6), ("ies", 5), ("ed", 5), ("es", 5), ("s", 4)] {
      guard word.count >= least, word.hasSuffix(ending), !word.hasSuffix("ss") else { continue }
      let stem = word.dropLast(ending.count)
      return ending == "ies" ? stem + "y" : trimmed(stem)
    }
    return trimmed(word[...])
  }

  /// "price" and "pricing" are both "pric".
  private static func trimmed(_ word: Substring) -> String {
    String(word.count > 3 && word.hasSuffix("e") ? word.dropLast() : word)
  }
}
