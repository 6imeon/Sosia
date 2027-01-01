import AXKit
import Brain
import CoreGraphics
import Overlay
import Testing

@testable import SosiaApp

/// The `note` tool, `doing`, and the notes in each turn's note (plan 24).
@MainActor
@Suite struct NoteToolTests {
  @Test func everyToolTakesDoing() {
    for spec in ToolSchemas.all(for: .long) {
      #expect(spec.inputSchema["properties"]?["doing"] == ToolSchemas.doing, "\(spec.name)")
    }
    for spec in ToolSchemas.all {
      #expect(spec.inputSchema["properties"]?["doing"]?["type"] == "string", "\(spec.name)")
      #expect(ToolSchemas.argumentNames[spec.name]?.contains("doing") == true, "\(spec.name)")
    }
  }

  @Test func doingNamesTheStepThatChangesNoApp() {
    let host = HostRig(answer: .confirmed).host
    let call = { (arguments: JSONValue) in ToolCall(id: "1", name: "highlight", arguments: arguments) }
    #expect(host.summary(for: call(["id": "e1", "doing": " Finding the gap "])) == "Finding the gap")
    #expect(host.summary(for: call(["id": "e1"])) == "Showing you")
    #expect(host.summary(for: call(["id": "e1", "doing": ""])) == "Showing you")
    let long = String(repeating: "x", count: 60)
    #expect(host.summary(for: call(["id": "e1", "doing": .string(long)])).count == ToolSchemas.doingLimit)
  }

  /// A step that acts is named for what it does, whatever the model says it is doing.
  @Test func aStepThatActsKeepsItsOwnName() {
    let host = HostRig(answer: .confirmed).host
    let call = ToolCall(id: "1", name: "key", arguments: ["keys": "space", "doing": "Checking the draft"])
    #expect(host.summary(for: call) == "Pressing space")
  }

  @Test func aNoteWithNoAnchorGoesInEmptySpaceAndStays() async throws {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("note", ["text": " Practical play plan\n- keep it flat ", "name": "plan"])
    #expect(result.firstText == "ok: m1 (plan), a note in empty space at [0,0,100,40], until removed")
    let request = try #require(rig.shown.notes.withLock { $0.first })
    #expect(request.text == "Practical play plan\n- keep it flat")
    #expect(request.anchor == nil && request.sticky)
    #expect(request.tag == MarkTag(id: 1, name: "plan"))
  }

  @Test func aNoteWithARectIsACalloutWithALine() async throws {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("note", ["text": "Yes", "rect": [10, 10, 100, 50], "sticky": false])
    #expect(result.firstText == "ok: m1, a callout with a line to what it is about at [0,0,100,40], for a while")
    let request = try #require(rig.shown.notes.withLock { $0.first })
    #expect(request.anchor != nil && !request.sticky && request.line && request.size == .medium)
  }

  /// "A note pointing at" can reach for point: with words it is a callout, so it can be moved and resized later.
  @Test func aPointWithWordsIsASmallCalloutWithAnID() async throws {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("point", ["x": 40, "y": 60, "label": " Settings ", "name": "tip"])
    #expect(result.firstText == "ok: m1 (tip), a callout with a line to what it is about at [0,0,100,40], for a while")
    #expect(rig.shown.points.withLock { $0 }.isEmpty)
    let request = try #require(rig.shown.notes.withLock { $0.first })
    #expect(request.text == "Settings")
    #expect(request.line && !request.sticky && request.size == .small)
    let anchor = try #require(request.anchor)
    #expect(anchor.size == CGSize(width: SosiaToolHost.pointSpot, height: SosiaToolHost.pointSpot))
    #expect(request.tag == MarkTag(id: 1, name: "tip"))
  }

  @Test func aPointWithNoWordsIsStillTheDot() async {
    let rig = HostRig(answer: .confirmed)
    #expect(await rig.call("point", ["x": 40, "y": 60]).firstText == "ok: pointing")
    #expect(await rig.call("point", ["x": 40, "y": 60, "label": "  "]).firstText == "ok: pointing")
    #expect(rig.shown.points.withLock { $0 } == [nil, nil])
    #expect(rig.shown.notes.withLock { $0 }.isEmpty)
  }

  @Test func aNoteCanGoWithoutALineAndInAnotherSize() async throws {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call(
      "note", ["text": "Yes", "rect": [10, 10, 100, 50], "line": false, "size": "small"])
    #expect(result.firstText == "ok: m1, a note beside what it is about at [0,0,100,40], until removed")
    let request = try #require(rig.shown.notes.withLock { $0.first })
    #expect(!request.line && request.size == .small)
  }

  @Test func aCalloutWithNoRoomNearSaysSo() async {
    let rig = HostRig(answer: .confirmed)
    rig.shown.roomNear.withLock { $0 = false }
    #expect(
      await rig.call("note", ["text": "Yes", "rect": [10, 10, 100, 50]]).firstText
        == "ok: m1, a callout in empty space with a long line to what it is about; there was no room near it at [0,0,100,40], until removed"
    )
    #expect(
      await rig.call("note", ["text": "Yes", "rect": [10, 10, 100, 50], "line": false]).firstText
        == "ok: m2, a note in empty space; there was no room beside it at [0,0,100,40], until removed")
  }

  @Test func aNoteInEmptySpaceHasNoLine() async throws {
    let rig = HostRig(answer: .confirmed)
    _ = await rig.call("note", ["text": "Plan", "line": true])
    #expect(rig.shown.notes.withLock { $0.first }?.line == false)
    #expect(await rig.call("note", ["text": "Plan", "size": "huge"]).firstText?.hasPrefix("bad_args") == true)
  }

  @Test func aNoteNeedsWordsAndOneAnchor() async {
    let rig = HostRig(answer: .confirmed)
    #expect(await rig.call("note", ["text": "  "]).firstText?.hasPrefix("bad_args") == true)
    #expect(
      await rig.call("note", ["text": "Hi", "id": "e1", "rect": [0, 0, 10, 10]]).firstText?.hasPrefix("bad_args")
        == true)
    #expect(rig.shown.notes.withLock { $0.isEmpty })
    // Longer than a note holds: cut, as `write` is.
    _ = await rig.call("note", ["text": .string(String(repeating: "x", count: 601))])
    #expect(rig.shown.notes.withLock { $0.first?.text.count } == 600)
  }

  @Test func noNoteAfterStop() async {
    let rig = HostRig(answer: .confirmed)
    rig.host.halt()
    #expect(await rig.call("note", ["text": "Hi"]).firstText?.hasPrefix("stopped") == true)
    #expect(rig.shown.notes.withLock { $0.isEmpty })
  }

  @Test func theTurnsNoteListsNotesAndTheOnesClosed() {
    let notes = NotesShown()
    #expect(notes.turnLine() == nil)
    notes.set([
      ShownNote(id: 7, name: "plan", text: "Practical play plan\n- keep the stack flat and low", frame: .zero),
      ShownNote(id: 9, name: nil, text: "Sources", frame: .zero),
    ])
    notes.closed(5)
    #expect(
      notes.turnLine()
        == "Notes on screen: m7 (plan) “Practical play plan - keep the stack fl…”, m9 “Sources”. The user closed m5. "
        + "Remove notes the new request makes stale with change_marks; keep the ones still useful.")
    // The closed one is told once.
    #expect(notes.turnLine()?.contains("closed") == false)
    notes.set([])
    notes.closed(9)
    #expect(notes.turnLine() == "The user closed m9.")
    #expect(notes.turnLine() == nil)
  }

  @Test func theHostsTurnNoteCarriesTheNotes() async {
    let notes = NotesShown()
    notes.set([ShownNote(id: 3, name: nil, text: "Hi", frame: CGRect(x: 10, y: 20, width: 100, height: 40))])
    let rig = HostRig(answer: .confirmed, notes: notes)
    #expect(await rig.host.newTurn()?.hasPrefix("Notes on screen: m3 “Hi” at [10,20,100,40].") == true)
  }

  /// Screenshots never show the overlay, so Sosia is told where each note is: in model space, on its display.
  @Test func aNotesPlaceIsInModelSpaceOnItsDisplay() {
    let small = DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900))
    #expect(NotesShown.place(CGRect(x: 10.4, y: 20.6, width: 100, height: 40), on: [small]) == "at [10,21,100,40]")
    // A display over 1,568 points wide is scaled down, and with two displays the number is given.
    let big = DisplayInfo(number: 2, id: 2, frame: CGRect(x: 1440, y: 0, width: 3136, height: 1764))
    #expect(
      NotesShown.place(CGRect(x: 1540, y: 200, width: 200, height: 80), on: [small, big])
        == "at [50,100,100,40] on display 2")
    #expect(NotesShown.place(CGRect(x: 10, y: 20, width: 100, height: 40), on: []) == nil)
  }
}
