import Foundation

/// Looks things up in Sosia's handbook, on this Mac and without a model (plan 95).
nonisolated enum Handbook {
  /// The most entries one question gets.
  static let most = 4

  static func entry(_ topic: HelpTopic) -> HelpEntry? { byTopic[topic] }

  private static let byTopic = Dictionary(entries.map { ($0.topic, $0) }, uniquingKeysWith: { first, _ in first })

  /// The entries that fit some words best, the best first. A rare word counts for more than a common one, and one in a title
  /// for more than one in the text.
  static func find(_ words: String, limit: Int = most) -> [HelpEntry] {
    let asked = Set(terms(in: words))
    let scored = index.enumerated().compactMap { place, known -> (place: Int, score: Double)? in
      let score = asked.reduce(0) { sum, term in sum + weight(of: term, in: known) }
      return score > 0 ? (place, score) : nil
    }.sorted { ($0.score, $1.place) > ($1.score, $0.place) }
    guard let best = scored.first?.score else { return [] }
    // One far behind the best only distracts.
    return scored.prefix(limit).filter { $0.score >= best * 0.3 }.map { entries[$0.place] }
  }

  /// Each entry's words, with how much each says about it.
  private static let index: [[String: Double]] = entries.map { entry in
    var known: [String: Double] = [:]
    for (text, worth) in [
      (entry.what, 1), (entry.rows.joined(separator: " "), 3), (entry.say.joined(separator: " "), 2), (entry.words, 3),
      (entry.title, 4),
    ] as [(String, Double)] {
      for term in terms(in: text) { known[term] = max(known[term] ?? 0, worth) }
    }
    return known
  }

  /// In how many entries each word is.
  private static let spread = index.reduce(into: [String: Int]()) { spread, known in
    for term in known.keys { spread[term, default: 0] += 1 }
  }

  private static func weight(of term: String, in known: [String: Double]) -> Double {
    if let worth = known[term] { return worth * rarity(term) }
    // "notif" for "notification": the beginning of a word, when it is long enough to mean one.
    guard term.count >= 4 else { return 0 }
    return known.filter { $0.key.count >= 4 && ($0.key.hasPrefix(term) || term.hasPrefix($0.key)) }
      .map { $0.value * rarity($0.key) * 0.6 }.max() ?? 0
  }

  private static func rarity(_ term: String) -> Double {
    log(1 + Double(entries.count) / Double(spread[term] ?? entries.count))
  }

  /// The words that say something, without their endings.
  static func terms(in text: String) -> [String] {
    text.lowercased().replacing(/['’]/, with: "").split { !$0.isLetter && !$0.isNumber }.map(String.init)
      .filter { !idle.contains($0) }.map(stem)
  }

  private static func stem(_ word: String) -> String {
    // "type" goes with "typing", and "apps" with "app".
    guard word.count > 4 else {
      return word.count > 3 && "se".contains(word.suffix(1)) ? String(word.dropLast()) : word
    }
    for ending in ["ing", "ed", "es", "s", "e"] where word.hasSuffix(ending) {
      let start = word.dropLast(ending.count)
      guard start.count >= 3 else { continue }
      // "stopping" is "stop".
      if ending != "s", ending != "e", let last = start.last, start.dropLast().last == last, !"sl".contains(last) {
        return String(start.dropLast())
      }
      return String(start)
    }
    return word
  }

  private static let idle: Set<String> = [
    "a", "about", "after", "all", "am", "an", "and", "any", "are", "as", "at", "be", "been", "before", "bit", "but",
    "by", "can", "cant", "could", "did",
    "do", "does",
    "doesnt", "dont", "for", "from", "get", "go", "got", "has", "have", "hmm", "how", "i", "id", "if", "ill", "im",
    "in",
    "into", "is",
    "isnt", "it", "its", "just", "let", "like", "make", "me", "my", "of", "off", "on", "one", "or", "please", "set",
    "setting", "settings",
    "so", "some", "sosia", "sosias", "that", "than", "the", "their", "them", "then", "there", "these", "thing",
    "things",
    "this", "to",
    "turn", "up", "use", "want", "while", "was", "way", "we", "what", "whats", "when", "where", "wheres", "which",
    "who", "why",
    "will", "with",
    "would", "you", "your",
  ]
}
