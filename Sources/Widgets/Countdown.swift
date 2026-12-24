import Foundation

/// A timer (plan 59). It holds when it ends, not how much is left, so nothing has to tick for it to be right.
public struct Countdown: Sendable, Equatable {
  public var name: String
  public var total: TimeInterval
  /// When it rings. Nil while it is paused.
  public var ends: Date?
  /// What was left when it was paused.
  var pausedLeft: TimeInterval = 0

  public init(_ name: String, _ total: TimeInterval, now: Date = .now) {
    (self.name, self.total, ends) = (name, total, now.addingTimeInterval(total))
  }

  public func left(_ now: Date = .now) -> TimeInterval { max(0, ends?.timeIntervalSince(now) ?? pausedLeft) }
  public var isPaused: Bool { ends == nil }

  public mutating func pause(_ now: Date = .now) {
    guard ends != nil else { return }
    pausedLeft = left(now)
    ends = nil
  }

  public mutating func carryOn(_ now: Date = .now) {
    guard ends == nil else { return }
    ends = now.addingTimeInterval(pausedLeft)
  }

  /// One that has rung starts again with this much.
  public mutating func add(_ more: TimeInterval, _ now: Date = .now) {
    let left = min(left(now) + more, Self.most)
    total = max(total, left)
    if isPaused { pausedLeft = left } else { ends = now.addingTimeInterval(left) }
  }

  static let most: TimeInterval = 24 * 3600

  /// "6:42", or "1:06:42".
  public static func clock(_ left: TimeInterval) -> String {
    let all = Int(left.rounded(.up))
    let (hours, minutes, seconds) = (all / 3600, all / 60 % 60, all % 60)
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, seconds) : String(format: "%d:%02d", minutes, seconds)
  }

  /// What the model asks of a timer.
  public enum Ask: Sendable, Equatable {
    case start(TimeInterval)
    case add(TimeInterval)
    case pause, carryOn, stop

    init?(words: String) {
      let words = words.trimmingCharacters(in: .whitespaces).lowercased()
      switch words {
      case "stop", "cancel", "off", "end": self = .stop
      case "pause": self = .pause
      case "resume", "carry on", "continue": self = .carryOn
      default:
        guard let length = Countdown.length(words.hasPrefix("+") ? String(words.dropFirst()) : words) else {
          return nil
        }
        self = words.hasPrefix("+") ? .add(length) : .start(length)
      }
    }
  }

  /// "9 min", "1 h 30", "1 hour and 30 minutes", "90 s", "4:30", "1:30:00", or "9" for minutes. Nil for anything else,
  /// and for more than a day.
  static func length(_ words: String) -> TimeInterval? {
    // Joining words, and full stops that aren't part of a number.
    let words = words.replacing(#/ and |\.(?!\d)/#, with: " ")
    let parts = words.split(separator: ":").map { Int($0) }
    var total = 0.0
    if parts.count == 2, let minutes = parts[0], let seconds = parts[1] {
      guard (0...1440).contains(minutes), (0..<60).contains(seconds) else { return nil }
      total = Double(minutes) * 60 + Double(seconds)
    } else if parts.count == 3, let hours = parts[0], let minutes = parts[1], let seconds = parts[2] {
      guard (0...24).contains(hours), (0..<60).contains(minutes), (0..<60).contains(seconds) else { return nil }
      total = Double(hours * 3600 + minutes * 60 + seconds)
    } else if parts.count > 1 {
      return nil
    } else {
      var rest = words[...]
      // What a number with no unit means: minutes, or the next size down.
      var next = 60.0
      while true {
        rest = rest.drop { !$0.isNumber && !$0.isLetter && $0 != "." }
        guard !rest.isEmpty else { break }
        let number = rest.prefix { $0.isNumber || $0 == "." }
        guard let amount = Double(number) else { return nil }
        rest = rest.dropFirst(number.count).drop(while: \.isWhitespace)
        let unit = rest.prefix(while: \.isLetter)
        rest = rest.dropFirst(unit.count)
        let size: Double
        switch unit {
        case "h", "hr", "hrs", "hour", "hours": size = 3600
        case "m", "min", "mins", "minute", "minutes": size = 60
        case "s", "sec", "secs", "second", "seconds": size = 1
        case "": size = next
        default: return nil
        }
        next = size / 60
        total += amount * size
      }
    }
    return total >= 1 && total <= most ? total.rounded() : nil
  }

  /// How long, said: "9 minutes", "an hour and 30 minutes", "45 seconds".
  static func said(_ length: TimeInterval) -> String {
    let all = Int(length.rounded())
    let seconds = all % 60 == 1 ? "a second" : "\(all % 60) seconds"
    if all < 60 { return seconds }
    return Trip.said(all / 60) + (all % 60 == 0 ? "" : " and \(seconds)")
  }

  public func card(_ now: Date = .now) -> WidgetCard {
    let isDone = left(now) <= 0
    var card = WidgetCard(
      name, blocks: [.timer(self)],
      buttons: isDone
        ? [.init("Done", .timer(.stop), isMain: true), .init("Add a minute", .timer(.add(60)))]
        : [
          isPaused ? .init("Carry on", .timer(.carryOn)) : .init("Pause", .timer(.pause)),
          .init("Add a minute", .timer(.add(60))),
        ],
      spoken: isDone
        ? "Time’s up."
        : isPaused
          ? "\(name) is paused, with \(Self.said(left(now))) left." : "\(name) is set for \(Self.said(left(now))).",
      summary: isDone
        ? "a timer that has finished"
        : "a timer with \(Self.said(left(now))) left" + (isPaused ? ", paused" : ""))
    card.stay = .own
    return card
  }
}
