/// The phrases that, said alone, stop Sosia (plan 17). The listener knows them too, as one of them is enough to cut in on
/// Sosia's voice (plan 100). Pure. Holds what the user said: never log it.
public enum StopWords {
  public static let stops: Set<String> = plainStops.union([
    "never mind", "nevermind", "wait", "hold on", "hang on", "forget it", "wait a second", "wait a sec",
    "wait a minute",
    "hold on a second", "hold on a sec", "hang on a second", "hang on a sec", "one second", "one sec", "a second",
    "a sec", "stop talking", "stop speaking", "stop drawing", "stop reading", "stop everything", "stop the story",
    "stop this story", "stop telling the story", "stop telling this story", "stop telling me the story",
    "stop the drawing",
    "end the story", "enough", "that's enough", "i said stop", "be quiet", "quiet", "shut up", "shush",
  ])

  /// The ones that mean nothing else. With "Only my voice", only these count from other people (plan 83): somebody on the
  /// phone says "one second" too.
  public static let plainStops: Set<String> = [
    "stop", "stop it", "stop that", "stop this", "stop there", "stop right there", "stop doing that", "stop doing it",
    "cancel", "cancel it", "cancel that", "abort",
  ]

  /// Words that don't change what was meant: politeness, hesitation and "no" before a stop.
  static let fillers: Set<String> = [
    "please", "um", "uh", "erm", "er", "oh", "okay", "ok", "so", "no", "now",
  ]

  /// More of them, round a stop: "Hey Sosia, can you just stop?"
  static let stopFillers: Set<String> = [
    "hey", "alright", "right", "yeah", "yes", "just", "can", "could", "would", "you", "thanks", "thank", "sosia",
  ]

  /// Whether the utterance, as a whole, is a stop phrase.
  public static func isStop(_ said: String) -> Bool { isOne(of: stops, said) }

  public static func isPlainStop(_ said: String) -> Bool { isOne(of: plainStops, said) }

  private static func isOne(of stops: Set<String>, _ said: String) -> Bool {
    let words = normalised(said).filter { !stopFillers.contains($0) }
    guard !words.isEmpty else { return false }
    // "Stop, stop" is still a stop, and so is "stop it, stop it".
    var unique: [String] = []
    for word in words where unique.last != word { unique.append(word) }
    if stops.contains(words.joined(separator: " ")) || stops.contains(unique.joined(separator: " ")) { return true }
    let half = words.count / 2
    return words.count.isMultiple(of: 2) && words.prefix(half) == words.suffix(half)
      && stops.contains(words.prefix(half).joined(separator: " "))
  }

  /// Lower case, without punctuation or fillers.
  public static func normalised(_ said: String) -> [String] {
    let letters = said.lowercased().map { $0.isLetter || $0.isNumber || $0 == "'" ? $0 : $0 == "’" ? "'" : " " }
    return String(letters).split(separator: " ").map(String.init).filter { !fillers.contains($0) }
  }
}
