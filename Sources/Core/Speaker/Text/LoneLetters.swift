/// A letter by itself, respelt as it sounds: Phonon says "Press U." as "Press united", "Command V" as "Command vay" and
/// "Press P." as "Press pay". Letters it says right are left, and so is a run of them ("P N G"). Only Phonon is given
/// this (docs/research/custom-voice.md).
enum LoneLetters {
  /// With their capitals: "Press Yoo." is right and "Press yoo." isn't.
  private static let sounds: [String: String] = [
    "E": "Ee", "J": "Jay", "P": "Pea", "Q": "Kew", "R": "Are", "T": "Tea", "U": "Yoo", "V": "Vii", "W": "Double you",
  ]

  static func respell(_ text: String) -> String {
    letter.replace(text) { m in
      let next = m.index + m.length
      // "J. Smith" is a name, and only a letter that ends its phrase goes wrong. "W" goes wrong anywhere.
      let isInitial =
        next < m.source.length && m.source.character(at: next) == Chars.fullStop
        && m.source.substring(from: next + 1).contains { $0.isLetter || $0.isNumber }
        && !SentenceStart.isNext(m.source, next + 1)
      return isInitial ? m.value : sounds[m.value] ?? m.value
    }
  }

  private static let letter = Pattern(
    #"(?<![\w.'’&/-])(?<!\b\p{Lu}\s)(?:W(?![\w'’&/-]|\s\p{Lu}\b)|[EJPQRTUV](?=[)"”’*]*(?:[,.;:!?…](?!\w)|\s*$)))"#)
}
