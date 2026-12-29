import Foundation
import Safety

/// What the owner said felt wrong, beside what that is called (plan 105). Three things kept apart: their words are the
/// goal, a term is Sosia's reading of them, and the cause is a guess, for Sosia sees a picture and not the code.
nonisolated struct InOtherWords: Sendable, Equatable {
  static let calledLimit = 80
  static let couldBeLimit = 300
  static let placeLimit = 160
  /// Different things in one go. More wouldn't fit on a card.
  static let termLimit = 6
  /// Their own words may be long: the card scrolls them.
  static let saidLimit = 4_000

  struct Term: Sendable, Equatable {
    var called: String
    var couldBe: String?
    var place: String?
    var words: String { [called, couldBe].compactMap { $0 }.joined(separator: ": ") }
  }

  /// The owner's own, exactly. Sosia's code puts them here, never the model.
  var said: String
  /// More that the two agreed, as Sosia wrote it.
  var agreed: String?
  /// One for each thing that is wrong, in the order they said them.
  var terms: [Term]
  /// What was sent for it before, when it is still not right.
  var before: [Term] = []
  /// A whole review instead, with its pictures (plan 107): then the rest is empty.
  var review: HandedReview?

  init(said: String, agreed: String? = nil, terms: [Term], before: [Term] = []) {
    (self.said, self.agreed, self.terms, self.before) = (said, agreed, terms, before)
  }

  init(_ review: HandedReview) { (said, terms, self.review) = (review.ownWords, [], review) }

  /// What the card shows: all of it.
  func facts(agreedLabel: String) -> [AskedFact] {
    if let review { return review.facts }
    var facts = [AskedFact("You said", said, look: .quote)]
    if let agreed { facts.append(AskedFact(agreedLabel, agreed)) }
    for (number, term) in terms.enumerated() {
      facts.append(
        terms.count == 1
          ? AskedFact("It’s called", term.called, look: .term)
          : AskedFact("\(number + 1). \(term.called)", "", look: .term))
      if let couldBe = term.couldBe { facts.append(AskedFact("It could be", couldBe, look: .guess)) }
      if let place = term.place { facts.append(AskedFact("Where", place)) }
    }
    return facts + before.map { AskedFact("Sent before", $0.words) }
  }

  /// What the agent gets, with how to take each part.
  var message: String {
    if let review { return review.message }
    var lines = [said, "", "From Sosia, which sees the screen and not the code:"]
    // Never under their own words, which come first: it is Sosia's telling.
    if let agreed { lines.append("What they agreed with Sosia, in its words: \(agreed)") }
    for (number, term) in terms.enumerated() {
      lines.append("\(terms.count == 1 ? "-" : "\(number + 1).") It’s called: \(term.called)")
      let more = terms.count == 1 ? "-" : "   -"
      if let couldBe = term.couldBe {
        lines.append("\(more) It could be: \(couldBe) (a guess: find the cause before you change anything)")
      }
      if let place = term.place { lines.append("\(more) Where: \(place)") }
    }
    for term in before {
      lines.append("- Asked for before as “\(term.words)”, and still not right: find out why first")
    }
    lines.append("The owner’s own words come first: it is done when what they describe is put right.")
    return lines.joined(separator: "\n")
  }
}
