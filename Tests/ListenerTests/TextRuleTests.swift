// Ported from Spark: backend/tests/Spark.Speech.Tests/TextRuleTests.cs. The names are neutral stand-ins for the
// originals, with the same shapes: two words, two words written as one, a hyphenated pair, and a three-letter acronym.
import Testing

@testable import Listener

/// The rules on recognised words: the finished-sentence rule, and names and quarters restored.
@Suite struct TextRuleTests {
  @Test(arguments: [
    ("What is on my calendar tomorrow morning?", true),
    ("Book it!", true),
    ("Your next meeting is on Thursday.", true),
    ("He said \"stop.\"", true),
    ("(That's all.)", true),
    ("I need the budget numbers for the", false),
    ("I need the budget numbers for the.", false),
    ("Can you draft a reply to.", false),
    ("You could, um.", false),
    ("It's about their.", false),
    ("I was thinking...", false),
    ("I was thinking…", false),
    ("", false),
    (".", false),
  ])
  func wordsEndASentenceOnlyWithAMarkAfterAWordThatCanEndOne(text: String, finished: Bool) {
    #expect(SentenceEnd.readsFinished(text) == finished)
  }

  @Test(arguments: [
    ("a reply to ashford lane", "a reply to Ashford Lane"),
    ("a reply to Ashford-Lane about it", "a reply to Ashford Lane about it"),
    ("from maplewood", "from Maple Wood"),
    ("blue harbour's report", "Blue Harbour's report"),
    ("the x.y.z. board", "the XYZ board"),
    ("the X Y Z board", "the XYZ board"),
    ("x.y.z", "XYZ"),
    ("I work at xyz.", "I work at XYZ."),
    ("blueharbourly days", "blueharbourly days"),
    ("the xyzw file", "the xyzw file"),
  ])
  func namesAreRestoredAsWholeWords(heard: String, restored: String) {
    #expect(Vocabulary(["Blue Harbour", "Maple Wood", "Ashford Lane", "XYZ"]).restore(heard) == restored)
  }

  @Test(arguments: [
    ("the Q-free engagement summary", "the Q3 engagement summary"),
    ("Q three and Q Four", "Q3 and Q4"),
    ("in Q one, then Q-two.", "in Q1, then Q2."),
    ("Q3 stays", "Q3 stays"),
    ("Q for quality", "Q for quality"),
    ("a queue free of people", "a queue free of people"),
    ("q three", "q three"),
    ("Q threes", "Q threes"),
  ])
  func quartersAreRestoredFromTheirSpokenNumbers(heard: String, restored: String) {
    #expect(Vocabulary([]).restore(heard) == restored)
  }

  @Test func anEmptyVocabularyChangesNothing() {
    #expect(Vocabulary([" ", ""]).restore("blue harbour") == "blue harbour")
  }
}
