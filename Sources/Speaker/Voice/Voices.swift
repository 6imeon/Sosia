/// The voices Sosia can speak with: the `voice` setting. Every Phonon voice falls back to Apple's when the model isn't
/// installed or fails.
public enum VoiceChoice: String, CaseIterable, Sendable {
  /// Made for Sosia (plan 45).
  case deepCalmMan
  case lowCalmWoman
  /// Spark's voice. Before plan 45 it was saved as "phonon". That name is left unknown on purpose, so settings saved
  /// then move to the new standard voice.
  case maeve
  /// Apple's voice, the best British one installed.
  case apple

  /// The voice when none is chosen, or the chosen one is unknown.
  public static let standard = VoiceChoice.deepCalmMan

  /// What Settings calls it.
  public var title: String {
    switch self {
    case .deepCalmMan: "Deep calm man"
    case .lowCalmWoman: "Low calm woman"
    case .maeve: "Maeve"
    case .apple: "Apple"
    }
  }

  /// Phonon's name for the voice; nil for Apple's.
  var phononName: String? {
    switch self {
    case .deepCalmMan: OwnVoices.deepCalmMan
    case .lowCalmWoman: OwnVoices.lowCalmWoman
    case .maeve: "Maeve"
    case .apple: nil
    }
  }

  /// The voice to speak with.
  public func make(appleIdentifier: String? = nil) -> any TextToSpeech {
    let apple = AppleVoice(identifier: appleIdentifier)
    guard let phononName else { return apple }
    return FallbackVoice(primary: PhononVoice(voice: phononName), fallback: apple)
  }
}
