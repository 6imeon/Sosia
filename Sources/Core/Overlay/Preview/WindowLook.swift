import SwiftUI

/// The Edge look for an ordinary window in the owner's orb colour, by day or night: the settings window (plan 46).
/// The ink, fills and ticks are `Theme`'s, and the panel is turned to the orb's colour the same way; the window's own
/// ground, cards and lines are here.
nonisolated public struct WindowLook: Equatable, Sendable {
  let theme: Theme
  let panelTopTone, panelBottomTone, accentTone, windowTone, cardTone, lineTone: RGBA

  /// Words on the preview panel, and how faint its second line is.
  static let onPanel = RGBA(0xFFFFFF)
  public static let panelDetailOpacity = 0.88
  /// The least contrast of an accent on the window: WCAG AA for text.
  static let accentContrast = 4.5

  /// `isPlain`: grey with no tint, darker by night and white by day, for a window that is about pictures (plan 111): any colour
  /// of its own would change how theirs look.
  public init(_ colour: OrbColour, dark: Bool, isPlain: Bool = false) {
    theme = Theme.of(dark: dark).tinted(colour)
    // Grey at the blue's brightness is too pale by day, as for the orb (plan 22).
    let dimming = dark ? 1 : min(0.94, colour.brightness(night: false))
    let top = colour.apply(dark ? RGBA(0x3A4A70) : RGBA(0x3F70BF), dimming: dimming)
    // Green and teal are bright for their blue: darker, until the panel's white words read on them.
    panelTopTone = dark ? top : Self.readable(top, on: Self.onPanel, dark: false)
    // By night the panel ends near black, so the window doesn't glow.
    panelBottomTone = dark ? RGBA(0x14161C) : colour.apply(RGBA(0x173470), dimming: colour.brightness(night: false))
    // By day a shade off white, so the cards stand out on it.
    windowTone = isPlain ? RGBA(dark ? 0x181818 : 0xFFFFFF) : dark ? theme.window : RGBA(0xF6F7FB)
    accentTone = Self.readable(theme.body, on: windowTone, dark: dark)
    cardTone = isPlain ? RGBA(dark ? 0x262626 : 0xF1F1F1) : dark ? RGBA(0x272A33) : RGBA(0xFFFFFF)
    lineTone = dark ? RGBA(0xFFFFFF, alpha: 0.1) : RGBA(0x141E3C, alpha: 0.12)
  }

  var warningTone: RGBA { theme.isNight ? RGBA(0xFFB86B) : RGBA(0xB05600) }

  /// `colour` made darker by day, or lighter by night, until it reads as text on `ground`.
  static func readable(_ colour: RGBA, on ground: RGBA, dark: Bool) -> RGBA {
    var hsb = HSB(colour)
    var result = colour
    for _ in 0..<80 where result.contrast(with: ground) < accentContrast {
      if dark {
        hsb.brightness = min(1, hsb.brightness + 0.02)
        hsb.saturation *= 0.97
      } else {
        hsb.brightness *= 0.97
      }
      result = hsb.rgba(alpha: 1)
    }
    return result
  }

  public var panelTop: Color { panelTopTone.color }
  public var panelBottom: Color { panelBottomTone.color }
  /// Fills: switches, the chosen voice's tick, the play button while it plays.
  public var fill: Color { theme.body.color }
  public var onFill: Color { theme.onBody.color }
  /// The orb's colour as text or an icon on the window.
  public var accent: Color { accentTone.color }
  public var window: Color { windowTone.color }
  public var card: Color { cardTone.color }
  public var line: Color { lineTone.color }
  public var ink: Color { theme.ink.color }
  public var ink2: Color { theme.ink2.color }
  public var hover: Color { theme.ink.opacity(0.06).color }
  public var chosen: Color { theme.ink.opacity(0.1).color }
  /// Something needs the owner, as words on a card.
  public var warning: Color { warningTone.color }
  public var done: Color { theme.job(.done).color }
}
