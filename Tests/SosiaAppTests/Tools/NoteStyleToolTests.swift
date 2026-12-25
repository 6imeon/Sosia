import Brain
import CoreGraphics
import Overlay
import Testing

@testable import SosiaApp

/// Colours, fonts and sizes the owner asks for, through the tools (plan 27).
@MainActor
@Suite struct NoteStyleToolTests {
  @Test func aNoteTakesAnyColourFontAndSize() async throws {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call(
      "note",
      [
        "text": "Tip", "color": "#ffd60a", "text_color": "Purple", "font": "georgia", "bold": true,
        "italic": true, "size": 40,
      ])
    #expect(result.firstText?.hasPrefix("ok: m1") == true)
    let request = try #require(rig.shown.notes.withLock { $0.first })
    #expect(request.fill?.rawValue == "#FFD60A")
    #expect(request.ink == .purple)
    #expect(request.style == MarkTextStyle(font: "Georgia", bold: true, italic: true, points: 40))
    #expect(request.size == .medium)
  }

  @Test func aNoteLeftAloneIsAuto() async throws {
    let rig = HostRig(answer: .confirmed)
    _ = await rig.call("note", ["text": "Tip", "color": "auto", "font": "default"])
    let request = try #require(rig.shown.notes.withLock { $0.first })
    #expect(request.fill == nil && request.ink == nil && request.style.isDefault)
  }

  @Test func sizesAreWordsOrPoints() async throws {
    let rig = HostRig(answer: .confirmed)
    _ = await rig.call("note", ["text": "A", "size": "40pt"])
    _ = await rig.call("note", ["text": "B", "size": "Large"])
    _ = await rig.call("note", ["text": "C", "size": "72"])
    let requests = rig.shown.notes.withLock { $0 }
    #expect(requests.map(\.style.points) == [40, nil, 72])
    #expect(requests[1].size == .large)
    let tiny = await rig.call("note", ["text": "D", "size": 3])
    #expect(tiny.firstText?.contains("at least 6 points") == true)
    let odd = await rig.call("note", ["text": "E", "size": "huge"])
    #expect(odd.firstText?.contains("bad_args: size") == true)
    // Spaces are fine; a size that isn't a number is refused; a size past any screen is taken as 10,000.
    _ = await rig.call("note", ["text": "F", "size": " large "])
    _ = await rig.call("note", ["text": "G", "size": "12 pt"])
    _ = await rig.call("note", ["text": "H", "size": 1e9])
    let more = rig.shown.notes.withLock { $0 }.suffix(3)
    #expect(more.map(\.size) == [.large, .medium, .medium])
    #expect(more.map(\.style.points) == [nil, 12, FontChoice.largest])
    for endless in ["inf", "Infinity", "1e999", "nan"] {
      let refused = await rig.call("note", ["text": "I", "size": .string(endless)])
      #expect(refused.firstText == "bad_args: size is a number of points", "\(endless)")
    }
  }

  @Test func aFontThatIsNotInstalledNamesOnesLikeIt() async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("note", ["text": "Tip", "font": "Helvetica Nonexistent"])
    let words = result.firstText ?? ""
    #expect(words.hasPrefix("not_installed: no font called Helvetica Nonexistent"))
    #expect(words.contains("Helvetica"))
    #expect(rig.shown.notes.withLock { $0 }.isEmpty)
  }

  @Test func aColourIsANameOrAHex() async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("note", ["text": "Tip", "color": "teal"])
    #expect(result.firstText?.contains("or a hex such as") == true)
    // Words have no "auto".
    let words = await rig.call("note", ["text": "Tip", "text_color": "auto"])
    #expect(words.firstText?.hasPrefix("bad_args: text_color") == true)
  }

  @Test func theResultSaysWhenANoteWasShrunkOrIsHardToRead() async {
    let rig = HostRig(answer: .confirmed)
    rig.shown.fit.withLock { $0 = (31, 1.4) }
    let result = await rig.call("note", ["text": "Tip", "size": 400, "color": "white", "text_color": "white"])
    let words = result.firstText ?? ""
    #expect(words.contains("made smaller to fit the screen (31 pt)"))
    #expect(words.contains("its words are hard to read on its card (contrast 1.4:1)"))
  }

  /// Chalkduster, which every Mac has, has no bold or italic: the result says so, and the note still shows.
  @Test func aFontWithoutItalicSaysSo() async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("note", ["text": "Tip", "font": "chalkduster", "italic": true])
    #expect(result.firstText?.hasSuffix("; no italic in Chalkduster") == true)
    #expect(ToolArgs.missingTraits(MarkTextStyle(font: "Georgia", bold: true, italic: true)) == nil)
    #expect(ToolArgs.missingTraits(MarkTextStyle(font: FontChoice.ownFont, italic: true)) == nil)
    #expect(rig.shown.notes.withLock { $0.count } == 1)
  }

  @Test func writingTakesAnyColourAndFont() async throws {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call(
      "write", ["text": "42", "x": 10, "y": 10, "color": "#00ff00", "font": "Georgia", "size": 48])
    #expect(result.firstText?.hasPrefix("ok: m1") == true)
    let writing = try #require(rig.shown.writings.withLock { $0.first })
    #expect(writing.ink.rawValue == "#00FF00")
    #expect(writing.style == MarkTextStyle(font: "Georgia", points: 48))
  }

  @Test func writingMadeSmallerSaysSo() async {
    let rig = HostRig(answer: .confirmed)
    rig.shown.fit.withLock { $0 = (40, 21) }
    let result = await rig.call("write", ["text": "Big", "x": 10, "y": 10, "size": 900])
    #expect(result.firstText?.hasSuffix("written for 15 s; made smaller to fit the screen (40 pt)") == true)
  }

  @Test func drawingTakesAnyColour() async {
    let rig = HostRig(answer: .confirmed)
    _ = await rig.call("draw", ["shape": "circle", "rect": [10, 10, 50, 50], "color": "#FF8800"])
    #expect(rig.shown.drawings.withLock { $0.first?.ink.rawValue } == "#FF8800")
  }

  @Test func changesCarryColourFontAndSize() async throws {
    let rig = HostRig(answer: .confirmed)
    _ = await rig.call(
      "change_marks",
      [
        "changes": [
          ["id": "m1", "color": "#87ceeb", "text_color": "black", "font": "Georgia", "bold": true, "size": 40],
          ["id": "m2", "color": "auto", "font": "default", "size": "medium"],
        ]
      ])
    let changes = try #require(rig.shown.changes.withLock { $0.first })
    #expect(
      changes[0]
        == MarkChange(
          .id(1), ink: Ink(rawValue: "#87CEEB"), textInk: .black,
          style: MarkTextStyle(font: "Georgia", bold: true, points: 40)))
    #expect(
      changes[1]
        == MarkChange(.id(2), autoColour: true, size: .medium, style: MarkTextStyle(font: FontChoice.ownFont)))
  }

  @Test func aChangeMustSaySomething() async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("change_marks", ["changes": [["id": "m1"]]])
    #expect(result.firstText?.contains("font, bold, italic") == true)
  }

  @Test func theSchemasOfferTheNewArguments() {
    for tool in ["note", "write"] {
      for key in ["font", "bold", "italic", "size"] {
        #expect(ToolSchemas.argumentNames[tool]?.contains(key) == true, "\(tool) \(key)")
      }
    }
    #expect(ToolSchemas.argumentNames["note"]?.contains("text_color") == true)
    #expect(ToolSchemas.argumentNames["note"]?.contains("color") == true)
  }

  @Test func theTurnsNoteNamesANotesOwnStyle() {
    let notes = NotesShown()
    notes.set([ShownNote(id: 3, name: nil, text: "Tip", frame: .zero, style: "card yellow, Georgia bold")])
    #expect(notes.turnLine()?.contains("(card yellow, Georgia bold)") == true)
  }
}
