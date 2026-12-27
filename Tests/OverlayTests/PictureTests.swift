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
    let (before, after) = (Self.mark().rect.union(words.rect), outcome.marks[0].rect.union(outcome.marks[1].rect))
    #expect(abs(after.midX - before.midX) < 0.01 && abs(after.width - 2 * before.width) < 0.01)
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

  @Test func aBigPictureIsDrawnInSeconds() {
    let many = Picture(parts: Array(repeating: Self.parts[0], count: 60))
    #expect(many.parts.reduce(0) { $0 + many.duration(of: $1) } <= Picture.longest + 0.01)
  }

  @Test func aColourSaysItsHex() {
    #expect(Ink.black.hex == "#1c1c1e" && Ink(rawValue: "#abc")?.hex == "#aabbcc")
  }
}
