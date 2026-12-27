import Listener

/// Tells a stop from a change of course, for words the user says while Sosia works on a task (plan 17). A stop cuts
/// the reply and interrupts the brain, as before; anything else steers the task without stopping it. Pure. Holds
/// what the user said: never log it.
nonisolated enum SteerWords {
  /// Whether the utterance, as a whole, is a stop phrase, with or without the name Sosia is called by.
  static func isStop(_ said: String, name: CallName = .sosia) -> Bool {
    StopWords.isStop(said) || StopWords.isStop(name.removed(from: said))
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
    paces[StopWords.normalised(said).joined(separator: " ")]
  }
}
