/// "Name" as the second word of what is said: Phonon's standard voice says "Say name" as "sigh nine" and "Your name is
/// Sam" as "your nine". The spelling and the comma are both needed, and the comma adds no pause. "Name" is right further
/// in, and `SmallLetters` sees to it as the first word. Only Phonon is given this (docs/research/custom-voice.md).
enum OpeningName {
  static func respell(_ text: String) -> String {
    second.replace(text, ", $1naym")
  }

  /// "The name", "a name" and "same name" are said right as they are.
  private static let second = Pattern(
    #"^(?:, )?(["“‘'(]*(?!(?:the|an?|same)\s)[\w'’]+,?\s+["“‘']?)name(?![\w-])"#, ignoreCase: true)
}
