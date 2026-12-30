/// What the talk loop knows of a presentation (plan 111). Nothing here for a talk with none.
nonisolated struct ShowEar: Sendable {
  /// One is on, running or paused: others are in the room, so only speech with Sosia's name is for it.
  var isOn: @Sendable () -> Bool = { false }
  /// What it was saying was cut.
  var cut: @Sendable () -> Void = {}
  /// Its name was said and nothing more. `isSaying`: it was in the middle of its script.
  var called: @Sendable (_ isSaying: Bool) -> Void = { _ in }
}
