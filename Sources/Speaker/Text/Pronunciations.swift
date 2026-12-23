/// Words Phonon says wrongly in every voice, respelt so that it says them right (docs/research/custom-voice.md). Only
/// the voice sees this; the text on screen keeps its spelling. A word goes in only after its respelling has been heard
/// right in each of Sosia's Phonon voices, alone and in a sentence.
enum Pronunciations {
  /// Lower case, as whole words.
  static let respellings: [String: String] = [
    // Said "dell-it-id" when it stands alone.
    "deleted": "deleeted",
    // Said "dem-a-cra-sees".
    "democracies": "di-mockracies",
    // Said "a-pet-um".
    "epitome": "epittomee",
    // Said "green-itch".
    "greenwich": "grenidge",
    // Said "hyper-bowl".
    "hyperbole": "hyperbolly",
    // Said with the g of "go".
    "margarine": "marjarine",
    // Said "pluff".
    "plough": "plao",
    // Said "saw-sa-pan".
    "saucepan": "sauce pan",
    "saucepans": "sauce pans",
  ]

  static func respell(_ text: String) -> String {
    words.replace(text) { m in
      guard let said = respellings[m.value.lowercased()] else { return m.value }
      guard let first = m.value.utf16.first, Chars.isUpper(first) else { return said }
      return said.prefix(1).uppercased() + said.dropFirst()
    }
  }

  private static let words = Pattern(
    #"\b(?:"# + respellings.keys.sorted().joined(separator: "|") + #")\b"#, ignoreCase: true)
}
