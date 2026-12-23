import Testing

@testable import Speaker

@Suite struct PronunciationsTests {
  @Test(arguments: [
    ("Deleted.", "Deleeted."), ("I've deleted the file.", "I've deleeted the file."),
    ("Most democracies vote.", "Most di-mockracies vote."), ("Democracies vote.", "Di-mockracies vote."),
    ("Put the saucepan on the hob.", "Put the sauce pan on the hob."), ("SAUCEPANS", "Sauce pans"),
    ("The train to Greenwich.", "The train to Grenidge."),
    // Its plural, and its possessive.
    ("Two litres of milk.", "Two leeters of milk."), ("Vietnam's coast.", "Vee-ettnam's coast."),
    // Accents, and names in their own case.
    ("Beyoncé sang.", "Bee-on-say sang."), ("Update macOS and iPadOS.", "Update mac O S and iPad O S."),
    ("MacOS is new.", "Mac O S is new."), ("Ask the CEO.", "Ask the C E O."),
    ("A cheque for the chef.", "A check for the chef."),
    ("12 unread emails", "12 un-red emails"), ("Paste is Command V.", "Paist is Command V."), ("Pasted.", "Paisted."),
    ("Click Rename.", "Click Ree-naim."),
  ])
  func aWordPhononSaysWronglyIsRespelt(text: String, said: String) {
    #expect(Pronunciations.respell(text) == said)
  }

  @Test(arguments: [
    ("In Bedfordshire.", "In Bedford-sher."), ("Northamptonshire's towns.", "Northampton-sher's towns."),
    ("Leicestershire", "Lester-sher"), ("Yorkshire and New Hampshire", "Yorkshire and New Hampshire"),
    ("the shire horse", "the shire horse"),
  ])
  func aCountyEndsInSher(text: String, said: String) {
    #expect(Pronunciations.respell(text) == said)
  }

  /// A key with a capital would never be found, and a respelling with a word of its own in the table would be wrong twice.
  @Test func theTableIsWrittenAsItIsLookedUp() {
    for (word, said) in Pronunciations.respellings {
      #expect(word == word.lowercased())
      #expect(Pronunciations.respell(word) == said)
      #expect(said.allSatisfy { $0.isLetter || " -'".contains($0) })
    }
  }

  @Test(arguments: ["Undeleted files.", "A democracy.", "The sauce is in the pan.", ""])
  func otherWordsAreLeftAlone(text: String) {
    #expect(Pronunciations.respell(text) == text)
  }
}
