import SwiftUI

/// The orb's colour, chosen in Settings (plan 22; docs/research/quiet-island.md §4). Each choice turns the hue of the
/// theme's four orb colours and keeps their brightness, so the day and night themes keep the contrast they were tuned
/// for. Graphite is the one exception: by day, grey at the blue's brightness is too pale for the pointer on a white
/// page, so it is darker. The edge light, the ghost pointer and the Return key follow, as they use the same colours.
nonisolated public enum OrbColour: String, CaseIterable, Codable, Sendable {
  case blue, violet, pink, coral, amber, green, teal, graphite

  public var name: String { rawValue.capitalized }

  /// Degrees round the colour wheel from today's blue.
  var hueShift: Double {
    switch self {
    case .blue, .graphite: 0
    case .violet: 50
    case .pink: 110
    case .coral: 150
    case .amber: 180
    case .green: -76
    case .teal: -36
    }
  }

  /// The share of the saturation kept: Graphite is almost grey.
  var saturation: Double { self == .graphite ? 0.12 : 1 }

  /// The share of the brightness kept. Only Graphite by day changes it (plan 22's review).
  func brightness(night: Bool) -> Double { self == .graphite && !night ? 0.62 : 1 }

  /// The colour turned to this choice. Blue gives it back unchanged.
  func apply(_ colour: RGBA, dimming: Double = 1) -> RGBA {
    guard self != .blue else { return colour }
    var hsb = HSB(colour)
    hsb.hue = (hsb.hue + hueShift / 360).truncatingRemainder(dividingBy: 1)
    if hsb.hue < 0 { hsb.hue += 1 }
    hsb.saturation *= saturation
    hsb.brightness *= dimming
    return hsb.rgba(alpha: colour.alpha)
  }

  /// The swatch Settings shows: the day orb's body in this colour.
  public var swatch: Color { Theme.day.tinted(self).body.color }
}

/// Hue, saturation and brightness, each 0 to 1.
nonisolated struct HSB: Equatable {
  var hue, saturation, brightness: Double

  init(_ colour: RGBA) {
    let (r, g, b) = (colour.red, colour.green, colour.blue)
    let high = max(r, g, b)
    let low = min(r, g, b)
    let range = high - low
    brightness = high
    saturation = high == 0 ? 0 : range / high
    guard range > 0 else {
      hue = 0
      return
    }
    let sector: Double =
      switch high {
      case r: ((g - b) / range).truncatingRemainder(dividingBy: 6)
      case g: (b - r) / range + 2
      default: (r - g) / range + 4
      }
    hue = (sector / 6 + 1).truncatingRemainder(dividingBy: 1)
  }

  func rgba(alpha: Double) -> RGBA {
    let sector = hue * 6
    let chroma = brightness * saturation
    let x = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
    let (r, g, b): (Double, Double, Double) =
      switch Int(sector) % 6 {
      case 0: (chroma, x, 0)
      case 1: (x, chroma, 0)
      case 2: (0, chroma, x)
      case 3: (0, x, chroma)
      case 4: (x, 0, chroma)
      default: (chroma, 0, x)
      }
    let m = brightness - chroma
    return RGBA(red: r + m, green: g + m, blue: b + m, alpha: alpha)
  }
}

nonisolated extension Theme {
  /// The theme with its four orb colours turned to `colour`.
  func tinted(_ colour: OrbColour) -> Theme {
    var theme = self
    let dimming = colour.brightness(night: isNight)
    theme.deep = colour.apply(deep, dimming: dimming)
    theme.body = colour.apply(body, dimming: dimming)
    // The highlight stays bright, so a darker orb still has its shine.
    theme.light = colour.apply(light)
    theme.glow = colour.apply(glow, dimming: dimming)
    return theme
  }
}
