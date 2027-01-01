import Foundation

/// The kinds of widget the owner can turn on and off (plan 57), in the order Settings lists them.
public enum WidgetKind: String, CaseIterable, Sendable, Identifiable {
  case weather, news, money, trip, flight, fares, location
  case written, timer, list, time, mac, day

  public var id: Self { self }

  public var title: String {
    switch self {
    case .weather: "Weather"
    case .news: "News"
    case .money: "Currency"
    case .trip: "Directions and departures"
    case .location: "My location"
    case .written: "Tables, charts and steps"
    case .time: "World time"
    case .flight: "Flight status"
    case .fares: "Flight prices"
    case .timer: "Timers"
    case .list: "Lists"
    case .mac: "This Mac"
    case .day: "Calendar"
    }
  }

  /// A few words under the title, for a kind that stays on the Mac.
  public var detail: String {
    switch self {
    case .weather: "The forecast, and whether it will rain"
    case .news: "The headlines, from the papers you choose"
    case .money: "Between two currencies, at the day’s rate"
    case .trip: "How to get somewhere, and what leaves next"
    case .location: "For questions about here"
    case .written: "Drawn from what your model writes"
    case .time: "From this Mac’s clock"
    case .flight: "Whether it is on time"
    case .fares: "What it costs to fly somewhere"
    case .timer: "Run on this Mac, even with Sosia asleep"
    case .list: "Tick things off"
    case .mac: "Battery, storage and memory"
    case .day: "macOS asks you once"
    }
  }

  /// What leaves the Mac for it. Nil: nothing does.
  public var disclosure: Disclosure? {
    switch self {
    case .weather:
      Disclosure(
        brief: "the place to Open-Meteo", sent: "The place you ask about, such as London",
        to: "Open-Meteo, a free weather service")
    case .news:
      Disclosure(
        brief: "a request for the headlines to the publishers you turn on",
        sent: "That you want the front page or a section, such as Markets. A word you ask about stays here",
        to: "The Financial Times, the BBC, NPR or a site you add",
        extra: "Your model never gets a headline, and none is kept. A myFT link tells the FT it is you")
    case .money:
      Disclosure(
        brief: "the two currencies to Frankfurter",
        sent: "The two currencies, such as pounds and euros. The sum is worked out here",
        to: "Frankfurter, a free service for daily rates")
    case .trip:
      Disclosure(
        brief: "the trip to Apple, TfL and Transitous", sent: "Where the trip starts and ends and when, or the stop",
        to: "Apple Maps for finding places, maps, walking, cycling and driving. TfL for public transport in London. "
          + "Transitous, run by volunteers, for public transport elsewhere",
        extra:
          "All of the ways are asked for at once. Transitous also gets Sosia’s version, and its GitHub page as the contact"
      )
    case .location:
      Disclosure(
        brief: "where you are, when you ask about “here”, to Apple and the services of widgets you use",
        sent:
          "Where this Mac is, only for a question about “here”, such as “from here”. Weather gets it to the nearest kilometre",
        to: "The services of the widgets you have turned on, and Apple to name the town. macOS asks you once",
        extra: "Your model isn’t told the place, only what the answer is")
    case .flight:
      Disclosure(
        brief: "the flight number to FlightAware", sent: "The flight number and your key", to: "FlightAware",
        alsoSeen: "Which account is asking, from your key, this Mac’s internet address, and that Sosia is asking")
    case .fares:
      Disclosure(
        brief: "the trip to your model’s web search", sent: "Where and when you want to fly",
        to: "Your model’s maker, which searches the web for prices",
        alsoSeen: "Nothing more than with any question you ask")
    case .written, .timer, .list, .time, .mac, .day: nil
    }
  }

  /// What the owner's model hears of one that stays on the Mac, when it isn't what the model wrote itself.
  public var told: String? {
    switch self {
    case .day: "Your model hears only how many events there are"
    case .mac: "Your model hears the figures, but not which apps are open"
    case .timer: "Your model hears each timer’s name and what is left"
    default: nil
    }
  }

  /// On until the owner says otherwise. One that sends anything never is, nor one that macOS asks about.
  public var startsOn: Bool { disclosure == nil && self != .day }

  /// It needs a key of the owner's.
  public var needsKey: Bool { self == .flight }

  /// The SF Symbol beside it in Settings.
  public var symbol: String {
    switch self {
    case .weather: "cloud"
    case .news: "newspaper"
    case .money: "sterlingsign.circle"
    case .trip: "point.topleft.down.to.point.bottomright.curvepath"
    case .location: "location"
    case .written: "tablecells"
    case .time: "globe"
    case .flight: "airplane"
    case .fares: "tag"
    case .timer: "timer"
    case .list: "checklist"
    case .mac: "laptopcomputer"
    case .day: "calendar"
    }
  }
}

/// What a widget sends, to whom, and what they can see besides.
public struct Disclosure: Sendable, Equatable {
  /// What and to whom, in a few words: "the place to Open-Meteo".
  public let brief: String
  public let sent: String
  /// Anything more one of them gets, said on the offer too.
  public let extra: String?
  public let to: String
  public let alsoSeen: String

  init(
    brief: String, sent: String, to: String, extra: String? = nil,
    alsoSeen: String = "This Mac’s internet address, and that Sosia is asking"
  ) {
    (self.brief, self.sent, self.to, self.extra, self.alsoSeen) = (brief, sent, to, extra, alsoSeen)
  }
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
