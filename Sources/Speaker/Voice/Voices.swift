/// The voices Sosia can speak with: the `voice` setting.
public enum VoiceChoice: String, CaseIterable, Sendable {
  /// Apple's voice, the best British one installed.
  case apple
  /// Phonon (Spark's voice, Maeve), falling back to Apple's when its model isn't installed or fails.
  case phonon

  /// The voice to speak with.
  public func make(appleIdentifier: String? = nil) -> any TextToSpeech {
    let apple = AppleVoice(identifier: appleIdentifier)
    switch self {
    case .apple: return apple
    case .phonon: return FallbackVoice(primary: PhononVoice(), fallback: apple)
    }
  }
}
