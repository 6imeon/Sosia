import Eyes
import Synchronization

/// How fast Sosia acts, like Skydive's action speed (docs/plan/18-pace.md; research steering-checklist-pace.md
/// §3.3). Pace changes only what is shown and the waits between steps, never what is allowed: the confirm gate,
/// the user's input pausing Sosia, Stop, the risk rules and the settle rule's minimum stay as they are.
nonisolated enum Pace: String, CaseIterable, Codable, Sendable {
  case steady
  case quick
  case fastest

  /// A spoken or asked-for change of pace.
  enum Change: Equatable, Sendable {
    case up
    case down
    case to(Pace)
  }

  var name: String {
    switch self {
    case .steady: "Steady"
    case .quick: "Quick"
    case .fastest: "Fastest"
    }
  }

  /// The ghost pointer's travel time as a share of Steady's; 0 means it jumps.
  var pointerScale: Double {
    switch self {
    case .steady: 1
    case .quick: 0.5
    case .fastest: 0
    }
  }

  /// The gap between the keys of one `key` sequence, so a game sees each one (research see-in-time-and-games.md
  /// §4.4). Steady's 120 ms was the gap before pace existed.
  var keyGap: Duration {
    switch self {
    case .steady: .milliseconds(120)
    case .quick: .milliseconds(60)
    case .fastest: .milliseconds(30)
    }
  }

  /// The gap between two gestures of a drawing. Its pastes, presses and drags have waits of their own, so a breath is
  /// enough (plans 97 and 122).
  var drawingGap: Duration { min(keyGap, .milliseconds(40)) }

  /// The longest Sosia waits for the screen to settle after a step. The minimum wait never changes.
  var settleCap: Duration {
    switch self {
    case .steady: SettleRule().cap
    case .quick: .milliseconds(1000)
    case .fastest: .milliseconds(700)
    }
  }

  /// What the model is told when the pace changes.
  var note: String {
    switch self {
    case .steady: "pace: Steady. Back to the normal pace: look as usual."
    case .quick: "pace: Quick. Go faster: send longer batches, look only when you need to."
    case .fastest: "pace: Fastest. As fast as you can: longest batches, look only after each batch."
    }
  }

  var faster: Pace {
    switch self {
    case .steady: .quick
    case .quick, .fastest: .fastest
    }
  }

  var slower: Pace {
    switch self {
    case .steady, .quick: .steady
    case .fastest: .quick
    }
  }

  func applying(_ change: Change) -> Pace {
    switch change {
    case .up: faster
    case .down: slower
    case .to(let pace): pace
    }
  }
}

/// The pace now, shared by the conversation (spoken changes), the tools (key gap, settle cap, the `pace` tool)
/// and the overlay (pointer travel). A pace the model hasn't heard of is owed to it: the next acting step's result
/// carries the note.
nonisolated final class PaceSetting: Sendable {
  private struct State {
    var pace: Pace = .steady
    /// The pace the model last heard of. It starts from Steady, which the prompt describes, so a chosen pace
    /// other than Steady is owed from the first step.
    var heard: Pace = .steady
    /// What the model had heard before this turn's note went out, in case the turn is cut and the note is lost.
    var heardBefore: Pace?
  }

  private let state = Mutex(State())
  /// Shows the pace: the pointer's travel. It is handed the setting, not the pace, so a late call shows the pace as it
  /// is then, not as it was.
  private let shown: @Sendable (PaceSetting) -> Void

  init(shown: @escaping @Sendable (PaceSetting) -> Void = { _ in }) {
    self.shown = shown
  }

  var current: Pace { state.withLock { $0.pace } }

  /// Changes the pace at once, owing the model the note. With `tell` false the caller says the note itself (the
  /// `pace` tool, in its result), so nothing is owed.
  @discardableResult
  func change(_ change: Pace.Change, tell: Bool = true) -> Pace {
    let (pace, changed) = state.withLock { state -> (Pace, Bool) in
      let old = state.pace
      state.pace = old.applying(change)
      if !tell { state.heard = state.pace }
      return (state.pace, state.pace != old)
    }
    if changed { shown(self) }
    return pace
  }

  /// Back to the chosen pace, on wake and sleep. The model hears of it unless it is Steady.
  func reset(to pace: Pace) {
    state.withLock { $0 = State(pace: pace) }
    shown(self)
  }

  /// The note the model is owed, once.
  func takeNote() -> String? {
    state.withLock { state in
      guard state.heard != state.pace else { return nil }
      if state.heardBefore == nil { state.heardBefore = state.heard }
      state.heard = state.pace
      return state.pace.note
    }
  }

  /// A new turn: notes taken so far reached the model.
  func turnStarted() {
    state.withLock { $0.heardBefore = nil }
  }

  /// The turn was cut, and a note taken in it may have gone with a result the model never read: owe it again.
  func turnCut() {
    state.withLock { state in
      if let before = state.heardBefore { state.heard = before }
      state.heardBefore = nil
    }
  }
}
