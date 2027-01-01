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
  public var stay = Stay.glance
  /// What it is about, where its parts don't say.
  public var subject: Subject?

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

  public var timer: Countdown? {
    if case .timer(let timer)? = blocks.first { timer } else { nil }
  }

  public var camera: Camera? {
    if case .camera(let camera)? = blocks.first { camera } else { nil }
  }

  public var agents: Agents? {
    if case .agents(let agents)? = blocks.first { agents } else { nil }
  }

  /// An agent's own card, in its colours.
  public var ask: AgentAsk? {
    if case .asks(let ask)? = blocks.first { ask } else { nil }
  }

  /// Things to say to Sosia (plan 96).
  public var ideas: [Idea]? {
    if case .ideas(let ideas)? = blocks.first { ideas } else { nil }
  }

  /// A newspaper's headlines (plan 114). They never go to the model.
  public var paper: Paper? {
    if case .paper(let paper)? = blocks.first { paper } else { nil }
  }

  /// A video followed together (plan 119). What it says never goes to the model with a turn.
  public var watch: Watch? {
    if case .watch(let watch)? = blocks.first { watch } else { nil }
  }

  /// Every button on it now, the ones of the way in view too.
  public var shownButtons: [Button] { buttons + (trip?.way?.buttons ?? []) }

  public enum Subject: Sendable, Equatable {
    /// The weather it tells of.
    case sky(Symbol, isDay: Bool)
    /// The day of the month.
    case day(Int)
    case mac
  }

  /// How long it stays.
  public enum Stay: Sendable {
    /// A minute and a half: enough to read.
    case glance
    /// Until it is closed, or Sosia is stopped.
    case untilClosed
    /// The owner's own, such as a timer: only their × or it being done takes it away.
    case own
  }

  public struct Tick: Sendable, Equatable {
    /// Its place among the card's things to tick, as two can have the same words.
    public var id = 0
    public var words: String
    public var isDone: Bool
  }

  public struct Event: Sendable, Equatable {
    public var time: String
    public var title: String
    public var detail: String?
    /// Its calendar's, as 0xRRGGBB.
    public var colour: UInt32
    public var isPast: Bool
  }

  public struct Flight: Sendable, Equatable {
    public struct End: Sendable, Equatable {
      public var code: String
      public var time: String
      /// The time it should have been.
      public var was: String?
    }
    public var status: String
    public var isTrouble: Bool
    public var from: End
    public var to: End
  }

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
    case timer(Countdown)
    /// Things to tick off, and whether each is.
    case ticks([Tick])
    case events([Event])
    case flight(Flight)
    case fares([Fare])
    case departures([Departure])
    case camera(Camera)
    case agents(Agents)
    case asks(AgentAsk)
    case ideas([Idea])
    case paper(Paper)
    case watch(Watch)
    case words(String)
  }

  /// The front of a newspaper (plan 114): the first story is the big one.
  public struct Paper: Sendable, Equatable {
    public var name: String
    /// The part of it, or the word looked for.
    public var part: String?
    public var day: Date
    public var stories: [Story]
    /// Where its stories are.
    public var sites: [String] = []
  }

  public struct Story: Sendable, Equatable {
    public var title: String
    public var line: String
    public var at: Date?
    /// On the publisher's own site.
    public var page: URL
  }

  /// Something to say to Sosia (plan 96), and what has to be turned on first, if anything.
  public struct Idea: Sendable, Equatable, Identifiable {
    public var id: String
    public var words: String
    public var needs: String?
    public init(id: String, words: String, needs: String? = nil) {
      (self.id, self.words, self.needs) = (id, words, needs)
    }
  }

  /// A camera's picture (plan 84). A live one is drawn by its player; the card has only what is round it.
  public struct Camera: Sendable, Equatable {
    public enum State: Sendable, Equatable {
      case live
      /// One picture, as a file of an image.
      case still(Data)
      /// Nothing to see: on its way, or why not.
      case words(String)
    }
    public var state: State
    /// Its width by its height.
    public var shape: Double
    public init(_ state: State, shape: Double = 16 / 9) { (self.state, self.shape) = (state, shape) }
  }

  /// What is at work for the owner: their coding agents' sessions and Sosia's own tasks (plan 87).
  public struct Agents: Sendable, Equatable {
    public var rows: [Agent]
    /// How many more there are than the card has room for.
    public var more: Int
    public init(_ rows: [Agent], more: Int = 0) { (self.rows, self.more) = (rows, more) }
  }

  public struct Agent: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var line: String
    /// It waits for the owner.
    public var asks: Bool
    /// Whose work it is; nil for Sosia's own.
    public var mark: AgentMark?
    /// What a click opens, such as Terminal; nil when there is nothing to open.
    public var opens: String?

    public init(id: String, name: String, line: String, asks: Bool, mark: AgentMark?, opens: String?) {
      (self.id, self.name, self.line, self.asks) = (id, name, line, asks)
      (self.mark, self.opens) = (mark, opens)
    }
  }

  /// One of the owner's sessions that waits for them (plan 87). The card's buttons are drawn on it.
  public struct AgentAsk: Sendable, Equatable {
    public var name: String
    public var line: String
    public var face: AgentFace
    public init(name: String, line: String, face: AgentFace) { (self.name, self.line, self.face) = (name, line, face) }
  }

  /// An agent's logo, as an image's file in its maker's own colours, and the tints it sits on, with their darker shade, by day and night.
  public struct AgentMark: Sendable, Equatable {
    public var name: String
    public var logo: Data
    /// Its maker's own for a dark ground, when that is another.
    public var nightLogo: Data?
    public var day: UInt32
    public var night: UInt32
    /// How far a job is, on each.
    public var dayBar: UInt32
    public var nightBar: UInt32

    public init(
      name: String, logo: Data, nightLogo: Data? = nil, day: UInt32, night: UInt32, dayBar: UInt32, nightBar: UInt32
    ) {
      (self.name, self.logo, self.nightLogo, self.day, self.night) = (name, logo, nightLogo, day, night)
      (self.dayBar, self.nightBar) = (dayBar, nightBar)
    }
  }

  /// A price someone was shown for a flight.
  public struct Fare: Sendable, Equatable {
    public var price: String
    public var airline: String
    public var detail: String
    public var site: String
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
      /// Only ever an address Sosia made itself, or a story's on its publisher's own site.
      case open(URL)
      case turnOn(WidgetKind)
      case notNow(WidgetKind)
      /// Opens Settings at this kind, for one that needs more than a yes.
      case settings(WidgetKind)
      case timer(Countdown.Ask)
      /// Asks the camera on the card for its picture again.
      case camera
      /// Opens what this row of the agents' card stands for.
      case agent(String)
      /// Says this one of the things to say, or opens what it needs.
      case idea(String)
      /// Turns on this source of news (plan 114), or none of them.
      case news(String)
      case noNews(String?)
      /// Opens the page a claim's answer rests on (plan 119). The model gave the address: the note shows its site.
      case source(URL)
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
  /// `hasKey`: the owner's key for it is saved, when it needs one.
  public static func offer(_ kind: WidgetKind, hasKey: Bool = true) -> WidgetCard? {
    if kind == .news { return offer(news: nil) }
    if kind == .day {
      return WidgetCard(
        "Show your calendar here?",
        blocks: [
          .words(
            "It is read and drawn on this Mac. Your model hears only how many events there are. macOS asks you once.")
        ],
        buttons: [Button("Turn on", .turnOn(kind), isMain: true), Button("Not now", .notNow(kind))],
        spoken: "I can’t see your calendar yet. You can turn that on here.",
        summary: "an offer to show the calendar, waiting for the user's click")
    }
    guard let disclosure = kind.disclosure else { return nil }
    let needsKey = kind.needsKey && !hasKey
    return WidgetCard(
      kind == .location ? "Use My location?" : "Turn on the \(kind.title) widget?",
      blocks: [
        .words(
          "It sends \(disclosure.brief). They also see "
            + disclosure.alsoSeen.prefix(1).lowercased() + disclosure.alsoSeen.dropFirst() + "."
            + (disclosure.extra.map { " \($0)." } ?? "")
            + (needsKey ? " It needs a key of your own, which is free for a few questions a day." : ""))
      ],
      buttons: [
        needsKey
          ? Button("Open Settings", .settings(kind), isMain: true) : Button("Turn on", .turnOn(kind), isMain: true),
        Button("Not now", .notNow(kind)),
      ],
      spoken: kind == .location
        ? "I can’t see where you are yet. You can turn that on here."
        : needsKey
          ? "\(kind.title) needs a key of your own. You can add it in Settings."
          : "The \(kind.title.lowercased()) widget is off. You can turn it on here.",
      summary: "an offer to turn on the \(kind.title) widget, waiting for the user's click")
  }

  /// The card that offers a source of news (plan 114), or the choice of one: `choices` are those not refused.
  public static func offer(news source: NewsSource?, choices: [NewsSource] = [.bbc, .ft]) -> WidgetCard {
    let kept = "Nothing is kept, and your model never gets the headlines."
    guard let source else {
      return WidgetCard(
        "Whose news would you like?",
        blocks: [
          .words(
            "Sosia asks the one you choose for its headlines when you do. They see this Mac’s internet address, and that Sosia is asking. \(kept) There are more in Connectors, under News."
          )
        ],
        buttons: choices.prefix(2).map { Button($0.name, .news($0.id), isMain: true) }
          + [Button("Not now", .noNews(nil))],
        spoken: "Whose news would you like? You can choose here.",
        summary: "an offer to turn on news, waiting for the user's click")
    }
    return WidgetCard(
      "Turn on \(source.name)?",
      blocks: [
        .words(
          "Sosia asks \(source.name) for its headlines when you do. They see this Mac’s internet address, and that Sosia is asking. \(kept)"
        )
      ],
      buttons: [Button("Turn on", .news(source.id), isMain: true), Button("Not now", .noNews(source.id))],
      spoken: "\(source.name) is off. You can turn it on here.",
      summary: "an offer to turn on news from \(source.name), waiting for the user's click")
  }
}

/// Text from outside, made safe to show and to hand to the model: one line, and short.
func plain(_ text: String, limit: Int = 60) -> String {
  let line = text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) || $0 == " " }
  return String(String(String.UnicodeScalarView(line)).replacing("<", with: "").replacing(">", with: "").prefix(limit))
    .trimmingCharacters(in: .whitespaces)
}
