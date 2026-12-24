import Foundation

/// What a widget shows (plan 57). It holds facts and words, never how they look. It can hold what the owner asked about:
/// never log it.
public struct WidgetCard: Sendable, Equatable {
  public var title: String
  public var blocks: [Block]
  public var buttons: [Button]
  /// Who the facts came from, as their terms ask.
  public var source: String?
  /// Where the source asks to be credited, opened by a click.
  public var sourcePage: URL?
  /// One short line said aloud when replies are spoken.
  public var spoken: String?
  /// What it shows, for the model's next turn.
  public var summary: String
  /// Its title for the model, when the one on the card says where the Mac is.
  public var toldTitle: String?

  public init(
    _ title: String, blocks: [Block] = [], buttons: [Button] = [], source: String? = nil, spoken: String? = nil,
    summary: String = ""
  ) {
    (self.title, self.blocks, self.buttons) = (title, blocks, buttons)
    (self.source, self.spoken, self.summary) = (source, spoken, summary)
  }

  public var trip: Trip? {
    if case .trip(let trip)? = blocks.first { trip } else { nil }
  }

  /// Every button on it now, the ones of the way in view too.
  public var shownButtons: [Button] { buttons + (trip?.way?.buttons ?? []) }

  public enum Block: Sendable, Equatable {
    case figure(String, words: String, symbol: Symbol?)
    case facts([Fact])
    /// A curve through its points, each with its value above and its label below.
    case line([Point], unit: String)
    case bars([Point])
    /// Chances from 0 to 100, as upright bars.
    case chances([Point])
    case days([Day])
    case table(header: [String], rows: [[String]])
    case items([String])
    /// A time or a number, and what goes with it.
    case times([Fact])
    case cities([City])
    case exchange(Exchange)
    case trip(Trip)
    case departures([Departure])
    case words(String)
  }

  public struct Fact: Sendable, Equatable {
    public var name: String
    public var value: String
    public init(_ name: String, _ value: String) { (self.name, self.value) = (name, value) }
  }

  public struct Point: Sendable, Equatable {
    public var label: String
    public var value: Double
    /// The value as the model wrote it, when it is more than a number: "£45", "828 m".
    public var words: String?
    public init(_ label: String, _ value: Double, words: String? = nil) {
      (self.label, self.value, self.words) = (label, value, words)
    }
  }

  public struct Day: Sendable, Equatable {
    public var name: String
    public var symbol: Symbol
    public var high: Int
    public var low: Int
    public init(_ name: String, _ symbol: Symbol, high: Int, low: Int) {
      (self.name, self.symbol, self.high, self.low) = (name, symbol, high, low)
    }
  }

  public struct City: Sendable, Equatable {
    public var name: String
    public var zone: TimeZone
    public init(_ name: String, _ zone: TimeZone) { (self.name, self.zone) = (name, zone) }
  }

  /// An amount the owner can change without another question.
  public struct Exchange: Sendable, Equatable {
    public var amount: Double
    public var from: String
    public var to: String
    public var rate: Double

    public init(amount: Double, from: String, to: String, rate: Double) {
      (self.amount, self.from, self.to, self.rate) = (amount, from, to, rate)
    }

    /// The slider's step and its end: the amount sits a quarter of the way along.
    public var step: Double { max(pow(10, (log10(max(amount, 1))).rounded(.down) - 1), 0.01) }
    public var most: Double { max(amount * 4, step * 10) }

    public static func words(_ amount: Double, _ code: String) -> String {
      let style = FloatingPointFormatStyle<Double>.Currency(code: code, locale: Locale(identifier: "en_GB"))
        .presentation(.narrow)
      return amount.formatted(amount == amount.rounded() ? style.precision(.fractionLength(0)) : style)
    }
  }

  public struct Button: Sendable, Equatable, Identifiable {
    public enum Action: Sendable, Equatable {
      /// Only ever an address Sosia made itself.
      case open(URL)
      case turnOn(WidgetKind)
      case notNow(WidgetKind)
    }

    public var title: String
    public var action: Action
    public var isMain: Bool
    public var id: String { title }

    public init(_ title: String, _ action: Action, isMain: Bool = false) {
      (self.title, self.action, self.isMain) = (title, action, isMain)
    }
  }

  /// A small picture. The model names one by its word; a word that isn't here shows none.
  public enum Symbol: String, Sendable, CaseIterable {
    case sun, moon, partly, cloud, fog, drizzle, rain, snow, storm, wind
    case star, clock, run, money, book, food, plane, train, car, bike, walk, heart, check, warning, idea, music, home,
      people, calendar, map, phone, computer, medal, leaf, flag

    public init?(word: String) {
      let word = word.trimmingCharacters(in: .whitespaces).lowercased()
      guard let symbol = Symbol(rawValue: word) ?? Self.others[word] else { return nil }
      self = symbol
    }

    private static let others: [String: Symbol] = [
      "sunny": .sun, "clear": .sun, "cloudy": .cloud, "overcast": .cloud, "rainy": .rain, "thunder": .storm,
      "time": .clock, "timer": .clock, "running": .run, "fitness": .run, "tick": .check, "flight": .plane,
      "cycling": .bike, "walking": .walk, "health": .heart, "trophy": .medal, "award": .medal, "light": .idea,
      "house": .home, "date": .calendar, "location": .map, "laptop": .computer, "nature": .leaf,
    ]
  }

  /// The card that offers a kind the owner hasn't chosen yet: what would be sent, and two buttons.
  public static func offer(_ kind: WidgetKind) -> WidgetCard? {
    guard let disclosure = kind.disclosure else { return nil }
    return WidgetCard(
      kind == .location ? "Use My location?" : "Turn on the \(kind.title) widget?",
      blocks: [
        .words(
          "It sends \(disclosure.brief). They also see "
            + disclosure.alsoSeen.prefix(1).lowercased() + disclosure.alsoSeen.dropFirst() + "."
            + (disclosure.extra.map { " \($0)." } ?? ""))
      ],
      buttons: [Button("Turn on", .turnOn(kind), isMain: true), Button("Not now", .notNow(kind))],
      spoken: kind == .location
        ? "I can’t see where you are yet. You can turn that on here."
        : "The \(kind.title.lowercased()) widget is off. You can turn it on here.",
      summary: "an offer to turn on the \(kind.title) widget, waiting for the user's click")
  }
}

/// Text from outside, made safe to show and to hand to the model: one line, and short.
func plain(_ text: String, limit: Int = 60) -> String {
  let line = text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) || $0 == " " }
  return String(String(String.UnicodeScalarView(line)).replacing("<", with: "").replacing(">", with: "").prefix(limit))
    .trimmingCharacters(in: .whitespaces)
}
