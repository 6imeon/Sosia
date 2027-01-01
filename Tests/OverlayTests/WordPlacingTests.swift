import AppKit
import Testing

@testable import Overlay

/// Words line up with what they belong to (plan 122). Distances are measured in the ink itself, as `MarksView` draws it, on a
/// screen with one pixel a point and with two.
@MainActor
@Suite(.serialized, .enabled(if: !NSScreen.screens.isEmpty)) struct WordPlacingTests {
  static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
  nonisolated static let words = [
    "Tide", "How the tides work", "The Moon pulls the sea nearest to it the hardest",
    "Donaudampfschifffahrtsgesellschaftskapitän and his crew",
  ]

  /// Draws on a real overlay, behind everything, and gives its marks.
  private func marks(_ draw: (Overlay) -> Void) throws -> (marks: [Mark], screen: CGRect) {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer { overlay.sleep() }
    draw(overlay)
    return (overlay.marks, try #require(NSScreen.screens.first).frame)
  }

  /// Round the ink of a note's words, halo left out, in the coordinates of its mark, and how many lines they take.
  static func ink(_ mark: Mark, scale: CGFloat) throws -> (all: CGRect, lines: Int) {
    let edge: CGFloat = 20
    let size = CGSize(width: mark.rect.width + 2 * edge, height: mark.rect.height + 2 * edge)
    let view = MarksView(frame: CGRect(origin: .zero, size: size))
    view.show([mark.offsetBy(dx: edge - mark.rect.minX, dy: edge - mark.rect.minY)], animated: false)
    let layer = try #require(view.drawn(mark.serial))
    layer.sublayers?.forEach { $0.shadowOpacity = 0 }
    let (width, height) = (Int(size.width * scale), Int(size.height * scale))
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    try pixels.withUnsafeMutableBytes { bytes in
      let context = try #require(
        CGContext(
          data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.scaleBy(x: scale, y: scale)
      layer.render(in: context)
    }
    let rows = (0..<height).map { y in (0..<width).filter { pixels[(y * width + $0) * 4 + 3] > 60 } }
    let used = rows.indices.filter { !rows[$0].isEmpty }
    let (top, bottom) = (try #require(used.first), try #require(used.last))
    let (left, right) = (rows.compactMap(\.first).min() ?? 0, rows.compactMap(\.last).max() ?? 0)
    // Rows are from the top; a gap of a sixth of the letters' height or more is between lines.
    let font: CGFloat = if case .note(let note) = mark.kind { note.points } else { 15 }
    var lines = 1
    for (a, b) in zip(used, used.dropFirst()) where CGFloat(b - a) > font * scale / 6 { lines += 1 }
    let all = CGRect(
      x: CGFloat(left) / scale, y: size.height - CGFloat(bottom + 1) / scale, width: CGFloat(right - left + 1) / scale,
      height: CGFloat(bottom - top + 1) / scale)
    return (all.offsetBy(dx: mark.rect.minX - edge, dy: mark.rect.minY - edge), lines)
  }

  private static func note(_ mark: Mark) -> Note? { if case .note(let note) = mark.kind { note } else { nil } }

  /// A picture's words went onto two lines from 360 points, each from the left: 33 points off its middle.
  @Test(arguments: words, [CGFloat(9), 16, 24, 40]) func aPicturesWordsAreOneLineRoundTheirSpot(
    text: String, size: CGFloat
  ) throws {
    let place = CGPoint(x: 700, y: 400)
    let (marks, screen) = try marks {
      $0.write(
        Writing(
          text, place: .centred(in: CGRect(origin: place, size: .zero)), style: MarkTextStyle(points: size),
          sticky: true))
    }
    let mark = try #require(marks.first)
    let middle = CGPoint(x: place.x, y: screen.height - place.y)
    for scale in [CGFloat(1), 2] {
      let ink = try Self.ink(mark, scale: scale)
      // Longer than the screen is the one reason for more lines.
      if mark.rect.width < screen.width - 40 {
        #expect(ink.all.height < size * 1.4, "\(ink.all)")
      }
      if mark.rect.minX > 9, mark.rect.maxX < screen.width - 9 {
        #expect(abs(ink.all.midX - middle.x) <= 2 && abs(ink.all.midY - middle.y) <= max(3, size / 6), "\(ink.all)")
      }
      #expect(screen.contains(ink.all))
    }
  }

  /// Made smaller, a word's frame was too narrow for it: its last letters went to a line below, out of sight.
  @Test(arguments: words, [CGFloat(0.3), 0.5, 0.7, 1.5, 2]) func scaledWordsStillFitTheirFrame(
    text: String, scale: CGFloat
  ) throws {
    let (marks, _) = try marks {
      $0.write(
        Writing(
          text, place: .centred(in: CGRect(x: 700, y: 400, width: 0, height: 0)), style: MarkTextStyle(points: 20),
          sticky: true, tag: MarkTag(id: 1, name: "tides")))
    }
    let before = try #require(marks.first)
    let after = try #require(MarkEditor.apply([MarkChange(.name("tides"), scale: scale)], to: marks).marks.first)
    let note = try #require(Self.note(after))
    #expect(NoteLayout.size(of: note) == after.rect.size)
    #expect(abs(after.rect.midX - before.rect.midX) < 0.01 && abs(after.rect.midY - before.rect.midY) < 0.01)
    for pixels in [CGFloat(1), 2] {
      let ink = try Self.ink(after, scale: pixels)
      #expect(ink.all.height < note.points * 1.4 && after.rect.insetBy(dx: -1, dy: -1).contains(ink.all), "\(ink.all)")
      #expect(abs(ink.all.midX - after.rect.midX) <= 2)
    }
  }

  nonisolated static let lines: [String: [CGPoint]] = [
    "flat": [CGPoint(x: 200, y: 300), CGPoint(x: 600, y: 300)],
    "diagonal": [CGPoint(x: 200, y: 200), CGPoint(x: 600, y: 600)],
    "arch": [CGPoint(x: 200, y: 600), CGPoint(x: 400, y: 200), CGPoint(x: 600, y: 600)],
    "cup": [CGPoint(x: 200, y: 200), CGPoint(x: 400, y: 600), CGPoint(x: 600, y: 200)],
    "upright": [CGPoint(x: 500, y: 200), CGPoint(x: 500, y: 600)],
    "wave": (0...12).map { CGPoint(x: 200 + 50 * Double($0), y: 400 + 60 * sin(Double($0))) },
  ]

  /// Under the middle of a drawn line's box, its label was up to 167 points from the line itself.
  @Test(arguments: Array(lines.keys), ["Up", "Rising fast", "Rising faster than last year, by a fifth"])
  func aLinesLabelIsByTheLine(shape: String, label: String) throws {
    let points = try #require(Self.lines[shape])
    let (marks, screen) = try marks { $0.draw(Drawing(.line(points), label: label, sticky: true)) }
    try #require(marks.count == 2)
    guard case .sketch(let sketch) = marks[0].kind else {
      Issue.record("not a line")
      return
    }
    let words = marks[1].rect
    let near = Self.distance(from: words, to: sketch.strokes[0])
    #expect(near > 3 && near <= 14, "\(near)")
    #expect(screen.contains(words))
  }

  /// The nearest a line comes to a rect.
  static func distance(from rect: CGRect, to line: [CGPoint]) -> CGFloat {
    zip(line, line.dropFirst()).flatMap { a, b in
      (0...20).map { step -> CGFloat in
        let t = CGFloat(step) / 20
        let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        return hypot(max(rect.minX - p.x, 0, p.x - rect.maxX), max(rect.minY - p.y, 0, p.y - rect.maxY))
      }
    }.min() ?? .infinity
  }

  @Test func anOutlinesLabelStaysUnderIt() throws {
    let square = [(300, 300), (500, 300), (500, 450), (300, 450), (300, 300)].map { CGPoint(x: $0.0, y: $0.1) }
    let (marks, _) = try marks { $0.draw(Drawing(.line(square), label: "Room", sticky: true)) }
    try #require(marks.count == 2)
    #expect(marks[1].rect.maxY <= marks[0].rect.minY && abs(marks[1].rect.midX - marks[0].rect.midX) < 1)
  }

  /// A highlight at the foot or the side of the screen had its tag off it.
  @Test(arguments: [
    CGRect(x: 600, y: 400, width: 120, height: 40), CGRect(x: 600, y: 10, width: 120, height: 40),
    CGRect(x: 4, y: 300, width: 24, height: 24), CGRect(x: 1410, y: 300, width: 24, height: 24),
    CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: 1400, y: 2, width: 38, height: 20),
  ]) func aHighlightsTagIsOnTheScreen(box: CGRect) throws {
    let view = MarksView(frame: Self.screen)
    view.show(
      [Mark(serial: 1, kind: .box, rect: box, label: "Press this one to start", sticky: true)], animated: false)
    let tag = try #require(view.drawn(1)?.sublayers?.last).frame
    #expect(Self.screen.contains(tag), "\(tag)")
    #expect(Self.distance(from: tag, to: [CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.midX, y: box.maxY)]) < 60)
    // Beside it, not over it, wherever there is room.
    if box.height < 800 { #expect(!tag.intersects(box)) }
  }

  @Test func aTagAcrossTwoScreensIsOnOneOfThem() {
    let (left, right) = (Self.screen, Self.screen.offsetBy(dx: 1440, dy: 0))
    let mark = Mark(
      serial: 1, kind: .box, rect: CGRect(x: 1400, y: 300, width: 100, height: 40), label: "Here", sticky: true)
    #expect(MarkGeometry.local([mark], on: left, of: [left, right]).first?.label == nil)
    #expect(MarkGeometry.local([mark], on: right, of: [left, right]).first?.label == "Here")
  }

  /// A picture's word was there 0.2 s after it was asked for, and its shape as much as 2.8 s later.
  @Test func wordsComeAsTheirShapeIsDone() throws {
    let part = PicturePart([[.zero, CGPoint(x: 400, y: 0), CGPoint(x: 400, y: 400)]], ink: .black)
    let picture = Picture(parts: Array(repeating: part, count: 5))
    let drawing = Mark(
      serial: 1, kind: .picture(picture), rect: picture.bounds, sticky: true, tag: MarkTag(id: 1, name: "moon"))
    func words(_ serial: Int, _ name: String?) -> Mark {
      Mark(
        serial: serial, kind: .note(Note(text: "Moon", size: .small, ink: .black)),
        rect: CGRect(x: 100, y: 100, width: 60, height: 20), sticky: true, tag: MarkTag(id: serial, name: name))
    }
    let view = MarksView(frame: Self.screen)
    let start = CACurrentMediaTime()
    view.show([drawing])
    view.show([drawing, words(2, "moon"), words(3, "sun"), words(4, nil)])
    let drawn = picture.parts.reduce(0) { $0 + picture.duration(of: $1) }
    let fade = try #require(view.drawn(2)?.animation(forKey: "fade"))
    #expect(abs(fade.beginTime - start - drawn) < 0.1 && fade.fillMode == .backwards)
    // All there as the picture's halo is, so the whole takes no longer than it did.
    let halo = try #require(
      view.drawn(1)?.sublayers?.first?.sublayers?.first == nil ? nil : view.drawn(1)?.sublayers?.first)
    let last = try #require(halo.animation(forKey: "draw"))
    #expect(fade.beginTime + fade.duration <= last.beginTime + last.duration + 0.01)
    // Words of something else don't wait, nor do any with Reduce Motion.
    for other in [3, 4] { #expect(view.drawn(other)?.animation(forKey: "fade")?.beginTime == 0) }
    let still = MarksView(frame: Self.screen)
    still.reduceMotion = true
    still.show([drawing])
    still.show([drawing, words(2, "moon")])
    #expect(still.drawn(2)?.animation(forKey: "fade")?.beginTime == 0)
  }
}
