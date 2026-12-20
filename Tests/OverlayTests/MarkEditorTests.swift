import AppKit
import QuartzCore
import Testing

@testable import Overlay

/// Changing one part of a picture leaves the rest alone (plan 14).
@Suite struct MarkEditorTests {
  static func writing(_ serial: Int, _ text: String, id: Int, name: String? = nil, sticky: Bool = true) -> Mark {
    Mark(
      serial: serial, kind: .note(Note(text: text, size: .medium, ink: .blue)),
      rect: CGRect(x: 100, y: 500, width: 60, height: 24), label: nil, sticky: sticky,
      tag: MarkTag(id: id, name: name), made: "writing")
  }

  static func circle(_ serial: Int, id: Int, name: String? = nil, sticky: Bool = true) -> Mark {
    let sketch = Sketch(strokes: [[CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 200)]], ink: .blue)
    return Mark(
      serial: serial, kind: .sketch(sketch), rect: sketch.bounds, label: nil, sticky: sticky,
      tag: MarkTag(id: id, name: name), made: "circle")
  }

  /// A clock: its face, and two numerals with ids of their own.
  static let clock = [
    circle(1, id: 1, name: "clock"), writing(2, "12", id: 2, name: "clock"), writing(3, "3", id: 3, name: "clock"),
    writing(4, "Hello", id: 4, name: "hello"),
  ]

  static func note(_ mark: Mark) -> Note? {
    if case .note(let note) = mark.kind { note } else { nil }
  }

  @Test func onlyTheNamedMarkChanges() {
    let outcome = MarkEditor.apply([MarkChange(.id(2), text: "XII")], to: Self.clock)
    #expect(outcome.report.missing.isEmpty)
    #expect(Self.note(outcome.marks[1])?.text == "XII")
    // Everything else is exactly as it was.
    #expect(outcome.marks[0] == Self.clock[0])
    #expect(outcome.marks[2] == Self.clock[2])
    #expect(outcome.marks[3] == Self.clock[3])
  }

  @Test func newWordsKeepTheirCentre() {
    let before = Self.clock[1].rect
    let outcome = MarkEditor.apply([MarkChange(.id(2), text: "Twelve o'clock", size: .large)], to: Self.clock)
    let after = outcome.marks[1].rect
    #expect(abs(after.midX - before.midX) < 0.5)
    #expect(abs(after.midY - before.midY) < 0.5)
    #expect(after.width > before.width)
    #expect(Self.note(outcome.marks[1])?.size == .large)
  }

  @Test func longerWordsStayOnTheirScreen() {
    // The words sit just inside the screen's left edge; grown round their centre they would leave it.
    let screen = CGRect(x: 100, y: 0, width: 1000, height: 800)
    let outcome = MarkEditor.apply(
      [MarkChange(.id(2), text: "A much longer line of words")], to: Self.clock, screens: [screen])
    let after = outcome.marks[1].rect
    #expect(after.minX == screen.minX + NoteLayout.gap)
    #expect(screen.contains(after))
  }

  @Test func aNameReachesEveryPartOfThePictureAndNothingElse() {
    let outcome = MarkEditor.apply([MarkChange(.name("CLOCK"), ink: .red)], to: Self.clock)
    if case .sketch(let face) = outcome.marks[0].kind {
      #expect(face.ink == .red)
    } else {
      Issue.record("not a sketch")
    }
    #expect(Self.note(outcome.marks[1])?.ink == .red)
    #expect(Self.note(outcome.marks[2])?.ink == .red)
    #expect(Self.note(outcome.marks[3])?.ink == .blue)
  }

  @Test func movingShiftsStrokesAndFrameTogether() {
    let outcome = MarkEditor.apply([MarkChange(.id(1), move: CGVector(dx: 10, dy: 20))], to: Self.clock)
    // Quartz y goes down; AppKit's goes up.
    #expect(outcome.marks[0].rect == Self.clock[0].rect.offsetBy(dx: 10, dy: -20))
    if case .sketch(let face) = outcome.marks[0].kind {
      #expect(face.strokes[0][0] == CGPoint(x: 10, y: -20))
    }
  }

  @Test func removingTakesOnlyThatMark() {
    let outcome = MarkEditor.apply([MarkChange(.name("hello"), remove: true)], to: Self.clock)
    #expect(outcome.marks.map(\.serial) == [1, 2, 3])
    #expect(outcome.report.marks.map(\.id) == [1, 2, 3])
  }

  @Test func aMissingTargetChangesNothingAtAll() {
    let outcome = MarkEditor.apply(
      [MarkChange(.id(2), ink: .red), MarkChange(.name("sun"), ink: .yellow)], to: Self.clock)
    #expect(outcome.marks == Self.clock)
    #expect(outcome.report.missing == [.name("sun")])
    // The model still hears what is there.
    #expect(outcome.report.marks.map(\.id) == [1, 2, 3, 4])
  }

  @Test func aMarkRemovedEarlierInTheSameChangeIsSaid() {
    let outcome = MarkEditor.apply(
      [MarkChange(.id(4), remove: true), MarkChange(.id(4), ink: .red)], to: Self.clock)
    #expect(outcome.marks.count == 3)
    #expect(outcome.report.notes == ["m4 was removed earlier in this change"])
  }

  @Test func aLabelledHighlightTakesNewWords() {
    let box = Mark(
      serial: 9, kind: .box, rect: CGRect(x: 0, y: 0, width: 10, height: 10), label: "Here", sticky: false,
      tag: MarkTag(id: 9), made: "highlight")
    let outcome = MarkEditor.apply([MarkChange(.id(9), text: "There")], to: [box])
    #expect(outcome.marks.first?.label == "There")
    #expect(outcome.report.notes.isEmpty)
    #expect(outcome.report.marks.first?.text == "There")
  }

  @Test func whatCannotApplyIsSaid() {
    let box = Mark(
      serial: 9, kind: .box, rect: CGRect(x: 0, y: 0, width: 10, height: 10), label: nil, sticky: false,
      tag: MarkTag(id: 9), made: "highlight")
    let outcome = MarkEditor.apply(
      [MarkChange(.id(9), ink: .red), MarkChange(.id(1), text: "Noon")], to: Self.clock + [box])
    #expect(outcome.report.notes.count == 2)
    #expect(outcome.report.notes.contains { $0.contains("m9 keeps its colour") })
    #expect(outcome.report.notes.contains { $0.contains("m1 has no words") })
    #expect(outcome.marks[0] == Self.clock[0])
  }

  @Test func aHighlightCannotChangeSizeAndSaysWhatToDoInstead() {
    let box = Mark(
      serial: 9, kind: .box, rect: CGRect(x: 0, y: 0, width: 10, height: 10), label: "Play", sticky: true,
      tag: MarkTag(id: 9), made: "highlight")
    let outcome = MarkEditor.apply([MarkChange(.id(9), size: .large)], to: [box])
    #expect(outcome.marks == [box])
    #expect(outcome.report.notes.count == 1)
    #expect(outcome.report.notes.first?.contains("m9 has one size") == true)
    #expect(outcome.report.notes.first?.contains("put a note with the same id or rect") == true)
    #expect(outcome.reshaped.isEmpty)
  }

  @Test func newWordsForAHighlightStillLandWhenItsSizeCannot() {
    let box = Mark(
      serial: 9, kind: .box, rect: CGRect(x: 0, y: 0, width: 10, height: 10), label: "Play", sticky: true,
      tag: MarkTag(id: 9), made: "highlight")
    let outcome = MarkEditor.apply([MarkChange(.id(9), text: "Play here", size: .large)], to: [box])
    #expect(outcome.marks.first?.label == "Play here")
    #expect(outcome.report.notes.count == 1)
    #expect(outcome.report.notes.first?.contains("m9 has one size") == true)
  }

  @Test func aDrawingsLabelTakesTheSize() {
    // A circle and its written label share one id: the label grows, and nothing is refused.
    let marks = [Self.circle(1, id: 1), Self.writing(2, "here", id: 1)]
    let outcome = MarkEditor.apply([MarkChange(.id(1), size: .large)], to: marks)
    #expect(Self.note(outcome.marks[1])?.size == .large)
    #expect(outcome.report.notes.isEmpty)
  }

  @Test func changedMarksAreReportedSoTheirTimersRestart() {
    let outcome = MarkEditor.apply(
      [MarkChange(.id(4), sticky: false), MarkChange(.id(2), sticky: true)], to: Self.clock)
    // m2 was already sticky: nothing about it changed.
    #expect(outcome.touched == [4])
    #expect(outcome.marks[3].sticky == false)
  }

  @Test func theListHasOneLinePerIdInOrder() {
    let label = Mark(
      serial: 5, kind: .note(Note(text: "Noon", size: .small, ink: .blue)),
      rect: CGRect(x: 0, y: 0, width: 10, height: 10), label: nil, sticky: false, tag: MarkTag(id: 1, name: "clock"))
    let list = MarkEditor.list(Self.clock + [label])
    #expect(list.map(\.id) == [1, 2, 3, 4])
    #expect(list[0].made == "circle")
    #expect(list[0].text == "Noon")
    // One part fades, so the picture isn't pinned as a whole.
    #expect(list[0].sticky == false)
    #expect(list[1] == MarkSummary(id: 2, name: "clock", made: "writing", text: "12", ink: .blue, sticky: true))
  }
}

@MainActor
@Suite struct MarksViewSwapTests {
  @Test func aChangedMarkGetsANewLayerAndTheOthersKeepTheirs() {
    let view = MarksView(frame: CGRect(x: 0, y: 0, width: 800, height: 800))
    view.wantsLayer = true
    view.show(MarkEditorTests.clock, animated: false)
    let face = view.drawn(1)
    let twelve = view.drawn(2)
    let hello = view.drawn(4)
    #expect(face != nil && twelve != nil)

    let changed = MarkEditor.apply([MarkChange(.id(2), ink: .red)], to: MarkEditorTests.clock).marks
    view.show(changed, animated: false)
    #expect(view.drawn(1) === face)
    #expect(view.drawn(2) !== twelve)
    #expect(view.drawn(4) === hello)
  }

  @Test func pinningAloneDoesNotRedraw() {
    let view = MarksView(frame: CGRect(x: 0, y: 0, width: 800, height: 800))
    view.wantsLayer = true
    view.show(MarkEditorTests.clock, animated: false)
    let hello = view.drawn(4)
    let pinned = MarkEditor.apply([MarkChange(.id(4), sticky: false)], to: MarkEditorTests.clock).marks
    view.show(pinned, animated: false)
    #expect(view.drawn(4) === hello)
  }
}
