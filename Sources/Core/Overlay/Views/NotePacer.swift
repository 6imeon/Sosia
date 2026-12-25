import CoreGraphics
import Foundation

/// How fast a note's words show (plan 54). They arrive in bursts with gaps between; shown as they land, they stutter.
/// The more that wait, the faster they go, so a gap is covered by what is left. The numbers are the owner's pick,
/// `docs/design/notes-card.html`. Pure: the overlay's frame clock drives it.
nonisolated struct NotePacer: Equatable {
  /// What is waiting would show within this, at the speed of the moment.
  static let catchUp = 0.34
  /// Letters a second.
  static let slowest = 60.0
  static let fastest = 230.0
  /// Once the last word is in, the rest takes this long at most.
  static let tail = 0.42
  static let slowestTail = 120.0
  /// Letters laid out before they show, so the card is there before its words and none of them changes line.
  static let lead = 16.0

  /// Letters shown so far.
  private(set) var shown = 0.0
  private var speed = 0.0
  private var tailSpeed: Double?

  /// Moves on by `dt` seconds. `ready` is how many letters have come; `ended`, that no more will.
  mutating func step(dt: Double, ready: Double, ended: Bool) {
    let waiting = ready - shown
    if !ended { tailSpeed = nil }
    if ended, tailSpeed == nil, waiting > 0 { tailSpeed = max(Self.slowestTail, waiting / Self.tail) }
    guard waiting > 0 else {
      speed = 0
      return
    }
    if let tailSpeed {
      // Straight to its speed, so the last word is never later than `tail`.
      speed = tailSpeed
    } else {
      let wanted = min(Self.fastest, max(Self.slowest, waiting / Self.catchUp))
      speed += (wanted - speed) * (1 - exp(-dt / 0.07))
    }
    shown = min(ready, shown + max(speed, Self.slowest * 0.6) * dt)
  }

  /// The words changed: what waits now has a pace of its own, whatever the last of the old ones had.
  mutating func wordsChanged() { tailSpeed = nil }

  /// Goes to `letters`: the words after it changed, or it was laid out afresh.
  mutating func move(to letters: Double) {
    shown = letters
    tailSpeed = nil
  }
}

/// One edge of the card on a spring that never overshoots, so words never stick out of it or see it wobble.
nonisolated struct NoteSpring: Equatable {
  /// Its stiffness: 900 in the mockup, so 30 a second.
  private static let rate = 30.0
  private(set) var value: CGFloat
  var target: CGFloat
  private var speed: CGFloat = 0

  init(_ value: CGFloat) {
    self.value = value
    target = value
  }

  var settled: Bool { value == target }

  /// The exact motion over `dt`, so a slow frame can't upset it.
  mutating func step(dt: Double) {
    guard !settled else { return }
    let away = value - target
    let pull = (speed + Self.rate * away) * dt
    let left = exp(-Self.rate * dt)
    value = target + (away + pull) * left
    speed = (speed - Self.rate * pull) * left
    if abs(value - target) < 0.05, abs(speed) < 1 { jump() }
  }

  mutating func jump() {
    value = target
    speed = 0
  }
}
