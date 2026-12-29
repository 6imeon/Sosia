import Brain

/// What the talk loop does with words while a review is on (plan 106): they are kept, not answered. Nothing here for a talk
/// with no reviews.
nonisolated struct ReviewEar: Sendable {
  var isOn: @Sendable () -> Bool = { false }
  /// On, and what is said now is about it: the owner is in its window.
  var hears: @Sendable () -> Bool = { false }
  /// What was seen while the words were said. It is dropped unless `keep` gets it.
  var claim: @Sendable () -> ReviewWatch? = { nil }
  /// Speech came to nothing.
  var cameToNothing: @Sendable () -> Void = {}
  /// Keeps it as a remark, unless it is for Sosia. `own`: what of it isn't pasted.
  var keep: @Sendable (_ words: String, _ own: String?, ReviewWatch?) async -> ReviewTalk.Kept = { _, _, _ in .notForIt
  }
  /// Remarks the model hasn't been asked about.
  var next: @Sendable () -> ReviewTalk.Ask? = { nil }
  /// A turn that names remarks begins: a pause the owner made by taking the mouse is over, as with any turn.
  var turnBegins: @Sendable () -> Void = {}
  /// Nobody said a word for `quiet`: it pauses.
  var pause: @Sendable () -> Void = {}
  var quiet: Duration = .seconds(600)

  init() {}

  init(_ talk: ReviewTalk, turnBegins: @escaping @Sendable () -> Void = {}) {
    self.turnBegins = turnBegins
    isOn = { talk.desk.isOn }
    hears = { talk.hears }
    claim = { talk.claim() }
    cameToNothing = { talk.cameToNothing() }
    keep = { await talk.keep($0, own: $1, seen: $2) }
    next = { talk.next() }
    pause = { try? talk.desk.pause(true) }
  }
}
