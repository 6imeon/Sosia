// Ported from Spark: backend/src/Spark.Speech/Listening/ListenEvent.cs. Same events; Spark's JSON names dropped.

/// What the listener heard and decided. `atMs` is when, in milliseconds of audio heard since listening began. Only
/// `words`, `turnEnded` and `someoneElse` carry what was said: never log them. `description` leaves the words out.
public enum ListenEvent: Sendable, Equatable, CustomStringConvertible {
  /// Speech began 0.2 s ago: Listening.
  case speechStarted(atMs: Int64)
  /// 0.2 s of silence: a pause.
  case speechStopped(atMs: Int64)
  /// The words since the last pause, for the screen; `ms` is Parakeet's time.
  case words(atMs: Int64, text: String, ms: Double)
  /// Smart Turn's answer at a pause: finished above 0.5. `ms` is its time.
  case turnDecision(atMs: Int64, finished: Bool, probability: Float, ms: Double)
  /// The turn is over: its words go to the brain as the person's turn.
  case turnEnded(atMs: Int64, text: String, reason: TurnEndReason)
  /// Speech over the assistant's voice lasted 0.4 s and had two words or more, or was a stop phrase: stop speaking; the turn goes on.
  case interrupted(atMs: Int64)
  /// Speech that made no turn: over the assistant's voice without interrupting (a backchannel, or echo), or with no
  /// words at all (a cough). Its words, if any, are dropped.
  case speechIgnored(atMs: Int64)
  /// With "Only my voice" on (plan 83; not in Spark), something short that somebody else said, or anything in a voice that
  /// was almost the owner's (`mayBeOwner`). It made no turn; a stop counts from anyone.
  case someoneElse(atMs: Int64, text: String, mayBeOwner: Bool)
  /// "Only my voice" can't tell voices apart any more: everybody is heard from here.
  case hearsEveryone(atMs: Int64)

  public var atMs: Int64 {
    switch self {
    case .speechStarted(let at), .speechStopped(let at), .interrupted(let at), .speechIgnored(let at): at
    case .words(let at, _, _), .turnDecision(let at, _, _, _), .turnEnded(let at, _, _): at
    case .someoneElse(let at, _, _), .hearsEveryone(let at): at
    }
  }

  public var description: String {
    switch self {
    case .speechStarted(let at): "\(at) speech started"
    case .speechStopped(let at): "\(at) speech stopped"
    case .words(let at, _, let ms): "\(at) words (\(Int(ms)) ms)"
    case .turnDecision(let at, let finished, let probability, _): "\(at) decision \(finished) \(probability)"
    case .turnEnded(let at, _, let reason): "\(at) turn ended (\(reason))"
    case .interrupted(let at): "\(at) interrupted"
    case .speechIgnored(let at): "\(at) speech ignored"
    case .someoneElse(let at, _, _): "\(at) someone else"
    case .hearsEveryone(let at): "\(at) hears everyone"
    }
  }
}

public enum TurnEndReason: String, Sendable {
  /// Smart Turn said finished.
  case smartTurn
  /// Smart Turn said unfinished, but the words end a sentence, and 0.3 s passed.
  case finishedSentence
  /// 3 s of silence, whatever Smart Turn said.
  case silence
  /// The hold-to-talk key was let go (plan 69).
  case released
}
