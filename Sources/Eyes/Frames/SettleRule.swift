/// When the screen counts as settled after a step (plan 16; docs/research/see-in-time-and-games.md §4.1). Pure: it
/// is told how long ago the step ended and when the newest complete frame arrived, and says whether to wait.
///
/// ScreenCaptureKit sends a complete frame only when something on screen changed, so "no new frame for `quiet`"
/// means the screen is still.
public struct SettleRule: Sendable, Equatable {
  /// The app must see the event before it can draw.
  public var minimum: Duration
  /// No change by then: the step changed nothing that shows, such as a game move into a wall.
  public var firstChange: Duration
  /// This long without a new frame is settled. Longer than 2048's animation steps, shorter than a caret's blink.
  public var quiet: Duration
  /// Never wait longer than this after the step: a video or an animation never settles.
  public var cap: Duration

  public init(
    minimum: Duration = .milliseconds(60), firstChange: Duration = .milliseconds(250),
    quiet: Duration = .milliseconds(150), cap: Duration = .milliseconds(1500)
  ) {
    self.minimum = minimum
    self.firstChange = firstChange
    self.quiet = quiet
    self.cap = cap
  }

  public enum Outcome: Sendable, Equatable {
    /// It changed after the step and then stood still.
    case settled
    /// Nothing changed after the step.
    case unchanged
    /// Still changing when the cap was reached.
    case stillChanging
    /// No stream to watch: Sosia waited `firstChange` instead.
    case unwatched
  }

  public enum Verdict: Sendable, Equatable {
    /// Look again once this long has passed since the step.
    case wait(until: Duration)
    case done(Outcome)
  }

  /// `lastFrame`: when the newest complete frame arrived, relative to the step's end (negative is before it), or nil
  /// if there is none. `sinceStep`: the time since the step ended.
  ///
  /// Quiet counts from the later of the last frame and `minimum`: a frame in the first moments after a step (a
  /// caret's blink, the end of the last move's animation) may not be the step's own change yet, so it can't start
  /// the quiet on its own (plan 16's review).
  public func verdict(lastFrame: Duration?, sinceStep: Duration) -> Verdict {
    if sinceStep < minimum { return .wait(until: minimum) }
    guard let lastFrame, lastFrame > .zero else {
      return sinceStep >= firstChange ? .done(.unchanged) : .wait(until: firstChange)
    }
    let quietFrom = max(lastFrame, minimum)
    if sinceStep - quietFrom >= quiet { return .done(.settled) }
    if sinceStep >= cap { return .done(.stillChanging) }
    return .wait(until: min(quietFrom + quiet, cap))
  }
}
