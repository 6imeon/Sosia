import SwiftUI
import WidgetFacts

/// The colours a card's parts are drawn in, to suit the picture behind them (plan 64).
nonisolated struct WidgetInks: Equatable, Sendable {
  var ink, soft, faint: RGBA
  /// Curves, bars, the main button and ticks, and what is written on them.
  var accent, onAccent: RGBA
  /// Late, or gone wrong.
  var amber: RGBA
  var hairline: RGBA
  /// The empty part of a ring.
  var track: RGBA
  var button: RGBA
  /// The way to travel in view.
  var chosen: RGBA
  var cloud, sun, moon: RGBA
  /// Rain, and symbols with no colour of their own. Red would look like a warning.
  var mark: RGBA
  var isDark = false

  static let light = WidgetInks(
    ink: RGBA(0x14181F), soft: RGBA(0x3C4452), faint: RGBA(0x4C5564), accent: RGBA(0x1F55C4),
    onAccent: RGBA(0xFFFFFF), amber: RGBA(0x8C3305), hairline: RGBA(0x141A28, alpha: 0.16),
    track: RGBA(0x141A28, alpha: 0.15), button: RGBA(0x141A28, alpha: 0.08), chosen: RGBA(0xFFFFFF),
    cloud: RGBA(0x7F8FAB), sun: RGBA(0xC97A00), moon: RGBA(0x5B6BA8), mark: RGBA(0x1F55C4))

  static let dark = WidgetInks(
    ink: RGBA(0xF5F7FB), soft: RGBA(0xD9E0ED), faint: RGBA(0xC6D0E2), accent: RGBA(0xA9C8FF),
    onAccent: RGBA(0x10131A), amber: RGBA(0xFFC27A), hairline: RGBA(0xFFFFFF, alpha: 0.2),
    track: RGBA(0xFFFFFF, alpha: 0.22), button: RGBA(0xFFFFFF, alpha: 0.14), chosen: RGBA(0xFFFFFF, alpha: 0.25),
    cloud: RGBA(0xDDE5F2), sun: RGBA(0xFFC861), moon: RGBA(0xE6ECFF), mark: RGBA(0xA9C8FF), isDark: true)

  /// By day, over the sky.
  static let sky: WidgetInks = {
    var inks = light
    (inks.ink, inks.soft, inks.faint) = (RGBA(0x0A1D30), RGBA(0x1B354E), RGBA(0x203A53))
    (inks.accent, inks.amber) = (RGBA(0x0B4A99), RGBA(0x702803))
    (inks.button, inks.cloud, inks.sun) = (RGBA(0xFFFFFF, alpha: 0.55), RGBA(0xFFFFFF), RGBA(0xF7A60A))
    return inks
  }()

  static let clock: WidgetInks = {
    var inks = light
    inks.accent = RGBA(0xC4331F)
    return inks
  }()

  static let banknote: WidgetInks = {
    var inks = light
    (inks.ink, inks.soft, inks.faint) = (RGBA(0x0D3024), RGBA(0x1D4A39), RGBA(0x245040))
    inks.accent = RGBA(0x0F6B47)
    return inks
  }()

  static let graph: WidgetInks = {
    var inks = light
    (inks.ink, inks.soft, inks.faint) = (RGBA(0x152238), RGBA(0x3B4A63), RGBA(0x4A5871))
    inks.accent = RGBA(0xC9432A)
    return inks
  }()

  /// Print on newspaper, by day and night (plan 114).
  static let print: WidgetInks = {
    var inks = light
    (inks.ink, inks.soft, inks.faint) = (RGBA(0x211D17), RGBA(0x4A4337), RGBA(0x665B49))
    (inks.hairline, inks.button) = (RGBA(0xC9BFAA), RGBA(0xE2D9C6))
    return inks
  }()

  static let nightPrint: WidgetInks = {
    var inks = dark
    (inks.ink, inks.soft, inks.faint) = (RGBA(0xEFE7D8), RGBA(0xC4B9A5), RGBA(0xB9AE9A))
    (inks.hairline, inks.button) = (RGBA(0x4F483C), RGBA(0x3B362D))
    return inks
  }()

  /// The note on a video, by day and night (plan 119).
  static let note: WidgetInks = {
    var inks = light
    (inks.ink, inks.soft, inks.faint) = (RGBA(0x1D1B18), RGBA(0x4B463F), RGBA(0x6B655E))
    (inks.hairline, inks.button) = (RGBA(0xDCD6CA), RGBA(0x1D1B18, alpha: 0.09))
    return inks
  }()

  static let nightNote: WidgetInks = {
    var inks = dark
    (inks.ink, inks.soft, inks.faint) = (RGBA(0xF3EFE8), RGBA(0xCBC5BB), RGBA(0xAFA89D))
    (inks.hairline, inks.button) = (RGBA(0x47423C), RGBA(0xFFFFFF, alpha: 0.13))
    return inks
  }()

  static let board: WidgetInks = {
    var inks = dark
    (inks.ink, inks.soft, inks.faint) = (RGBA(0xFFD98C), RGBA(0xE3C27F), RGBA(0xBFA26A))
    inks.accent = inks.ink
    return inks
  }()
}

extension EnvironmentValues {
  // `@Entry` needs Xcode's macros.
  nonisolated private struct WidgetInksKey: EnvironmentKey { static let defaultValue = WidgetInks.light }
  nonisolated var widgetInks: WidgetInks {
    get { self[WidgetInksKey.self] }
    set { self[WidgetInksKey.self] = newValue }
  }
}

/// What a card is drawn on: a picture of what it is about (plan 64, docs/design/widget-backgrounds.html 3).
nonisolated enum WidgetScene: Equatable, Sendable {
  case plain, graph, notepad, map, board, clouds, clock, banknote, globe, metal
  case sky(WidgetSky)
  /// A wall calendar's, with the day of the month.
  case leaf(Int)
  case newsprint(isNight: Bool)
  /// The note on a video (plan 119).
  case watching(isNight: Bool)

  /// `isNight`: the Mac is in dark mode, which only a newspaper and the note on a video follow.
  init(_ card: WidgetCard, isNight: Bool = false) {
    if card.paper != nil {
      self = .newsprint(isNight: isNight)
      return
    }
    if card.watch != nil {
      self = .watching(isNight: isNight)
      return
    }
    switch card.subject {
    case .sky(let symbol, let isDay): self = .sky(WidgetSky(symbol, isDay: isDay))
    case .day(let day): self = .leaf(day)
    case .mac: self = .metal
    case nil: self = card.blocks.lazy.compactMap(Self.own).first ?? .plain
    }
  }

  /// The scene a part brings to its card. Words alone bring none.
  private static func own(_ block: WidgetCard.Block) -> WidgetScene? {
    switch block {
    case .trip: .map
    case .departures: .board
    case .flight, .fares: .clouds
    case .timer: .clock
    case .exchange: .banknote
    case .cities: .globe
    case .ticks: .notepad
    case .figure, .facts, .line, .bars, .chances, .days, .table, .items, .times: .graph
    // Its card says which day.
    case .events, .words, .camera, .agents, .asks, .ideas, .paper, .watch: nil
    }
  }

  var inks: WidgetInks {
    switch self {
    case .plain, .notepad, .map, .globe, .metal, .leaf: .light
    case .graph: .graph
    case .board: .board
    case .clouds: .sky
    case .clock: .clock
    case .banknote: .banknote
    case .newsprint(let isNight): isNight ? .nightPrint : .print
    case .watching(let isNight): isNight ? .nightNote : .note
    case .sky(let sky): sky.isDark ? .dark : .sky
    }
  }

  /// The colours it fades through, top to bottom.
  var fill: [RGBA] {
    switch self {
    case .plain, .map, .leaf: [RGBA(0xFFFFFF)]
    case .graph: [RGBA(0xFAFCFD)]
    case .newsprint(let isNight): [RGBA(isNight ? 0x26231E : 0xF4EFE4)]
    case .watching(let isNight): [RGBA(isNight ? 0x232120 : 0xFAF8F3)]
    case .notepad: [RGBA(0xFFF9DC)]
    case .board: [RGBA(0x1B1D22), RGBA(0x121317)]
    case .clouds: [RGBA(0x79B7EA), RGBA(0xB4D8F4), RGBA(0xE6F2FB), RGBA(0xFFFFFF)]
    case .clock: [RGBA(0xF3F3F0), RGBA(0xFFFFFF)]
    case .banknote: [RGBA(0xE3F0DD), RGBA(0xC3E2CC), RGBA(0xA9D6C0)]
    case .globe: [RGBA(0xE9F3FA), RGBA(0xD5E8F4)]
    case .metal: [RGBA(0xF1F2F4), RGBA(0xD9DCE1), RGBA(0xE8EAED), RGBA(0xD0D4DA)]
    case .sky(let sky): sky.fill
    }
  }

  /// A band behind the title, and what is written on it.
  var band: (fill: RGBA, ink: RGBA)? {
    switch self {
    case .leaf: (RGBA(0xCF3227), RGBA(0xFFFFFF))
    case .notepad: (RGBA(0xF3C74B), RGBA(0x2A2004))
    default: nil
    }
  }
}

/// A sky for a kind of weather.
nonisolated struct WidgetSky: Equatable, Sendable {
  enum Weather: Sendable, CaseIterable { case clear, partly, overcast, fog, rain, snow, storm }
  var weather: Weather
  var isDay: Bool

  init(_ weather: Weather, isDay: Bool) { (self.weather, self.isDay) = (weather, isDay) }

  init(_ symbol: WidgetCard.Symbol, isDay: Bool) {
    let weather: Weather =
      switch symbol {
      case .sun, .moon: .clear
      case .partly, .wind: .partly
      case .fog: .fog
      case .drizzle, .rain: .rain
      case .snow: .snow
      case .storm: .storm
      default: .overcast
      }
    self.init(weather, isDay: isDay)
  }

  /// Thunder is dark at noon too.
  var isDark: Bool { !isDay || weather == .storm }

  var fill: [RGBA] {
    guard isDay else {
      return switch weather {
      case .clear, .partly: [RGBA(0x0A1230), RGBA(0x1A2A55), RGBA(0x26365F)]
      case .overcast, .fog: [RGBA(0x1A2233), RGBA(0x262F43), RGBA(0x303B50)]
      case .rain, .storm: [RGBA(0x141C2B), RGBA(0x202C41), RGBA(0x2A384F)]
      case .snow: [RGBA(0x18233A), RGBA(0x26345A), RGBA(0x334365)]
      }
    }
    return switch weather {
    case .clear: [RGBA(0x74BBF0), RGBA(0xA8D6F7), RGBA(0xDDF0FC)]
    case .partly: [RGBA(0x7EBDEB), RGBA(0xB2D9F4), RGBA(0xE2F1FB)]
    case .overcast: [RGBA(0x9CC3E0), RGBA(0xC3DCEC), RGBA(0xE6F0F6)]
    case .fog: [RGBA(0xC2CCD3), RGBA(0xDCE2E6), RGBA(0xF0F2F3)]
    case .rain: [RGBA(0x9FB6C8), RGBA(0xB9CBD8), RGBA(0xD6E1E8)]
    case .snow: [RGBA(0xB4C8DA), RGBA(0xD3E0EA), RGBA(0xF1F6FA)]
    case .storm: [RGBA(0x222839), RGBA(0x2F384D), RGBA(0x384359)]
    }
  }
}
