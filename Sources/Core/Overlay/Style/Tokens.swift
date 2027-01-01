// Values from the owner's Edge mockup: docs/skydive-style-assistant-spec/mockups/src/1-edge.html and
// shared/mock.css, as listed in docs/research/edge-look.md §1.1.
import AppKit
import QuartzCore
import SwiftUI
import WidgetFacts

/// An sRGB colour with alpha, as the mockup writes it, convertible to each framework's colour type.
nonisolated struct RGBA: Sendable, Equatable {
  var red, green, blue, alpha: Double

  init(_ hex: UInt32, alpha: Double = 1) {
    red = Double((hex >> 16) & 255) / 255
    green = Double((hex >> 8) & 255) / 255
    blue = Double(hex & 255) / 255
    self.alpha = alpha
  }

  init(red: Double, green: Double, blue: Double, alpha: Double) {
    (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
  }

  func opacity(_ alpha: Double) -> RGBA { RGBA(red: red, green: green, blue: blue, alpha: self.alpha * alpha) }

  /// This colour laid over an opaque `base`: opaque.
  func over(_ base: RGBA) -> RGBA {
    func mix(_ top: Double, _ bottom: Double) -> Double { top * alpha + bottom * (1 - alpha) }
    return RGBA(red: mix(red, base.red), green: mix(green, base.green), blue: mix(blue, base.blue), alpha: 1)
  }

  var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
  var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
  var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
  /// For the shaders: gamma-space sRGB, as Spark's WebGL used.
  var simd: SIMD3<Float> { SIMD3(Float(red), Float(green), Float(blue)) }

  /// Relative luminance, as WCAG 2 defines it.
  var luminance: Double {
    func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  }

  /// WCAG 2's contrast ratio, 1 to 21.
  func contrast(with other: RGBA) -> Double {
    let (a, b) = (luminance, other.luminance)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }
}

/// The Edge look's colours, day or night (docs/research/edge-look.md §1.1).
nonisolated struct Theme: Sendable, Equatable {
  /// The orb's four colours; the edge light, pointer and keys use `glow` and `body` too.
  var deep, body, light, glow: RGBA
  var ink, ink2, ink3: RGBA
  /// The island's tint over the blur, and its 0.5 pt inner hairline.
  var glass, glassLine: RGBA
  var shadow: RGBA
  /// A window's background: Stop's text, and the solid fill for Reduce Transparency and Increase Contrast.
  var window: RGBA
  var isNight: Bool

  static let day = Theme(
    deep: RGBA(0x173470), body: RGBA(0x4F86DA), light: RGBA(0xF2F7FF), glow: RGBA(0x9CC2FF),
    ink: RGBA(0x14171F), ink2: RGBA(0x4A5263), ink3: RGBA(0x7B8496),
    glass: RGBA(0xFFFFFF, alpha: 0.66), glassLine: RGBA(0xFFFFFF, alpha: 0.7),
    shadow: RGBA(red: 20 / 255, green: 30 / 255, blue: 60 / 255, alpha: 0.22), window: RGBA(0xFFFFFF), isNight: false)

  static let night = Theme(
    deep: RGBA(0x4E6292), body: RGBA(0x9DAED4), light: RGBA(0xE6ECF8), glow: RGBA(0x93A8D6),
    ink: RGBA(0xF1F3F8), ink2: RGBA(0xB9C0CF), ink3: RGBA(0x8B93A5),
    glass: RGBA(red: 34 / 255, green: 37 / 255, blue: 46 / 255, alpha: 0.62), glassLine: RGBA(0xFFFFFF, alpha: 0.12),
    shadow: RGBA(0x000000, alpha: 0.5), window: RGBA(0x1E2027), isNight: true)

  static func of(dark: Bool) -> Theme { dark ? night : day }

  /// A task's ring and chip colour for its state (docs/design/task-icons.html).
  func job(_ look: JobLook) -> RGBA {
    switch look {
    case .working: isNight ? RGBA(0x8FB8FF) : RGBA(0x2F62B5)
    case .queued, .waiting, .stopped: isNight ? RGBA(0x8A93A6) : RGBA(0x6A7284)
    case .needsYou: isNight ? RGBA(0xFFB86B) : RGBA(0xD96F00)
    case .done: isNight ? RGBA(0x6FD894) : RGBA(0x1E8A45)
    case .failed: isNight ? RGBA(0xFF7B72) : RGBA(0xC4302B)
    }
  }

  var orbPalette: OrbPalette { OrbPalette(deep: deep.simd, body: body.simd, light: light.simd, glow: glow.simd) }

  /// Text on a fill of `body`, such as the Return key and the question badge: white while it reads (contrast 3 or
  /// more, as for large or bold text), else the day's dark ink (plan 22's review).
  var onBody: RGBA {
    let white = RGBA(0xFFFFFF)
    return body.contrast(with: white) >= 3 ? white : Theme.day.ink
  }
}

/// Sizes and timings from the mockup (edge-look.md §1.3–1.8), in points and seconds.
nonisolated enum Tokens {
  enum Island {
    /// With a question waiting for Return.
    static let askWidth: CGFloat = 500
    static let askRadius: CGFloat = 26
    static let rowHeight: CGFloat = 40
    /// Padding: top 4, right 6, bottom 4, left 5.
    static let padding = NSEdgeInsets(top: 4, left: 5, bottom: 4, right: 6)
    static let orbCell: CGFloat = 36
    /// The orb's column in the row: its cell plus room for the drawable's spill.
    static let orbColumn: CGFloat = 40
    static let orbSize: CGFloat = 32
    static let orbHalo: CGFloat = 1.6
    /// The orb's drawable: 32 × 1.6. It spills over the cell and the glass.
    static var orbDrawable: CGFloat { orbSize * orbHalo }
    static let gap: CGFloat = 6
    static let buttonSize: CGFloat = 32
    static let buttonGap: CGFloat = 4
    static let askHeight: CGFloat = 44
    /// Between the island and the card under it (plan 22).
    static let cardGap: CGFloat = 8
    /// Hidden: up 14 and scaled to 0.7.
    static let hiddenLift: CGFloat = 14
    static let hiddenScale: CGFloat = 0.7
  }

  /// The card under the island (docs/research/quiet-island.md §3).
  enum Card {
    static let maxWidth: CGFloat = 380
    static let maxLines = 8
    static let fontSize: CGFloat = 15
    static let lineSpacing: CGFloat = 3
    /// 16 across, 12 down.
    static let padding = CGSize(width: 16, height: 12)
    static let radius: CGFloat = 16
    static let badge: CGFloat = 20
    /// Between the badge and the words.
    static let badgeGap: CGFloat = 10
    static let buttonHeight: CGFloat = 28
    static let buttonGap: CGFloat = 10
  }

  /// The pill under the island's orb (plan 24, mockup F2; its look is "Lit edge", docs/design/reply-box.html).
  /// The same near-black in both appearances, as the light round it needs a dark edge to show.
  enum Pill {
    static let height: CGFloat = 32
    static let radius: CGFloat = 16
    static let fill = ScreenNote.darkFill
    static let ink = ScreenNote.darkInk
    static let line = RGBA(0xFFFFFF, alpha: 0.12)
    /// Mute, and Stop with nothing to stop.
    static let icon = RGBA(0xA7AEBD)
    static let muted = RGBA(0xFFB86B)
    /// Stop's circle while Sosia is at work.
    static let stopFill = RGBA(0xFFFFFF, alpha: 0.12)
    /// Between the orb's cell and the pill.
    static let gap: CGFloat = 5
    static let leading: CGFloat = 13
    static let trailing: CGFloat = 5
    static let spacing: CGFloat = 4
    static let buttonSize: CGFloat = 24
    /// Mute's and Stop's icons in the pill.
    static let muteIcon: CGFloat = 12
    static let stopIcon: CGFloat = 9
    static let fontSize: CGFloat = 13
    /// The most characters of status before "…".
    static let statusLimit = 24
    /// The same while the owner has a step to do: what they are to do must be readable (plan 118).
    static let ownersLimit = 40
  }

  /// The sound wave in the pill (plan 56).
  enum Wave {
    static let bars = 5
    static let barWidth: CGFloat = 3
    static let gap: CGFloat = 2.5
    static let width = CGFloat(bars) * barWidth + CGFloat(bars - 1) * gap
    /// Between the wave and the status.
    static let after: CGFloat = 9
    static let rest: CGFloat = 3
    /// The tallest a bar goes: a loud voice.
    static let height: CGFloat = 21
    static let live = RGBA(0x8FB8FF)
    static let still = RGBA(0x5E6677)
  }

  /// The reply's note and the spark that opens it (plan 56, docs/design/reply-notes.html 18).
  enum Reply {
    /// The most letters shown: more than any reply should have.
    static let limit = 1200
    /// How long a reply waits to know where the screen is quiet. The model often pauses about as long after its
    /// first letters.
    static let mapWait: Duration = .milliseconds(300)
    static let flight = 0.3
    static let flightHome = 0.4
    /// The strokes that make the spark's tail, and how strong each is.
    static let tail = 12
    static let tailOpacity = 0.16
    /// A question's edge.
    static let askLine = RGBA(0x8FB8FF)
    static let askLineOnLight = RGBA(0x2F62B5)
    static let askLineWidth: CGFloat = 1.5
    /// Where the spark lands: inside the note's first word.
    static let landing = CGPoint(x: 30, y: 24)
  }

  /// A note on the screen (plan 24, mockup D).
  enum ScreenNote {
    static let fontSize: CGFloat = 17
    /// The other sizes a note comes in (plan 25).
    static let smallFontSize: CGFloat = 14
    static let largeFontSize: CGFloat = 22
    /// Added to the font's own line height: 23 pt at 17 pt (docs/design/notes-card.html, 2C).
    static let lineSpacing: CGFloat = 3
    /// Between one line of the note as written and the next, and where the note leaves an empty line.
    static let lineGap: CGFloat = 3
    static let paragraphGap: CGFloat = 9
    /// How far an item's words stand in from its dot, as a share of the font's size.
    static let itemIndent: CGFloat = 0.9
    static let padding = NSEdgeInsets(top: 12, left: 16, bottom: 13, right: 16)
    /// The text's widest: with the padding, a note is at most 360 pt wide.
    static let maxTextWidth: CGFloat = 328
    /// A note sized by the owner stays this far inside the screen's visible room on each side (plan 27).
    static let screenMargin: CGFloat = 24
    static let radius: CGFloat = 16
    /// The light that runs round a note while it is written: its width, one turn, and its fade when the note is done.
    static let ringWidth: CGFloat = 2
    static let ringTurn = 1.5
    static let ringFade = 0.7
    /// An item's dot, on a dark card and on a light one.
    static let darkDot = RGBA(0x8FB8FF)
    static let lightDot = RGBA(0x2F62B5)
    /// The close button, a circle whose centre sits this far inside the box's top-right corner.
    static let closeSize: CGFloat = 22
    static let closeInset: CGFloat = 2
    /// Room round the box in its panel, for the close button, the light and the shadow.
    static let margin: CGFloat = 40
    static let lightFill = RGBA(0xF4F6FA)
    static let lightInk = RGBA(0x14171F)
    static let darkFill = RGBA(0x15171D)
    static let darkInk = RGBA(0xF4F6FA)
    /// The close button's circle and its mark, the same in both tones.
    static let closeFill = RGBA(0x2A2E38)
    static let closeInk = RGBA(0xF1F3F8)
    static let closeIcon: CGFloat = 9
  }

  /// A widget (plan 57, docs/design/widgets-all.html). What it is drawn on, and its colours, are in `WidgetScene` (plan 64).
  enum Widget {
    static let width: CGFloat = 360
    /// A camera's card (plan 84), and the most its picture may be high.
    static let cameraWidth: CGFloat = 480
    static let cameraHeight: CGFloat = 440
    /// The agents' card (plan 87, docs/design/agent-cards/big-mark.html).
    static let agentsWidth: CGFloat = 294
    static func isAgents(_ card: WidgetCard) -> Bool { card.agents != nil || card.ask != nil }
    static func width(of card: WidgetCard) -> CGFloat {
      card.camera != nil
        ? cameraWidth
        : card.paper != nil
          ? Paper.width
          : card.watch != nil
            ? Watch.width : isAgents(card) ? agentsWidth : card.ideas != nil ? Ideas.width : width
    }
    static let radius: CGFloat = 18
    static let padding = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
    static let gap: CGFloat = 13
    /// Room round the card in its panel, for its shadow.
    static let margin: CGFloat = 40
    /// How long one stays: long enough to read and to come back to.
    static let life: Duration = .seconds(90)
    /// With the pointer on it at the end of its life, it stays this much longer.
    static let lifeMore: Duration = .seconds(10)
    /// The most at once: a new one replaces the oldest.
    static let cap = 3
    /// A part that arrives while the model writes fades in over this, in seconds.
    static let partFade = 0.18
    static let closeSize: CGFloat = 22
    /// How far the pointer goes, held down, before the card goes with it.
    static let dragStart: CGFloat = 3
  }

  /// The agents' card (plan 87). An agent's own tint comes with its logo.
  enum Agents {
    static let row: CGFloat = 58
    static let logo: CGFloat = 36
    static let inset: CGFloat = 17
    /// How far the close button hangs over the card's corner, clear of the first logo.
    static let closeOver: CGFloat = 8
    static let ink = (day: RGBA(0x1B1D24), night: RGBA(0xF8F3EF))
    static let soft = (day: RGBA(0x4B4F5C), night: RGBA(0xCFC8C6))
    /// One that waits for the owner.
    static let asks = (day: RGBA(0xFFD9A0), night: RGBA(0x573A0A))
    static let asksBar = RGBA(0xFFC070)
    static let button = (day: RGBA(0xFFFFFF, alpha: 0.75), night: RGBA(0xFFFFFF, alpha: 0.15))
    static let onMain = (day: RGBA(0xFFFFFF), night: RGBA(0x1B1D24))
    /// Sosia's own tasks.
    static let own = (day: RGBA(0xDFE8F8), night: RGBA(0x14264A))
    static let line = (day: RGBA(0x141822, alpha: 0.1), night: RGBA(0xFFFFFF, alpha: 0.1))
  }

  /// A newspaper's headlines (plan 114).
  enum Paper {
    static let width: CGFloat = 460
    static let gutter: CGFloat = 26
    /// New York, macOS's own newspaper letter.
    static func face(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
      .system(size: size, weight: weight, design: .serif)
    }
  }

  /// The note on a video (plan 119, docs/design/watching.html, A).
  enum Watch {
    static let width: CGFloat = 316
    /// Older claims that show, a line or two each.
    static let older = 4
    static let mark: CGFloat = 18
    /// The most the summary's list is high before it scrolls.
    static let most: CGFloat = 440
    /// From the note to the video's window.
    static let gap: CGFloat = 14
    static func face(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { Paper.face(size, weight) }
    static func colour(_ verdict: WidgetCard.Verdict?, _ isNight: Bool) -> RGBA {
      switch verdict {
      case .right: RGBA(isNight ? 0x6FDBA4 : 0x1D7F4E)
      case .nearly: RGBA(isNight ? 0xF2C254 : 0x8A6008)
      case .wrong: RGBA(isNight ? 0xFF8D79 : 0xBB3423)
      case .open, nil: RGBA(isNight ? 0xB9B9C4 : 0x5C5C66)
      }
    }
  }

  /// Things to say, round the orb (plan 96, docs/design/help-card, 5).
  enum Ideas {
    static let width: CGFloat = 410
    static let orb: CGFloat = 330
    /// The orb's middle, left of the card's edge, and the ring round it that the dots are on.
    static let centre: CGFloat = -25
    static let ring: CGFloat = 209
    /// From one thing to say to the next.
    static let step: CGFloat = 74
    static let dotRoom: CGFloat = 26
    static let ink = RGBA(0xDCE7FA)
    static let off = RGBA(0xFFC070)
    /// Night, with a little of the orb's colour in it.
    static func sky(_ theme: Theme) -> RGBA { theme.deep.opacity(0.34).over(RGBA(0x080A10)) }
    static func height(_ count: Int) -> CGFloat { CGFloat(max(count, 1)) * step + 50 }
    static func dot(_ place: Int, of count: Int) -> CGPoint {
      let fromMiddle = (CGFloat(place) - CGFloat(count - 1) / 2) * step
      return CGPoint(
        x: centre + (ring * ring - fromMiddle * fromMiddle).squareRoot(), y: height(count) / 2 + fromMiddle)
    }
  }

  /// Task icons beside the island and their cards (plan 29, docs/design/task-icons.html design 1).
  enum Job {
    /// The icon beside the island, and beside the small pill when speech is off.
    static let icon: CGFloat = 26
    static let smallIcon: CGFloat = 20
    /// The state ring sits this far outside the icon, this thick.
    static let ringOutset: CGFloat = 3
    static let ringWidth: CGFloat = 2
    /// An icon of this size with its ring round it.
    static func outer(_ icon: CGFloat) -> CGFloat { icon + 2 * ringOutset }
    /// The dark words on an orange answer button and on the "?" badge, in both tones.
    static let onNeedsYou = RGBA(0x1A1206)
    /// Between icons, and between the island and the nearest icon.
    static let gap: CGFloat = 8
    static let badge: CGFloat = 13
    static let cardWidth: CGFloat = 320
    static let cardPadding = CGSize(width: 14, height: 12)
    static let cardRadius: CGFloat = 16
    /// Under the icon, to the card's top.
    static let cardGap: CGFloat = 12
    static let cardSpacing: CGFloat = 6
    static let titleHeight: CGFloat = 20
    static let caret: CGFloat = 12
    static let buttonHeight: CGFloat = 28
    static let buttonPadding: CGFloat = 12
    static let buttonGap: CGFloat = 6
    static let close: CGFloat = 24
    /// How long an icon takes to shrink away once the board lets a task go (the board holds a done one 3 s first).
    static let leaveFade = 0.45
  }

  /// Callout lines and the frame round a mark Sosia just changed (plan 25, docs/research/guided-steps.md §3.3, §4).
  enum Callout {
    static let lineWidth: CGFloat = 2
    static let haloWidth: CGFloat = 4
    /// The line's edge: the note's ink, faint.
    static let haloAlpha: Double = 0.5
    static let dot: CGFloat = 5
    static let frameInset: CGFloat = 3
    static let frameDash: [CGFloat] = [4, 3]
    static let handle: CGFloat = 7
    /// How long the frame shows after a change.
    static let frameShown: Duration = .milliseconds(900)
  }

  enum Edge {
    /// Each strip's depth: more than the widest band (16 pt) plus a pixel.
    static let strip: CGFloat = 20
    /// The built-in display's rounded top corners (about 10 pt by eye); external displays are square.
    static let builtInRadius: Float = 10
    static let confirmOpacity: Float = 0.22
  }

  enum Time {
    static let drawer = 0.52
    static let fade = 0.30
    static let captionOpen = 0.42
    static let captionFade = 0.26
    static let edgeFade = 0.7
    static let pointerMove = 0.72
    static let pointerFade = 0.26
    static let press = 0.14
    static let ripple = 0.52
    static let markFade = 0.2
    /// A mark Sosia moves glides to its new place (plan 25).
    static let glide = 0.25
  }

  enum Pointer {
    /// The arrow's tip, as a share of the move, at which `movePointer` returns and Hands acts.
    static let returnAt = 0.8
    /// Closer than this, the pointer is already there.
    static let nearby: CGFloat = 40
    static let pressScale: CGFloat = 0.84
    static let rippleSize: CGFloat = 44
    static let rippleFrom: CGFloat = 0.35
    static let rippleTo: CGFloat = 1.25

    /// A short hop takes less time: clamp(240, 720, 240 + 0.6 × distance) ms (edge-look.md §6.2).
    static func duration(distance: CGFloat) -> Double {
      min(max(0.24, 0.24 + 0.0006 * Double(distance)), Tokens.Time.pointerMove)
    }

    /// The arc's lift at its middle: min(46, 0.09 × distance).
    static func lift(distance: CGFloat) -> CGFloat { min(46, 0.09 * distance) }
  }
}

/// The mockup's curves, for each framework.
nonisolated enum Curves {
  /// `--ease-out`: cubic-bezier(0.2, 0.8, 0.2, 1).
  static let easeOut = UnitBezier(0.2, 0.8, 0.2, 1)
  /// `--ease-drawer`: cubic-bezier(0.32, 0.72, 0, 1).
  static let drawer = UnitBezier(0.32, 0.72, 0, 1)

  static func drawer(_ duration: Double) -> Animation { .timingCurve(0.32, 0.72, 0, 1, duration: duration) }
  static func easeOut(_ duration: Double) -> Animation { .timingCurve(0.2, 0.8, 0.2, 1, duration: duration) }

  static var easeOutTiming: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1) }
  /// Ease-in-out cubic, the pointer's travel.
  static var inOutCubicTiming: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1) }

  /// Ease-in-out cubic, as the mockup writes it.
  static func inOutCubic(_ p: Double) -> Double {
    let p = min(max(p, 0), 1)
    return p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2
  }
}
