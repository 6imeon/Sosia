import CoreGraphics
import QuartzCore
import Testing

@testable import Overlay

/// A picture on the screen: one mark, moved and scaled whole (plan 97).
@Suite struct PictureTests {
  static let parts = [
    PicturePart([[.zero, CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), .zero]], ink: .black, fill: .red, width: 4),
    PicturePart([[CGPoint(x: 10, y: 10), CGPoint(x: 20, y: 20)]], ink: .white),
  ]

  static func mark() -> Mark {
    let picture = Picture(parts: parts)
    return Mark(
      serial: 1, kind: .picture(picture), rect: picture.bounds, label: nil, sticky: true,
      tag: MarkTag(id: 1, name: "rabbit"), made: "picture")
  }

  @Test func itsRoomTakesInTheWidthOfItsLines() {
    #expect(Picture(parts: Self.parts).bounds == CGRect(x: -2, y: -2, width: 104, height: 104))
  }

  @Test func itScalesFromItsMiddleWithItsWords() {
    let words = MarkEditorTests.writing(2, "Hop", id: 2, name: "rabbit")
    let outcome = MarkEditor.apply([MarkChange(.name("rabbit"), scale: 2)], to: [Self.mark(), words])
    // About the middle of the picture and its words; the words' frame is measured again at their new size (plan 122).
    let whole = Self.mark().rect.union(words.rect)
    func far(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX - whole.midX, y: rect.midY - whole.midY) }
    for (was, now) in zip([Self.mark(), words], outcome.marks) {
      let (from, to) = (far(was.rect), far(now.rect))
      #expect(hypot(to.x - 2 * from.x, to.y - 2 * from.y) < 0.5)
    }
    guard case .picture(let picture) = outcome.marks[0].kind, case .note(let note) = outcome.marks[1].kind else {
      Issue.record("changed kind")
      return
    }
    #expect(picture.parts[0].width == 8 && abs(picture.bounds.width - 208) < 0.01)
    #expect(note.points == 40)
  }

  @Test func whatCannotScaleSaysSo() {
    let box = Mark(
      serial: 3, kind: .box, rect: CGRect(x: 0, y: 0, width: 9, height: 9), label: nil, sticky: true,
      tag: MarkTag(id: 3, name: nil), made: "highlight")
    let outcome = MarkEditor.apply([MarkChange(.id(3), scale: 2)], to: [box])
    #expect(outcome.marks == [box] && outcome.report.notes.first?.contains("keeps its size") == true)
  }

  @Test func oneThatOnlyMovedSlides() {
    #expect(Self.mark().shift(to: Self.mark().offsetBy(dx: 30, dy: -5)) == CGVector(dx: 30, dy: -5))
    #expect(Self.mark().drawsItselfOn)
  }

  @Test @MainActor func itIsDrawnBackToFrontWithItsFills() throws {
    let view = MarksView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
    view.show([Self.mark()])
    let layers = try #require(view.drawn(1)?.sublayers)
    // The halo, then the two parts.
    #expect(layers.count == 3)
    let first = try #require(layers[1].sublayers?.compactMap { $0 as? CAShapeLayer })
    #expect(first.first?.fillColor != nil && first.first?.strokeColor == nil && first.last?.lineWidth == 4)
  }

  /// A whisker drawn after the head has no pale edge over it, and keeps one beside it (plan 98).
  @Test @MainActor func aLaterPieceHasNoHaloOverThePicture() throws {
    let whisker = Picture(parts: [PicturePart([[CGPoint(x: 60, y: 50), CGPoint(x: 150, y: 50)]], ink: .black)])
    let later = Mark(
      serial: 2, kind: .picture(whisker), rect: whisker.bounds, label: nil, sticky: true,
      tag: MarkTag(id: 2, name: "rabbit"), made: "picture")
    let view = MarksView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
    view.show([Self.mark(), later])
    #expect(view.drawn(1)?.sublayers?.first?.mask == nil)
    let clear = try #require((view.drawn(2)?.sublayers?.first?.mask as? CAShapeLayer)?.path)
    #expect(!clear.contains(CGPoint(x: 80, y: 50)) && clear.contains(CGPoint(x: 130, y: 50)))
  }

  /// Many pieces cost no time to clear.
  @Test @MainActor func clearingTheHaloIsQuick() {
    let round = PicturePart(
      [(0...200).map { CGPoint(x: 150 + 90 * cos(Double($0) * .pi / 100), y: 150 + 90 * sin(Double($0) * .pi / 100)) }],
      ink: .black, fill: .red)
    let picture = Picture(parts: Array(repeating: round, count: 4))
    let marks = (1...20).map {
      Mark(
        serial: $0, kind: .picture(picture), rect: picture.bounds, label: nil, sticky: true,
        tag: MarkTag(id: $0, name: "rabbit"), made: "picture")
    }
    let view = MarksView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
    view.show(Array(marks.dropLast()))
    let start = ContinuousClock.now
    view.show(marks)
    let took = ContinuousClock.now - start
    #expect(took < .seconds(5))
  }

  @Test func aBigPictureIsDrawnInSeconds() {
    let many = Picture(parts: Array(repeating: Self.parts[0], count: 60))
    #expect(many.parts.reduce(0) { $0 + many.duration(of: $1) } <= Picture.longest + 0.01)
  }

  @Test func aColourSaysItsHex() {
    #expect(Ink.black.hex == "#1c1c1e" && Ink(rawValue: "#abc")?.hex == "#aabbcc")
  }
}
