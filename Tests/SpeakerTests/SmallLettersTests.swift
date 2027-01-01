import Testing

@testable import Speaker

@Suite struct SmallLettersTests {
  @Test(arguments: [
    ("Paused.", ", paused."), ("Name it Sam.", ", name it Sam."), ("Disabled it.", ", disabled it."),
    ("“Paused” is on.", ", “paused” is on."),
    ("Click Restart to go on.", "Click restart to go on."), ("Click Disable.", "Click disable."),
    ("Done. Paused now.", "Done. paused now."),
    ("Alive and well.", ", alive and well."), ("Taller buildings cost more.", ", taller buildings cost more."),
    ("Smaller?", ", smaller?"),
  ])
  func aWordBetterInSmallLettersLosesItsCapital(text: String, said: String) {
    #expect(SmallLetters.respell(text) == said)
  }

  @Test(arguments: [
    "Click it.", "Nathaniel paused.", "paused", "PAUSED", "I'll go.", "Paused-ish.", "",
  ])
  func otherWordsKeepTheirs(text: String) {
    #expect(SmallLetters.respell(text) == text)
  }

  @Test func theListIsWrittenAsItIsLookedUp() {
    for word in SmallLetters.words { #expect(word == word.lowercased()) }
  }
}
