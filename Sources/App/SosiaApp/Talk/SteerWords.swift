/// Tells a stop from a change of course, for words the user says while Sosia works on a task (plan 17). A stop cuts
/// the reply and interrupts the brain, as before; anything else steers the task without stopping it. Pure. Holds
/// what the user said: never log it.
nonisolated enum SteerWords {
  /// Phrases that, said alone, stop the task.
  static let stops: Set<String> = [
    "stop", "stop it", "stop that", "stop there", "cancel", "cancel it", "cancel that", "never mind", "nevermind",
    "wait", "hold on", "hang on", "abort", "forget it", "stop doing that", "stop doing it", "wait a second",
    "wait a sec", "wait a minute", "hold on a second", "hold on a sec", "hang on a second", "hang on a sec",
    "one second", "one sec", "just a second",
  ]

  /// Words that don't change what was meant: politeness, hesitation and "no" before a stop.
  static let fillers: Set<String> = ["please", "um", "uh", "erm", "er", "oh", "okay", "ok", "so", "no", "now"]

  /// The ones that mean nothing else. With "Only my voice", only these count from other people (plan 83): somebody on the
  /// phone says "one second" too.
  static let plainStops: Set<String> = [
    "stop", "stop it", "stop that", "stop there", "stop doing that", "stop doing it", "cancel", "cancel it",
    "cancel that",
    "abort",
  ]

  /// Whether the utterance, as a whole, is a stop phrase.
  static func isStop(_ said: String) -> Bool { isOne(of: stops, said) }

  static func isPlainStop(_ said: String) -> Bool { isOne(of: plainStops, said) }

  private static func isOne(of stops: Set<String>, _ said: String) -> Bool {
    let words = normalised(said)
    guard !words.isEmpty else { return false }
    // "Stop, stop" is still a stop.
    var unique: [String] = []
    for word in words where unique.last != word { unique.append(word) }
    return stops.contains(words.joined(separator: " ")) || stops.contains(unique.joined(separator: " "))
  }

  /// Phrases that, said alone, change the pace (plan 18). Anything longer goes to the model, which has a `pace`
  /// tool for the user's own words.
  static let paces: [String: Pace.Change] = [
    "faster": .up, "go faster": .up, "speed up": .up, "quicker": .up, "go quicker": .up, "hurry up": .up,
    "hurry": .up, "fastest": .to(.fastest), "full speed": .to(.fastest), "as fast as you can": .to(.fastest),
    "go as fast as you can": .to(.fastest), "slow down": .down, "slower": .down, "go slower": .down,
    "normal speed": .to(.steady), "normal pace": .to(.steady),
  ]

  /// The change of pace the utterance, as a whole, asks for.
  static func pace(_ said: String) -> Pace.Change? {
    paces[normalised(said).joined(separator: " ")]
  }

  /// Lower case, without punctuation or fillers.
  static func normalised(_ said: String) -> [String] {
    let letters = said.lowercased().map { $0.isLetter || $0.isNumber || $0 == "'" ? $0 : " " }
    return String(letters).split(separator: " ").map(String.init).filter { !fillers.contains($0) }
  }
}
