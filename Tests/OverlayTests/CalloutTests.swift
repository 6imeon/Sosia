import CoreGraphics
import Testing

@testable import Overlay

/// Sosia moves and resizes its own marks, and its notes can be callouts with a line (plan 25).
@Suite struct CalloutTests {
  private static let primaryHeight: CGFloat = 1000
  private static let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)

  private static func screenNote(_ text: String, size: Writing.Size = .medium, at rect: CGRect) -> Mark {
    Mark(
      serial: 1, kind: .screenNote(ScreenNote(text: text, tone: .light, size: size, line: true)), rect: rect,
      label: nil, sticky: true, tag: MarkTag(id: 7, name: "step"), made: "note")
  }

  private static func box(at rect: CGRect) -> Mark {
    Mark(
      serial: 2, kind: .box, rect: rect, label: "Record", sticky: true, tag: MarkTag(id: 8, name: nil),
      made: "highlight")
  }

  // MARK: Sizes

  @Test func notesComeInThreeSizes() {
    #expect(NoteMetrics.fontSize(.small) == 14)
    #expect(NoteMetrics.fontSize(.medium) == 17)
    #expect(NoteMetrics.fontSize(.large) == 22)
    #expect(NoteMetrics.widest(.small) == 274)
    #expect(NoteMetrics.widest(.medium) == 332)
    #expect(NoteMetrics.widest(.large) == 430)
    let text = "Click Record, then say a short phrase."
    let small = NoteMetrics.size(of: text, .small)
    let large = NoteMetrics.size(of: text, .large)
    #expect(small.width < NoteMetrics.size(of: text).width && NoteMetrics.size(of: text).width < large.width)
    #expect(NoteMetrics.size(of: ScreenNote(text: text, size: .large)) == large)
  }

  @Test func aNotesSizeChangesFromItsTopLeft() throws {
    let first = NoteMetrics.size(of: "Play it back")
    let mark = Self.screenNote("Play it back", at: CGRect(x: 100, y: 500, width: first.width, height: first.height))
    let outcome = MarkEditor.apply([MarkChange(.id(7), size: .large)], to: [mark], screens: [Self.screen])
    let changed = try #require(outcome.marks.first)
    #expect(changed.rect.size == NoteMetrics.size(of: "Play it back", .large))
    #expect(changed.rect.minX == 100 && changed.rect.maxY == mark.rect.maxY)
    #expect(outcome.touched == [1] && outcome.retargeted.isEmpty)
    #expect(outcome.report.notes.isEmpty)
  }

  // MARK: Moving onto a target

  @Test func aNoteTakesItsNewTargetAsItsAnchor() throws {
    let mark = Self.screenNote("Click Record", at: CGRect(x: 100, y: 500, width: 140, height: 44))
    let target = CGRect(x: 900, y: 300, width: 36, height: 24)
    let outcome = MarkEditor.apply(
      [MarkChange(.name("step"), text: "Now click Play", to: target)], to: [mark], screens: [Self.screen],
      primaryHeight: Self.primaryHeight)
    let changed = try #require(outcome.marks.first)
    guard case .screenNote(let note) = changed.kind else {
      Issue.record("not a note")
      return
    }
    #expect(note.anchor == target && note.text == "Now click Play" && note.line)
    #expect(outcome.retargeted == [1] && outcome.touched == [1])
  }

  @Test func eachKindMovesOntoItsTarget() throws {
    // Quartz (y down) to AppKit (y up) on a 1000-high main screen.
    let target = CGRect(x: 500, y: 100, width: 80, height: 40)
    let appKit = CGRect(x: 500, y: 860, width: 80, height: 40)
    let marks = [
      Self.box(at: CGRect(x: 10, y: 10, width: 30, height: 30)), MarkEditorTests.writing(3, "Hi", id: 9),
      MarkEditorTests.circle(4, id: 10),
    ]
    let outcome = MarkEditor.apply(
      [MarkChange(.id(8), to: target), MarkChange(.id(9), to: target), MarkChange(.id(10), to: target)], to: marks,
      screens: [Self.screen], primaryHeight: Self.primaryHeight)
    let box = try #require(outcome.marks.first { $0.serial == 2 })
    #expect(box.rect == appKit)
    let writing = try #require(outcome.marks.first { $0.serial == 3 })
    #expect(writing.rect.midX == appKit.midX && writing.rect.midY == appKit.midY)
    #expect(writing.rect.size == marks[1].rect.size)
    let circle = try #require(outcome.marks.first { $0.serial == 4 })
    #expect(circle.rect.midX == appKit.midX && circle.rect.midY == appKit.midY)
    #expect(circle.rect.size == marks[2].rect.size)
    #expect(Set(outcome.touched) == [2, 3, 4] && outcome.retargeted.isEmpty)
  }

  @Test func aDrawingAndItsLabelMoveTogether() throws {
    let circle = MarkEditorTests.circle(4, id: 10)
    let label = Mark(
      serial: 5, kind: .note(Note(text: "here", size: .medium, ink: .blue)),
      rect: CGRect(x: 60, y: -40, width: 80, height: 24), label: nil, sticky: true, tag: MarkTag(id: 10, name: nil),
      made: "circle")
    let outcome = MarkEditor.apply(
      [MarkChange(.id(10), to: CGRect(x: 500, y: 100, width: 80, height: 40))], to: [circle, label],
      screens: [Self.screen], primaryHeight: Self.primaryHeight)
    let moved = try #require(outcome.marks.first { $0.serial == 4 })
    let movedLabel = try #require(outcome.marks.first { $0.serial == 5 })
    // Under the drawing as before, not on top of the target.
    #expect(movedLabel.rect.minX - moved.rect.minX == label.rect.minX - circle.rect.minX)
    #expect(movedLabel.rect.minY - moved.rect.minY == label.rect.minY - circle.rect.minY)
    let bounds = moved.rect.union(movedLabel.rect)
    #expect(bounds.midX == 540 && bounds.midY == 880)
  }

  @Test func aNoteGivenATargetGetsALine() throws {
    let plain = Mark(
      serial: 1, kind: .screenNote(ScreenNote(text: "Plan", tone: .light)),
      rect: CGRect(x: 0, y: 0, width: 80, height: 40),
      label: nil, sticky: true, tag: MarkTag(id: 7, name: nil), made: "note")
    let outcome = MarkEditor.apply(
      [MarkChange(.id(7), to: CGRect(x: 500, y: 100, width: 80, height: 40))], to: [plain],
      primaryHeight: Self.primaryHeight)
    guard case .screenNote(let note) = try #require(outcome.marks.first).kind else {
      Issue.record("not a note")
      return
    }
    #expect(note.line && note.anchor != nil)
  }

  @Test func onlyMovesResizesAndRewritesShowTheFrame() {
    let box = Self.box(at: CGRect(x: 10, y: 10, width: 30, height: 30))
    let pinned = MarkEditor.apply([MarkChange(.id(8), sticky: false)], to: [box])
    #expect(pinned.touched == [2] && pinned.reshaped.isEmpty)
    let moved = MarkEditor.apply([MarkChange(.id(8), move: CGVector(dx: 5, dy: 0))], to: [box])
    #expect(moved.reshaped == [2])
    let relabelled = MarkEditor.apply([MarkChange(.id(8), text: "Play")], to: [box])
    #expect(relabelled.reshaped == [2])
  }

  @Test func writingMovedOffTheEdgeIsKeptOnScreen() throws {
    let wide = Mark(
      serial: 3, kind: .note(Note(text: "Hello there", size: .large, ink: .blue)),
      rect: CGRect(x: 100, y: 500, width: 200, height: 40), label: nil, sticky: true, tag: MarkTag(id: 9, name: nil),
      made: "writing")
    let outcome = MarkEditor.apply(
      [MarkChange(.id(9), to: CGRect(x: 1590, y: 500, width: 10, height: 10))], to: [wide], screens: [Self.screen],
      primaryHeight: Self.primaryHeight)
    #expect(Self.screen.contains(try #require(outcome.marks.first).rect))
  }

  // MARK: A mark that only moved slides

  @Test func aMoveIsASlideButARewriteIsNot() {
    let box = Self.box(at: CGRect(x: 10, y: 10, width: 30, height: 30))
    #expect(box.shift(to: box.offsetBy(dx: 40, dy: -5)) == CGVector(dx: 40, dy: -5))
    #expect(box.shift(to: box) == nil)
    var relabelled = box.offsetBy(dx: 40, dy: 0)
    relabelled.label = "Play"
    #expect(box.shift(to: relabelled) == nil)
    let circle = MarkEditorTests.circle(4, id: 10)
    #expect(circle.shift(to: circle.offsetBy(dx: 3, dy: 4)) == CGVector(dx: 3, dy: 4))
    var recoloured = circle.offsetBy(dx: 3, dy: 4)
    recoloured.kind = .sketch(Sketch(strokes: [[CGPoint(x: 3, y: 4), CGPoint(x: 203, y: 204)]], ink: .red))
    #expect(circle.shift(to: recoloured) == nil)
  }

  // MARK: Where a callout goes

  private let visible = CGRect(x: 8, y: 40, width: 1584, height: 900)
  private let home = CGPoint(x: 800, y: 120)
  private let size = CGSize(width: 200, height: 60)

  @Test func aCalloutStandsFurtherOffThanANote() {
    let anchor = CGRect(x: 400, y: 400, width: 36, height: 24)
    let callout = NotePlacer.place(
      size: size, anchor: anchor, line: true, home: home, visible: visible, keepOut: [], busy: nil)
    #expect(callout.besideAnchor)
    #expect(callout.frame.minX == anchor.maxX + NotePlacer.lineGap)
    let note = NotePlacer.place(size: size, anchor: anchor, home: home, visible: visible, keepOut: [], busy: nil)
    #expect(note.frame.minX == anchor.maxX + NotePlacer.gap)
  }

  @Test func aCalloutLooksForQuietSpaceWithinReach() {
    let anchor = CGRect(x: 700, y: 400, width: 36, height: 24)
    // Busy everywhere but a patch above and right of the anchor, within reach of it but off its sides.
    let quiet = CGRect(x: 784, y: 288, width: 240, height: 80)
    let map = ScreenNoteTests.map { !quiet.contains($0) }
    let spot = NotePlacer.place(
      size: size, anchor: anchor, line: true, home: home, visible: visible, keepOut: [], busy: map)
    #expect(spot.besideAnchor)
    #expect(map.busyShare(of: spot.frame) == 0)
    #expect(
      (NotePlacer.lineGap...NotePlacer.lineReach).contains(NotePlacer.distance(between: spot.frame, and: anchor)))
  }

  @Test func aCalloutWithNoRoomInReachGoesToEmptySpace() {
    let anchor = CGRect(x: 700, y: 400, width: 36, height: 24)
    // Busy within 400 pt of the anchor; free further off.
    let near = anchor.insetBy(dx: -400, dy: -400)
    let map = ScreenNoteTests.map { near.intersects($0) }
    let spot = NotePlacer.place(
      size: size, anchor: anchor, line: true, home: home, visible: visible, keepOut: [], busy: map)
    #expect(!spot.besideAnchor || map.busyShare(of: spot.frame) > 0)
    #expect(!spot.frame.intersects(anchor))
  }

  // MARK: The line

  @Test func theLineRunsFromTheNotesEdgeToJustShortOfTheTarget() throws {
    let note = CGRect(x: 0, y: 0, width: 100, height: 40)
    let target = CGRect(x: 200, y: 10, width: 20, height: 20)
    let path = try #require(CalloutLine.path(from: note, to: target))
    #expect(path.start == CGPoint(x: 100, y: 20))
    #expect(path.end == CGPoint(x: 200 - CalloutLine.short, y: 20))
    // It bends to one side, by 15% of its length.
    #expect(abs(path.control.x - 148) < 0.001)
    #expect(abs(abs(path.control.y - 20) - 0.15 * 96) < 0.001)
  }

  @Test func aLongLineBendsAtMost40() throws {
    let path = try #require(
      CalloutLine.path(
        from: CGRect(x: 0, y: 0, width: 10, height: 10), to: CGRect(x: 1000, y: 0, width: 10, height: 10)))
    #expect(abs(abs(path.control.y - path.start.y) - CalloutLine.maxBend) < 0.001)
  }

  @Test func noLineWhenTheNoteTouchesOrAlmostTouchesItsTarget() {
    let note = CGRect(x: 0, y: 0, width: 100, height: 40)
    #expect(CalloutLine.path(from: note, to: CGRect(x: 50, y: 10, width: 100, height: 20)) == nil)
    #expect(CalloutLine.path(from: note, to: CGRect(x: 110, y: 10, width: 20, height: 20)) == nil)
    #expect(CalloutLine.path(from: note, to: CGRect(x: 113, y: 10, width: 20, height: 20)) != nil)
  }

  @Test func aLineOnlyComesWithAnAnchor() {
    let tag = MarkTag(id: 1, name: nil)
    #expect(!NoteRequest("Plan", tag: tag, line: true).line)
    #expect(NoteRequest("Click", anchor: CGRect(x: 0, y: 0, width: 10, height: 10), tag: tag, line: true).line)
  }
}
