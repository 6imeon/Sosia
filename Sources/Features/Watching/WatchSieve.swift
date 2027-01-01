import Foundation

/// The small pass on this Mac, with no model (plan 119): which sentences of a video have something in them to check. It may
/// take too many, as the model picks among them; what it leaves out costs nothing.
nonisolated enum WatchSieve {
  /// Words that make a fact of a sentence.
  private static let telling: Set<String> = [
    "percent", "hundred", "thousand", "million", "billion", "trillion", "half", "twice", "double", "doubled", "triple",
    "tripled", "first", "last", "only", "never", "always", "most", "least", "every", "none", "invented", "discovered",
    "founded", "caused", "causes", "proven", "proved", "study", "studies", "research", "scientists", "according",
    "record", "banned", "illegal", "died", "killed", "born", "won", "average", "century", "decade", "than",
  ]
  /// How somebody says it is only their view, or asks or plans.
  private static let views = [
    "i think", "i feel", "i love", "i hate", "i like", "i want", "i guess", "in my opinion", "let me", "let's", "we'll",
    "i'm going to", "subscribe", "welcome",
  ]
  private static let numbers: Set<String> = [
    "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "fifteen", "twenty",
    "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
  ]
  /// They end as "largest" does.
  private static let notMost: Set<String> = [
    "best", "rest", "test", "west", "guest", "request", "interest", "suggest", "forest", "honest", "protest", "invest",
    "harvest", "contest", "digest", "quest", "nest", "chest", "latest", "tempest", "manifest",
  ]

  static func sentences(_ text: String) -> [String] {
    var out: [String] = []
    text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
      let sentence = (sentence ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      if !sentence.isEmpty { out.append(sentence) }
    }
    return out
  }

  static func words(_ text: String) -> [String] {
    text.lowercased().replacing("’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
  }

  /// How much there is to check in a sentence; 0 for nothing.
  static func score(_ sentence: String) -> Int {
    let words = words(sentence)
    guard words.count >= 4, !sentence.hasSuffix("?") else { return 0 }
    var score = 0
    if sentence.contains(where: \.isNumber) { score += 2 }
    if sentence.contains("%") { score += 1 }
    score += words.count { telling.contains($0) || numbers.contains($0) }
    score += words.count { $0.count > 5 && $0.hasSuffix("est") && !notMost.contains($0) }
    let line = " " + words.joined(separator: " ") + " "
    if views.contains(where: { line.contains(" \($0) ") }) { score -= 2 }
    return max(0, score)
  }

  static func hasSomething(_ text: String) -> Bool { best(in: text) > 0 }

  /// The score of the sentence with the most to check: 1 is only a hint.
  static func best(in text: String) -> Int { sentences(text).map(score).max() ?? 0 }

  /// What goes to the model: each sentence with something in it and one on either side, in order, the best first when it is
  /// more than `limit` characters. With none, the end of it.
  static func picked(from text: String, limit: Int = 6_000) -> String {
    let all = sentences(text)
    let scored = all.indices.map { (place: $0, score: score(all[$0])) }.filter { $0.score > 0 }
    var kept: Set<Int> = []
    var size = 0
    for one in scored.sorted(by: { ($0.score, $1.place) > ($1.score, $0.place) }) {
      let new = (max(0, one.place - 1)...min(all.count - 1, one.place + 1)).filter { !kept.contains($0) }
      let more = new.reduce(0) { $0 + all[$1].count + 1 }
      guard size + more <= limit else { continue }
      kept.formUnion(new)
      size += more
    }
    guard !kept.isEmpty else { return String(text.suffix(limit)) }
    var out = ""
    var last: Int?
    for place in kept.sorted() {
      if let last { out += place == last + 1 ? " " : " … " }
      out += all[place]
      last = place
    }
    return out
  }
}
