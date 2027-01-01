import Foundation

/// How big a card is drawn (plan 115): so many times its usual size, or as big as fits in a share of the screen.
public enum CardSize: Codable, Equatable, Hashable, Sendable {
  case times(Double)
  /// From nought to one, of the screen's width and of its height, whichever the card fills first.
  case screen(Double)

  public static let usual = CardSize.times(1)
  /// Any smaller and it can't be read.
  public static let least = 0.5
  /// Past the edge of any screen: without an end, "smaller" would first have to undo what nobody saw.
  static let most = 10.0

  /// As the model writes it: "60%" of the screen, or "1.5" times.
  public init?(words: String) {
    let words = words.trimmingCharacters(in: .whitespaces).lowercased()
    if words.hasSuffix("%") {
      guard let share = Double(words.dropLast()), share > 0, share <= 100 else { return nil }
      self = .screen(share / 100)
    } else {
      guard let times = Double(words.hasSuffix("x") ? String(words.dropLast()) : words), times > 0, times.isFinite
      else { return nil }
      self = .times(times)
    }
  }

  /// How many times its usual size a card is drawn, never past the edges of the screen. `card` is its usual size.
  public func zoom(of card: CGSize, on screen: CGSize) -> Double {
    guard card.width > 0, card.height > 0 else { return 1 }
    let whole = min(screen.width / card.width, screen.height / card.height)
    let asked =
      switch self {
      case .times(let times): times
      case .screen(let share): whole * share
      }
    // One as tall as the screen at its usual size has lost what didn't fit already, so it isn't made smaller too.
    return max(Self.least, min(asked, max(1, whole * 0.96)))
  }

  func changed(by times: Double) -> CardSize {
    switch self {
    case .times(let old): .times(min(Self.most, max(Self.least, old * times)))
    case .screen(let old): .screen(min(1, old * times))
    }
  }

  public var words: String {
    switch self {
    case .usual: "the usual size"
    case .times(let times): "\(times.formatted(.number.precision(.fractionLength(0...1)))) times the usual size"
    case .screen(let share): "\(Int((share * 100).rounded()))% of the screen"
    }
  }
}

/// A change the owner asked for: a size, or bigger or smaller than it is now.
public enum CardResize: Equatable, Sendable {
  case to(CardSize)
  case by(Double)

  /// `now` is the size it has.
  public func size(from now: CardSize) -> CardSize {
    switch self {
    case .to(let size): size
    case .by(let times): now.changed(by: times)
    }
  }
}
