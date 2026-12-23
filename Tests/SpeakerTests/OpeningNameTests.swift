import Testing

@testable import Speaker

@Suite struct OpeningNameTests {
  @Test(arguments: [
    ("Say name.", ", Say naym."), ("Your name is Sam.", ", Your naym is Sam."), ("Click “Name”.", ", Click “naym”."),
    ("“Your name” is empty.", ", “Your naym” is empty."), (", enable name.", ", enable naym."),
    ("What's your name?", "What's your name?"), ("The name is taken.", "The name is taken."),
    ("Same name.", "Same name."), ("Click Rename.", "Click Rename."), ("I named it.", "I named it."),
    ("Name it.", "Name it."), ("", ""),
  ])
  func nameIsRespeltAsTheSecondWord(text: String, said: String) {
    #expect(OpeningName.respell(text) == said)
  }
}
