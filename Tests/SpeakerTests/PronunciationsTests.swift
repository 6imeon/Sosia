import Testing

@testable import Speaker

@Suite struct PronunciationsTests {
  @Test(arguments: [
    ("Deleted.", "Deleeted."), ("I've deleted the file.", "I've deleeted the file."),
    ("Most democracies vote.", "Most di-mockracies vote."), ("Democracies vote.", "Di-mockracies vote."),
    ("Put the saucepan on the hob.", "Put the sauce pan on the hob."), ("SAUCEPANS", "Sauce pans"),
    ("The train to Greenwich.", "The train to Grenidge."),
  ])
  func aWordPhononSaysWronglyIsRespelt(text: String, said: String) {
    #expect(Pronunciations.respell(text) == said)
  }

  @Test(arguments: ["Undeleted files.", "A democracy.", "The sauce is in the pan.", ""])
  func otherWordsAreLeftAlone(text: String) {
    #expect(Pronunciations.respell(text) == text)
  }
}
