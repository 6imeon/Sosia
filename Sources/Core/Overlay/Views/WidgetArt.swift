import SwiftUI
import WidgetFacts

/// Draws a card's scene, edge to edge (plan 64). It is drawn once: only a timer's hand moves after that.
struct WidgetBackdrop: View {
  let scene: WidgetScene
  /// Without it, only the colours: for Increase Contrast.
  var hasArt = true
  var timer: Countdown?

  var body: some View {
    // Over the colours, not beside them, so a drawing taller than a short card can't stretch what is behind it.
    gradient
      .overlay(alignment: .topTrailing) { if hasArt { art } }
      .clipped()
      .accessibilityHidden(true)
      .allowsHitTesting(false)
  }

  @ViewBuilder private var art: some View {
    switch scene {
    case .plain, .map, .notepad, .newsprint, .watching: EmptyView()
    case .leaf(let day):
      Text("\(day)").font(.system(size: 112, weight: .bold)).tracking(-5).monospacedDigit()
        .foregroundStyle(WidgetArt.leafNumber.color).fixedSize()
        .padding(.top, 44).padding(.trailing, 16)
    case .clock: ClockFace(timer: timer)
    default: Canvas { canvas, size in WidgetArt.draw(scene, on: &canvas, size) }
    }
  }

  private var gradient: some View {
    // Aluminium's sheen and a banknote's ink run across.
    let isAcross = [.metal, .banknote].contains(scene)
    return LinearGradient(
      colors: scene.fill.map(\.color), startPoint: isAcross ? .topLeading : .top,
      endPoint: isAcross ? UnitPoint(x: 1, y: 0.8) : .bottom)
  }
}

/// Half a clock at the card's right edge. Its hand goes up that half once a minute, and is at the top as each ends.
private struct ClockFace: View {
  let timer: Countdown?
  /// Clear of "Time’s up" and "1:06:42".
  private static let radius = WidgetArt.clockRadius

  var body: some View {
    ZStack {
      Canvas { canvas, size in
        canvas.translateBy(x: size.width, y: size.height / 2)
        let radius = Self.radius
        for minute in 0..<60 {
          let isFive = minute % 5 == 0
          var mark = Path()
          mark.move(to: CGPoint(x: 0, y: -radius))
          mark.addLine(to: CGPoint(x: 0, y: -radius + (isFive ? 13 : 6)))
          canvas.stroke(
            mark.applying(CGAffineTransform(rotationAngle: .pi * CGFloat(minute) / 30)),
            with: .color(WidgetInks.clock.ink.color), style: StrokeStyle(lineWidth: isFive ? 3 : 1.2, lineCap: .round))
        }
      }
      if let timer {
        TimelineView(.animation(minimumInterval: 0.5, paused: timer.isPaused)) { context in
          Hand()
            .stroke(WidgetInks.clock.accent.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            .overlay(alignment: .center) { Circle().fill(WidgetInks.clock.accent.color).frame(width: 11, height: 11) }
            .frame(width: 2 * Self.radius, height: 2 * Self.radius)
            .rotationEffect(.degrees(WidgetArt.hand(timer.left(context.date))))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .offset(x: Self.radius)
      }
    }
  }

  private struct Hand: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
      Path { path in
        path.move(to: CGPoint(x: rect.midX, y: rect.midY + 9))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY + 20))
      }
    }
  }
}

/// The still drawings.
enum WidgetArt {
  /// The larger shapes under words, as the contrast test needs them.
  nonisolated static let dayCloud = RGBA(0xFFFFFF, alpha: 0.5)
  nonisolated static let nightCloud = RGBA(0x8FA3C8, alpha: 0.075)
  nonisolated static let nightFlake = RGBA(0xFFFFFF, alpha: 0.1)
  nonisolated static let ball = RGBA(0xB3D5EA, alpha: 0.6)
  nonisolated static let clockRadius: CGFloat = 84
  /// Clockwise from the top, for this many seconds left: from straight down to straight up, on the side that shows.
  nonisolated static func hand(_ left: TimeInterval) -> Double {
    360 - left.rounded(.up).truncatingRemainder(dividingBy: 60) * 3
  }
  nonisolated static let leafNumber = WidgetInks.light.ink.opacity(0.1)

  static func draw(_ scene: WidgetScene, on canvas: inout GraphicsContext, _ size: CGSize) {
    switch scene {
    case .sky(let sky): draw(sky, on: &canvas, size)
    case .clouds:
      let floor = size.height
      clouds(
        [(40, floor - 32, 1), (150, floor - 14, 1.1), (262, floor - 31, 1.05), (352, floor - 14, 1.1)],
        RGBA(0xFFFFFF, alpha: 0.8), on: &canvas
      )
    case .graph: graph(on: &canvas, size)
    case .board: dots(on: &canvas, size)
    case .banknote:
      let centre = CGAffineTransform(translationX: size.width, y: 80)
      canvas.stroke(rosette.applying(centre), with: .color(RGBA(0x1E7A55, alpha: 0.5).color), lineWidth: 0.8)
    case .globe: globe(on: &canvas, size)
    case .metal:
      // Light along the top edge, as on a milled case.
      canvas.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: 1.5)), with: .color(.white))
    case .plain, .map, .notepad, .leaf, .clock, .newsprint, .watching: break
    }
  }

  // MARK: - Skies

  private static func draw(_ sky: WidgetSky, on canvas: inout GraphicsContext, _ size: CGSize) {
    // Clouds dim enough at night, and in a storm, that pale words still stand out on them.
    let cloudy = { (canvas: inout GraphicsContext, places: [(Double, Double, Double)]) in
      clouds(places, sky.isDark ? nightCloud : dayCloud, on: &canvas)
    }
    // Low, and right across, for rain and snow.
    let ceiling = [(60.0, 4.0, 1.15), (208, -4, 1.25), (346, 6, 1.15)]
    if !sky.isDay, [.clear, .partly].contains(sky.weather) { stars(on: &canvas, size) }
    switch sky.weather {
    case .clear:
      if sky.isDay {
        let sun = CGPoint(x: size.width - 40, y: 74)
        canvas.fill(
          Path(ellipseIn: CGRect(x: sun.x - 170, y: sun.y - 170, width: 340, height: 340)),
          with: .radialGradient(
            Gradient(colors: [RGBA(0xFFF3C4).color, RGBA(0xFFF3C4, alpha: 0).color]), center: sun, startRadius: 12,
            endRadius: 170))
      }
    case .partly: cloudy(&canvas, [(286, 96, 0.95), (70, 214, 1.1), (300, 372, 1.35)])
    case .overcast:
      cloudy(&canvas, [(262, 78, 1), (60, 150, 0.95), (330, 235, 1.15), (90, 330, 1.35), (300, 400, 1.5)])
    case .fog:
      canvas.drawLayer { banks in
        banks.addFilter(.blur(radius: 9))
        for (index, y) in stride(from: 40.0, to: size.height, by: 62).enumerated() {
          let bank = CGRect(x: index % 2 == 0 ? -40 : 80, y: y, width: size.width - 40, height: 30)
          banks.fill(
            Path(roundedRect: bank, cornerRadius: 15),
            with: .color(sky.isDark ? nightCloud.color : RGBA(0xFFFFFF, alpha: 0.8).color))
        }
      }
    case .rain, .storm:
      cloudy(&canvas, ceiling)
      streaks(on: &canvas, size, sky.isDark ? RGBA(0xA9C8FF, alpha: 0.22) : RGBA(0x24557F, alpha: 0.26))
      if sky.weather == .storm { bolt(on: &canvas, size) }
    case .snow:
      cloudy(&canvas, ceiling)
      flakes(on: &canvas, size, sky.isDark ? nightFlake : RGBA(0xFFFFFF, alpha: 0.95))
    }
  }

  /// Each at a place and a size. They are filled as one, so where they meet they aren't twice as white.
  private static func clouds(
    _ places: [(x: Double, y: Double, scale: Double)], _ colour: RGBA, on canvas: inout GraphicsContext
  ) {
    var all = Path()
    for (x, y, scale) in places {
      all.addPath(cloud, transform: CGAffineTransform(translationX: x, y: y).scaledBy(x: scale, y: scale))
    }
    canvas.fill(all, with: .color(colour.color))
  }

  private static let cloud = Path { path in
    path.addRoundedRect(in: CGRect(x: -92, y: 0, width: 190, height: 36), cornerSize: CGSize(width: 18, height: 18))
    for (x, y, radius) in [(-40.0, 2.0, 29.0), (6, -12, 41), (54, 4, 26)] {
      path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
    }
  }

  /// Scattered evenly, and the same each time: the golden ratio's steps never bunch up.
  private static func scatter(_ count: Int, _ size: CGSize) -> [(place: CGPoint, chance: Double)] {
    (0..<count).map { index in
      let step = Double(index)
      let across = (step * 0.754_877_666).truncatingRemainder(dividingBy: 1)
      let down = (step * 0.569_840_291).truncatingRemainder(dividingBy: 1)
      return (
        CGPoint(x: across * size.width, y: down * size.height), (step * 0.381_966).truncatingRemainder(dividingBy: 1)
      )
    }
  }

  private static func stars(on canvas: inout GraphicsContext, _ size: CGSize) {
    for (place, chance) in scatter(70, size) {
      let radius = 0.5 + 0.7 * chance
      canvas.fill(
        Path(ellipseIn: CGRect(x: place.x, y: place.y, width: 2 * radius, height: 2 * radius)),
        with: .color(.white.opacity(0.12 + 0.33 * chance)))
    }
  }

  private static func streaks(on canvas: inout GraphicsContext, _ size: CGSize, _ colour: RGBA) {
    var rain = Path()
    for (place, chance) in scatter(Int(size.height / 5), size) where place.y > 44 {
      let length = 9 + 9 * chance
      rain.move(to: place)
      rain.addLine(to: CGPoint(x: place.x - length * 0.32, y: place.y + length))
    }
    canvas.stroke(rain, with: .color(colour.color), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
  }

  private static func flakes(on canvas: inout GraphicsContext, _ size: CGSize, _ colour: RGBA) {
    var snow = Path()
    for (place, chance) in scatter(Int(size.height / 6), size) {
      let radius = 1.2 + 2 * chance
      snow.addEllipse(in: CGRect(x: place.x, y: place.y, width: 2 * radius, height: 2 * radius))
    }
    canvas.fill(snow, with: .color(colour.color))
  }

  private static func bolt(on canvas: inout GraphicsContext, _ size: CGSize) {
    let bolt = Path { path in
      path.addLines([
        CGPoint(x: 14, y: 0), CGPoint(x: -12, y: 46), CGPoint(x: 6, y: 46), CGPoint(x: -8, y: 96),
        CGPoint(x: 28, y: 34),
        CGPoint(x: 9, y: 34), CGPoint(x: 26, y: 0),
      ])
      path.closeSubpath()
    }
    canvas.fill(
      bolt.applying(CGAffineTransform(translationX: size.width - 104, y: 6).scaledBy(x: 0.9, y: 0.9)),
      with: .color(RGBA(0xFFE08A, alpha: 0.3).color))
  }

  // MARK: - Papers and boards

  private static func graph(on canvas: inout GraphicsContext, _ size: CGSize) {
    let step = 18.0
    var (fine, bold) = (Path(), Path())
    for index in 1...Int(max(size.width, size.height) / step + 1) {
      let along = Double(index) * step
      var lines = Path()
      if along < size.width { lines.addRect(CGRect(x: along, y: 0, width: 1, height: size.height)) }
      if along < size.height { lines.addRect(CGRect(x: 0, y: along, width: size.width, height: 1)) }
      if index % 5 == 0 { bold.addPath(lines) } else { fine.addPath(lines) }
    }
    canvas.fill(fine, with: .color(RGBA(0x3E82BE, alpha: 0.12).color))
    canvas.fill(bold, with: .color(RGBA(0x3E82BE, alpha: 0.24).color))
  }

  /// The holes of a dot-matrix board.
  private static func dots(on canvas: inout GraphicsContext, _ size: CGSize) {
    var dots = Path()
    for y in stride(from: 3.0, to: size.height, by: 6) {
      for x in stride(from: 3.0, to: size.width, by: 6) { dots.addRect(CGRect(x: x, y: y, width: 1.5, height: 1.5)) }
    }
    canvas.fill(dots, with: .color(.white.opacity(0.05)))
  }

  /// A banknote's fine pattern, round its own middle.
  private static let rosette = Path { path in
    for ring in 0..<16 {
      let points = stride(from: 0.0, to: 360, by: 2).map { degrees in
        let angle = degrees * .pi / 180
        let radius = 56 + Double(ring) * 5.1 + 15.5 * sin(9 * angle + Double(ring) * 0.42) * cos(3 * angle)
        return CGPoint(x: radius * cos(angle), y: radius * sin(angle))
      }
      path.addLines(points)
      path.closeSubpath()
    }
  }

  private static func globe(on canvas: inout GraphicsContext, _ size: CGSize) {
    let radius = 138.0
    let ball = CGRect(x: size.width - 176, y: size.height / 2 - radius, width: 2 * radius, height: 2 * radius)
    canvas.fill(Path(ellipseIn: ball), with: .color(WidgetArt.ball.color))
    var lines = Path()
    lines.addEllipse(in: ball)
    for share in [0.0, 0.36, 0.7] { lines.addEllipse(in: ball.insetBy(dx: radius * (1 - share), dy: 0)) }
    for share in [-0.72, -0.38, 0, 0.38, 0.72] {
      let half = radius * (1 - share * share).squareRoot()
      lines.move(to: CGPoint(x: ball.midX - half, y: ball.midY + share * radius))
      lines.addLine(to: CGPoint(x: ball.midX + half, y: ball.midY + share * radius))
    }
    canvas.stroke(lines, with: .color(RGBA(0x3F7FA8, alpha: 0.3).color), lineWidth: 1)
  }
}
