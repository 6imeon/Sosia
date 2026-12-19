import AppKit
import Testing

@testable import Overlay

/// Shapes into strokes (docs/research/draw-write-transcript.md §3.1), in AppKit points.
@Suite struct SketchTests {
  let screen = CGRect(x: 0, y: 0, width: 1500, height: 1000)

  @Test func anArrowsTipLandsJustOutsideTheRectItPointsAt() throws {
    let target = CGRect(x: 600, y: 400, width: 100, height: 40)
    let strokes = SketchGeometry.arrow(head: .rect(target), tail: CGPoint(x: 300, y: 700), screen: screen, seed: 3)
    let shaft = try #require(strokes.first)
    let tip = try #require(shaft.last)
    let ring = target.insetBy(dx: -SketchGeometry.arrowGap, dy: -SketchGeometry.arrowGap)
    #expect(!target.contains(tip))
    let onEdge =
      abs(tip.x - ring.minX) < 0.01 || abs(tip.x - ring.maxX) < 0.01 || abs(tip.y - ring.minY) < 0.01
      || abs(tip.y - ring.maxY) < 0.01
    #expect(onEdge)
    #expect(shaft.first == CGPoint(x: 300, y: 700))
    // The barbs meet at the tip, each a barb's length away.
    let barbs = try #require(strokes.last)
    #expect(barbs[1] == tip)
    #expect(abs(hypot(barbs[0].x - tip.x, barbs[0].y - tip.y) - SketchGeometry.barb) < 0.01)
  }

  @Test func anArrowAtAPointEndsOnIt() throws {
    let point = CGPoint(x: 700, y: 500)
    let strokes = SketchGeometry.arrow(head: .point(point), tail: nil, screen: screen, seed: 0)
    let shaft = try #require(strokes.first)
    #expect(shaft.last == point)
    // No tail given: up and to the left.
    #expect(shaft.first == CGPoint(x: 590, y: 590))
  }

  @Test func theDefaultTailTurnsRoundToStayOnScreen() {
    let corner = SketchGeometry.defaultTail(
      for: .rect(CGRect(x: 10, y: 940, width: 50, height: 30)), screen: screen)
    #expect(screen.insetBy(dx: 20, dy: 20).contains(corner))
  }

  @Test func aCircleRingsEveryCornerAndRedrawsTheSame() throws {
    let target = CGRect(x: 400, y: 300, width: 160, height: 50)
    let stroke = try #require(SketchGeometry.circle(around: target, seed: 7).first)
    let path = CGMutablePath()
    path.addLines(between: stroke)
    path.closeSubpath()
    for corner in [
      CGPoint(x: target.minX, y: target.minY), CGPoint(x: target.maxX, y: target.minY),
      CGPoint(x: target.minX, y: target.maxY), CGPoint(x: target.maxX, y: target.maxY),
    ] {
      #expect(path.contains(corner))
    }
    #expect(SketchGeometry.circle(around: target, seed: 7) == SketchGeometry.circle(around: target, seed: 7))
    #expect(SketchGeometry.circle(around: target, seed: 7) != SketchGeometry.circle(around: target, seed: 8))
  }

  @Test func aLineKeepsItsEnds() throws {
    let points = [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 80), CGPoint(x: 120, y: 10)]
    let stroke = try #require(SketchGeometry.line(through: points).first)
    #expect(stroke.first == points[0])
    #expect(stroke.last == points[2])
    #expect(stroke.contains(points[1]))
    #expect(SketchGeometry.line(through: [points[0]]).isEmpty)
  }

  @Test func ticksAndCrossesAreSizedToTheirTarget() {
    #expect(SketchGeometry.markSize(for: CGRect(x: 0, y: 0, width: 10, height: 10)) == 20)
    #expect(SketchGeometry.markSize(for: CGRect(x: 0, y: 0, width: 40, height: 30)) == 24)
    #expect(SketchGeometry.markSize(for: CGRect(x: 0, y: 0, width: 400, height: 300)) == 48)
    #expect(SketchGeometry.cross(in: CGRect(x: 0, y: 0, width: 40, height: 40)).count == 2)
    let tick = SketchGeometry.tick(in: CGRect(x: 0, y: 0, width: 40, height: 40))
    // Short then long, meeting at the bottom.
    #expect(tick.count == 2)
    #expect(tick[0].last == tick[1].first)
    #expect(SketchGeometry.length(tick[0]) < SketchGeometry.length(tick[1]))
  }

  @Test func theUnderlineSitsUnderTheRect() throws {
    let target = CGRect(x: 100, y: 100, width: 200, height: 20)
    let stroke = try #require(SketchGeometry.underline(target).first)
    #expect(stroke.allSatisfy { $0.y < target.minY })
    #expect(stroke.first?.x == target.minX)
    #expect(stroke.last?.x == target.maxX)
  }

  @Test func strokesDrawAtAPaceWithinBounds() {
    #expect(SketchGeometry.duration(of: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)]) == 0.16)
    #expect(SketchGeometry.duration(of: [CGPoint(x: 0, y: 0), CGPoint(x: 5000, y: 0)]) == 0.6)
    #expect(abs(SketchGeometry.duration(of: [CGPoint(x: 0, y: 0), CGPoint(x: 420, y: 0)]) - 0.3) < 0.0001)
  }

  @Test func notesStayOnScreen() {
    let size = CGSize(width: 200, height: 30)
    let atEdge = NoteLayout.frame(size: size, at: CGPoint(x: 1450, y: 10), screen: screen)
    #expect(screen.contains(atEdge))
    // No room under a target at the bottom: the text goes above it.
    let target = CGRect(x: 100, y: 5, width: 80, height: 20)
    let beside = NoteLayout.frame(size: size, beside: target, screen: screen)
    #expect(beside.minY >= target.maxY)
  }

  @Test func aLabelCanSitInTheMiddleOfABox() {
    let size = CGSize(width: 80, height: 20)
    let box = CGRect(x: 400, y: 400, width: 200, height: 70)
    let centred = NoteLayout.frame(size: size, centredIn: box, screen: screen)
    #expect(abs(centred.midX - box.midX) < 0.01)
    #expect(abs(centred.midY - box.midY) < 0.01)
  }

  @Test func aHugeArrowDoesntTrap() {
    let strokes = SketchGeometry.arrow(
      head: .point(.zero), tail: CGPoint(x: 1e300, y: 0), screen: screen, seed: 0)
    #expect(strokes.first?.count == 41)
  }

  @Test func labelsSitUnderADrawingOrAtAnArrowsTail() {
    let size = CGSize(width: 80, height: 20)
    let drawing = CGRect(x: 400, y: 400, width: 200, height: 60)
    let under = NoteLayout.frame(size: size, under: drawing, screen: screen)
    #expect(abs(under.midX - drawing.midX) < 0.01)
    #expect(under.maxY <= drawing.minY)
    // A tail up and to the left of the head: the label sits above the tail, centred on it.
    let tail = CGPoint(x: 300, y: 700)
    let atTail = NoteLayout.frame(size: size, atTail: tail, head: CGPoint(x: 500, y: 500), screen: screen)
    #expect(screen.contains(atTail))
    #expect(atTail.minY > tail.y)
    #expect(abs(atTail.midX - tail.x) < 0.01)
  }

  @Test func halosContrastWithTheirInk() {
    #expect(Theme.day.halo(for: .blue) == RGBA(0xFFFFFF, alpha: 0.85))
    #expect(Theme.night.halo(for: .blue) == RGBA(0x101218, alpha: 0.85))
    #expect(Theme.day.halo(for: .white) == RGBA(0x101218, alpha: 0.85))
    #expect(Theme.night.halo(for: .black) == RGBA(0xFFFFFF, alpha: 0.85))
  }

  @Test func writingIsCutAtItsLimit() {
    let long = String(repeating: "a", count: 500)
    #expect(Writing(long, place: .at(.zero)).text.count == Writing.limit)
  }
}

@Suite struct TranscriptLogTests {
  @Test func linesUpdateInPlaceByID() {
    var log = TranscriptLog()
    log.put(TranscriptLine(id: 1, source: .you, text: "What", provisionalWords: 1))
    log.put(TranscriptLine(id: 2, source: .sosia, text: "Hi"))
    log.put(TranscriptLine(id: 1, source: .you, text: "What time is it"))
    #expect(log.lines.map(\.text) == ["What time is it", "Hi"])
    #expect(log.lines.first?.provisionalWords == 0)
  }

  @Test func anEmptyLineAndADroppedOneGo() {
    var log = TranscriptLog()
    log.put(TranscriptLine(id: 1, source: .you, text: "Hm"))
    log.put(TranscriptLine(id: 2, source: .sosia, text: "Yes"))
    log.put(TranscriptLine(id: 1, source: .you, text: "  "))
    #expect(log.lines.map(\.id) == [2])
    log.drop(2)
    #expect(log.lines.isEmpty)
  }

  @Test func itKeepsTheNewestTwoHundred() {
    var log = TranscriptLog()
    for id in 1...250 { log.put(TranscriptLine(id: id, source: .you, text: "line \(id)")) }
    #expect(log.lines.count == TranscriptLog.limit)
    #expect(log.lines.first?.id == 51)
    #expect(log.lines.last?.id == 250)
  }

  @Test func theCaptionsAreTheNewestTwoLines() {
    var log = TranscriptLog()
    #expect(log.captions.isEmpty)
    log.put(TranscriptLine(id: 1, source: .you, text: "Open Notes"))
    #expect(log.captions.map(\.id) == [1])
    log.put(TranscriptLine(id: 2, source: .sosia, text: "Done."))
    log.put(TranscriptLine(id: 3, source: .you, text: "Thanks"))
    #expect(log.captions.map(\.id) == [2, 3])
    // A line updated in place keeps its spot.
    log.put(TranscriptLine(id: 2, source: .sosia, text: "Done. Anything else?"))
    #expect(log.captions.map(\.text) == ["Done. Anything else?", "Thanks"])
  }
}
