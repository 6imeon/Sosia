import Testing

@testable import Speaker

@Suite struct LoneLettersTests {
  @Test(arguments: [
    ("Press U.", "Press Yoo."), ("Press Command V", "Press Command Vii"),
    ("Press P, then wait.", "Press Pea, then wait."),
    ("Press T. Then wait.", "Press Tea. Then wait."), ("Press W to close it.", "Press Double you to close it."),
    ("Is it \"E\"?", "Is it \"Ee\"?"), ("ten eighty P.", "ten eighty Pea."),
  ])
  func aLetterThatEndsItsPhraseIsRespelt(text: String, said: String) {
    #expect(LoneLetters.respell(text) == said)
  }

  @Test(arguments: [
    "Press S.", "Press V to paste.", "photo dot P N G.", "Ask J. Smith.", "The UK.", "R&R.", "Plan B.", "A T-shirt.",
    "J.R.",
    "He said I.", "",
  ])
  func otherLettersAreLeftAlone(text: String) {
    #expect(LoneLetters.respell(text) == text)
  }
}
