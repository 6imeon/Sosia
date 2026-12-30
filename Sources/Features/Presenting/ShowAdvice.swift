import Foundation

/// The script looked over, as somebody would who has seen many talks (plan 111, docs/research/presenting.md). Nothing here is
/// wrong; each is something the room would notice.
nonisolated struct ShowAdvice: Equatable, Sendable {
  var scene: Int
  /// Which of the scene's lines, or nil for the scene.
  var line: Int?
  var words: String

  static let longSentence = 32
  /// Of talk with no opening for the people there (Gong's figure).
  static let longTalk = 75.0

  static let manyChanges = 4

  /// `slides`: the words on each, from the first.
  static func of(_ show: Show, slides: [String] = []) -> [ShowAdvice] {
    var found: [ShowAdvice] = []
    var openings: [String: Int] = [:]
    var talk = 0.0
    var isTooLong = false
    for index in show.scenes.indices {
      let lines = show.lines(ofScene: index)
      for (number, line) in lines.enumerated() {
        let say = line.beat.say
        if longest(say) > longSentence {
          found.append(.init(scene: index, line: number, words: "A long sentence to say in one breath"))
        }
        if let slide = line.beat.slide, slides.indices.contains(slide - 1), reads(say, slides[slide - 1]) {
          found.append(.init(scene: index, line: number, words: "It reads the slide aloud"))
        }
        talk = line.beat.asks == true ? 0 : talk + Show.seconds(of: line.beat)
        if talk > longTalk, !show.isRecorded, !isTooLong, index < show.scenes.count - 1 {
          isTooLong = true
          found.append(.init(scene: index, words: "Over a minute of talk by here, and nobody was asked anything"))
        }
      }
      let opening = words(lines.first?.beat.say ?? "").prefix(2).joined(separator: " ")
      openings[opening, default: 0] += 1
      if openings[opening] == 3 {
        found.append(.init(scene: index, line: 0, words: "Three scenes begin with “\(opening)”"))
      }
    }
    // Each change of product costs the room a moment to find its feet.
    let gone = show.scenes.indices.flatMap(show.goes)
    let changes = zip(gone, gone.dropFirst()).filter { $0 != $1 }.count
    if changes > manyChanges {
      found.append(
        .init(scene: 0, words: "It changes between products \(changes) times. Fewer, longer stays are easier to follow")
      )
    }
    let keys = show.scenes.filter { $0.counts == .key }.count
    if keys > 1, keys * 2 > show.scenes.count {
      found.append(.init(scene: 0, words: "When most scenes are key, none is"))
    }
    return found
  }

  private static func words(_ text: String) -> [String] {
    text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
  }

  private static func longest(_ say: String) -> Int {
    say.split { ".?!:;".contains($0) }.map { words(String($0)).count }.max() ?? 0
  }

  /// Nearly all of what is said is on the slide, in its order.
  private static func reads(_ say: String, _ slide: String) -> Bool {
    let said = words(say)
    let there = words(slide)
    guard said.count >= 8 else { return false }
    let pairs = Set(zip(there, there.dropFirst()).map { "\($0) \($1)" })
    let same = zip(said, said.dropFirst()).filter { pairs.contains("\($0) \($1)") }.count
    return Double(same) >= Double(said.count - 1) * 0.7
  }
}
