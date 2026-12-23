import Foundation

/// The kinds of widget the owner can turn on and off (plan 57), in the order Settings lists them.
public enum WidgetKind: String, CaseIterable, Sendable, Identifiable {
  case weather, money
  case written, time

  public var id: Self { self }

  public var title: String {
    switch self {
    case .weather: "Weather"
    case .money: "Currency"
    case .written: "Tables, charts and steps"
    case .time: "World time"
    }
  }

  /// A few words under the title, for a kind that stays on the Mac.
  public var detail: String {
    switch self {
    case .weather: "The forecast, and whether it will rain"
    case .money: "Between two currencies, at the day’s rate"
    case .written: "Drawn from what your model writes"
    case .time: "From this Mac’s clock"
    }
  }

  /// What leaves the Mac for it. Nil: nothing does.
  public var disclosure: Disclosure? {
    switch self {
    case .weather:
      Disclosure(
        brief: "the place to Open-Meteo", sent: "The place you ask about, such as London",
        to: "Open-Meteo, a free weather service")
    case .money:
      Disclosure(
        brief: "the two currencies to Frankfurter",
        sent: "The two currencies, such as pounds and euros. The sum is worked out here",
        to: "Frankfurter, a free service for daily rates")
    case .written, .time: nil
    }
  }

  /// On until the owner says otherwise. One that sends anything never is.
  public var startsOn: Bool { disclosure == nil }

  /// The SF Symbol beside it in Settings.
  public var symbol: String {
    switch self {
    case .weather: "cloud"
    case .money: "sterlingsign.circle"
    case .written: "tablecells"
    case .time: "globe"
    }
  }
}

/// What a widget sends, to whom, and what they can see besides.
public struct Disclosure: Sendable, Equatable {
  /// What and to whom, in a few words: "the place to Open-Meteo".
  public let brief: String
  public let sent: String
  public let to: String
  public let alsoSeen = "This Mac’s internet address, and that Sosia is asking"

  init(brief: String, sent: String, to: String) { (self.brief, self.sent, self.to) = (brief, sent, to) }
}

/// The owner's choice for each kind. One never chosen can be offered; one turned off can't.
public struct WidgetChoices: Codable, Equatable, Sendable {
  /// By the kind's name, so one this build doesn't know stays saved.
  private var answers: [String: Bool] = [:]

  public init() {}

  public init(from decoder: any Decoder) throws {
    answers = try decoder.singleValueContainer().decode([String: Bool].self)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(answers)
  }

  public func isOn(_ kind: WidgetKind) -> Bool { answers[kind.rawValue] ?? kind.startsOn }

  /// Neither turned on nor refused.
  public func isOpen(_ kind: WidgetKind) -> Bool { answers[kind.rawValue] == nil && !kind.startsOn }

  public mutating func set(_ kind: WidgetKind, on: Bool) { answers[kind.rawValue] = on }

  /// The kinds the model may not use: turned off, or refused.
  public var off: [WidgetKind] { WidgetKind.allCases.filter { !isOn($0) && !isOpen($0) } }
}
