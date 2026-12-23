import AppKit
import Testing

@testable import Overlay

/// Any colour, any installed font, any size that fits (plan 27; docs/research/note-styles.md).
@Suite struct NoteStyleTests {
  // MARK: - Colours

  @Test func inkTakesNamesInAnyCaseAndAnyHex() throws {
    #expect(Ink(rawValue: "Yellow") == .yellow)
    #expect(Ink(rawValue: " purple ") == .purple)
    let hex = try #require(Ink(rawValue: "#ffd60a"))
    #expect(hex.rawValue == "#FFD60A")
    #expect(hex.fixed == RGBA(0xFFD60A))
    #expect(Ink(rawValue: "#abc")?.rawValue == "#AABBCC")
    #expect(Ink(rawValue: "#FF0000") == Ink(rawValue: "#ff0000"))
    let clear = try #require(Ink(rawValue: "#11223380"))
    #expect(clear.rawValue == "#11223380")
    #expect(abs((clear.fixed?.alpha ?? 0) - 128.0 / 255) < 0.001)
    // An opaque eight-digit hex is the six-digit one.
    #expect(Ink(rawValue: "#112233FF")?.rawValue == "#112233")
    for bad in ["teal", "#12345", "#GGGGGG", "", "#", "#+FFFFF", "#-12345"] {
      #expect(Ink(rawValue: bad) == nil, "\(bad)")
    }
    // Blue alone follows the theme.
    #expect(Ink.blue.fixed == nil)
  }

  @Test func contrastMatchesWCAG() {
    let (white, black) = (RGBA(0xFFFFFF), RGBA(0x000000))
    #expect(abs(white.contrast(with: black) - 21) < 0.01)
    #expect(abs(white.contrast(with: white) - 1) < 0.001)
    // #777777 on white is WCAG's well-known 4.48:1.
    #expect(abs(RGBA(0x777777).contrast(with: white) - 4.48) < 0.01)
    #expect(NoteLook.ratio(4.478) == "4.5:1")
  }

  @Test func seeThroughColoursSitOnTheirBase() {
    let half = RGBA(0xFF0000, alpha: 0.5).over(RGBA(0xFFFFFF))
    #expect(half.alpha == 1)
    #expect(abs(half.red - 1) < 0.001 && abs(half.green - 0.5) < 0.001 && abs(half.blue - 0.5) < 0.001)
  }

  /// The words take whichever of Sosia's dark and light reads better on the card the owner chose.
  @Test func wordsAreReadableOnAnyCard() throws {
    let (dark, light) = (Tokens.ScreenNote.lightInk, Tokens.ScreenNote.darkInk)
    for (name, words) in [("yellow", dark), ("white", dark), ("black", light), ("#003366", light)] {
      let note = ScreenNote(text: "Hi", tone: .light, fill: Ink(rawValue: name))
      let look = note.look(auto: .dark)
      #expect(look.ink == words, "\(name)")
      #expect(look.contrast >= 4.5, "\(name)")
    }
    // Purple is in the middle: dark words read better on it (research §3.2).
    let purple = ScreenNote(text: "Hi", fill: .purple).look(auto: .light)
    #expect(purple.ink == dark)
    #expect(purple.contrast >= NoteLook.lowContrast)
  }

  @Test func theCardDecidesTheTone() {
    #expect(ScreenNote(text: "Hi", fill: .yellow).look(auto: .dark).tone == .light)
    #expect(ScreenNote(text: "Hi", fill: .black).look(auto: .light).tone == .dark)
    // With no card of its own, the screen decides.
    let auto = ScreenNote(text: "Hi").look(auto: .dark)
    #expect(auto.tone == .dark && auto.fill == Tokens.ScreenNote.darkFill && auto.ink == Tokens.ScreenNote.darkInk)
  }

  @Test func theOwnersWordColourIsKeptEvenWhenHardToRead() {
    let look = ScreenNote(text: "Hi", fill: .white, ink: .white).look(auto: .light)
    #expect(look.ink == RGBA(0xFFFFFF))
    #expect(look.contrast < NoteLook.lowContrast)
    #expect(NotePlaced(frame: .zero, besideAnchor: false, contrast: look.contrast).hardToRead == "1.0:1")
    #expect(NotePlaced(frame: .zero, besideAnchor: false).hardToRead == nil)
  }

  /// Words almost see-through are as hard to read as they look, not as their colour would be.
  @Test func seeThroughWordsAreJudgedAsTheyLook() {
    let look = ScreenNote(text: "Hi", fill: .black, ink: Ink(rawValue: "#FFFFFF10")).look(auto: .light)
    #expect(look.ink.alpha == 1)
    #expect(look.contrast < NoteLook.lowContrast)
  }

  @Test func aSeeThroughCardIsDrawnOpaque() {
    let look = ScreenNote(text: "Hi", fill: Ink(rawValue: "#FF000080")).look(auto: .light)
    #expect(look.fill.alpha == 1)
  }

  // MARK: - Fonts

  @Test func fontsAreFoundByAnyNameInAnyCase() {
    #expect(FontChoice.installed("georgia") == "Georgia")
    #expect(FontChoice.installed(" HELVETICA ") == "Helvetica")
    #expect(FontChoice.installed("Serif") == "serif")
    #expect(FontChoice.installed("mono") == "mono")
    #expect(FontChoice.installed("Helvetica-Bold") == "Helvetica-Bold")
    #expect(FontChoice.installed("No Such Font Anywhere") == nil)
    #expect(FontChoice.installed("  ") == nil)
  }

  @Test func aMissingFontNamesOnesLikeIt() {
    let alike = FontChoice.alike("Helvetica Nonexistent")
    #expect(alike.contains("Helvetica"))
    #expect(alike.count <= 5)
    #expect(FontChoice.alike("Qqqzzz").isEmpty)
  }

  @Test func fontsTakeBoldAndItalic() {
    let font = FontChoice.font(MarkTextStyle(font: "Georgia", bold: true, italic: true), size: 20, weight: .medium)
    #expect(font.familyName == "Georgia")
    #expect(font.pointSize == 20)
    #expect(font.fontDescriptor.symbolicTraits.contains(.bold))
    #expect(font.fontDescriptor.symbolicTraits.contains(.italic))
    #expect(FontChoice.has(.italic, in: "Georgia"))
    #expect(FontChoice.has(.bold, in: "serif"))
    #expect(!FontChoice.has(.bold, in: "No Such Font Anywhere"))
  }

  @Test func systemDesignsAndTheDefault() {
    let serif = FontChoice.font(MarkTextStyle(font: "serif"), size: 15, weight: .regular)
    #expect(serif.fontDescriptor.fontAttributes[.family] != nil || serif.familyName != nil)
    #expect(serif.familyName != NSFont.systemFont(ofSize: 15).familyName)
    let plain = FontChoice.font(MarkTextStyle(), size: 15, weight: .medium)
    #expect(plain.familyName == NSFont.systemFont(ofSize: 15).familyName)
    #expect(
      FontChoice.font(MarkTextStyle(bold: true), size: 15, weight: .medium).fontDescriptor.symbolicTraits.contains(
        .bold))
  }

  // MARK: - Styles

  @Test func stylesMergeAndSummarise() {
    let mine = MarkTextStyle(font: "Georgia", bold: true, points: 40)
    #expect(mine.summary == "Georgia bold, 40 pt")
    #expect(MarkTextStyle().summary == nil && MarkTextStyle().isDefault)
    let italic = mine.merged(with: MarkTextStyle(italic: true))
    #expect(italic == MarkTextStyle(font: "Georgia", bold: true, italic: true, points: 40))
    // "default" puts the mark's own font back; the rest stays.
    let own = mine.merged(with: MarkTextStyle(font: FontChoice.ownFont))
    #expect(own.font == nil && own.bold == true && own.points == 40)
    #expect(MarkTextStyle(bold: false).summary == nil)
  }

  // MARK: - Sizes

  @Test func aSizeInPointsSetsTheFont() {
    let note = ScreenNote(text: "Hi", style: MarkTextStyle(points: 40))
    #expect(note.points == 40)
    #expect(NoteMetrics.font(of: note).pointSize == 40)
    #expect(ScreenNote(text: "Hi", size: .large).points == NoteMetrics.fontSize(.large))
  }

  @Test func aNoteTooBigForTheScreenStepsDown() {
    let screen = CGSize(width: 800, height: 400)
    let long = String(repeating: "Many words in a long note. ", count: 12)
    let big = ScreenNote(text: long, style: MarkTextStyle(points: 200))
    let fitted = NoteMetrics.fitted(big, in: screen)
    #expect(fitted.points < 200 && fitted.points >= FontChoice.smallest)
    let room = NoteMetrics.textRoom(screen)
    let size = NoteMetrics.size(of: fitted, within: room)
    #expect(size.height <= screen.height - 48)
    #expect(size.width <= screen.width - 48)
    // One that fits is left alone.
    let small = ScreenNote(text: "Hi", style: MarkTextStyle(points: 40))
    #expect(NoteMetrics.fitted(small, in: screen) == small)
  }

  /// Fitting starts again from the owner's size: the owner's size stays, and shorter words grow back.
  @Test func aShrunkNoteKeepsTheOwnersSizeAndGrowsBack() {
    let screen = CGSize(width: 800, height: 400)
    var note = ScreenNote(
      text: String(repeating: "Many words in a long note. ", count: 12), style: MarkTextStyle(points: 120))
    note = NoteMetrics.fitted(note, in: screen)
    #expect(note.shrunk != nil)
    let small = note.points
    #expect(note.style.points == 120)
    note.text = "Hi"
    note = NoteMetrics.fitted(note, in: screen)
    #expect(note.points > small)
    // The size can't start past the screen's height, so even 10,000 pt takes few steps.
    let huge = NoteMetrics.fitted(ScreenNote(text: "Hi", style: MarkTextStyle(points: 10_000)), in: screen)
    #expect(huge.points <= screen.height)
  }

  @Test func writingTooBigForTheScreenStepsDown() {
    let room = CGSize(width: 800, height: 400)
    let long = Note(
      text: String(repeating: "Lots of words ", count: 30), size: .medium, ink: .blue, style: MarkTextStyle(points: 300)
    )
    let fitted = NoteLayout.fitted(long, in: room)
    #expect(fitted.points < 300 && fitted.points >= FontChoice.smallest)
    #expect(NoteLayout.size(of: fitted, within: room.width).height <= room.height)
    #expect(fitted.style.points == 300)
    let short = Note(text: "7", size: .large, ink: .blue)
    #expect(NoteLayout.fitted(short, in: room).shrunk == nil)
  }

  /// The size words wrap as they always have; only a size in points grows the wrap.
  @Test func sizeWordsWrapAsBefore() {
    let text = String(repeating: "words ", count: 60)
    let large = NoteLayout.size(of: Note(text: text, size: .large, ink: .blue))
    #expect(large.width <= NoteLayout.maxWidth + 2)
    let points = NoteLayout.size(of: Note(text: text, size: .medium, ink: .blue, style: MarkTextStyle(points: 40)))
    #expect(points.width > NoteLayout.maxWidth + 2)
  }

  @Test func bigWordsWrapWithinTheScreen() {
    let note = ScreenNote(text: "A fairly long line of words that would run off", style: MarkTextStyle(points: 120))
    let room = NoteMetrics.textRoom(CGSize(width: 1000, height: 800))
    #expect(NoteMetrics.size(of: note, within: room).width <= 1000 - 48)
  }

  // MARK: - Changing a note's look

  static func screenNote(fill: Ink? = nil, style: MarkTextStyle = MarkTextStyle()) -> Mark {
    Mark(
      serial: 1, kind: .screenNote(ScreenNote(text: "Tip", tone: .light, fill: fill, style: style)),
      rect: CGRect(x: 100, y: 500, width: 120, height: 40), label: nil, sticky: true, tag: MarkTag(id: 1),
      made: "note")
  }

  static func look(_ mark: Mark) -> ScreenNote? {
    if case .screenNote(let note) = mark.kind { note } else { nil }
  }

  @Test func aNoteKeepsItsLookWhenMovedOrRewritten() throws {
    let styled = Self.screenNote(fill: .yellow, style: MarkTextStyle(font: "Georgia", bold: true))
    let moved = MarkEditor.apply([MarkChange(.id(1), move: CGVector(dx: 30, dy: 0))], to: [styled])
    let rewritten = MarkEditor.apply([MarkChange(.id(1), text: "New words")], to: moved.marks)
    let note = try #require(Self.look(rewritten.marks[0]))
    #expect(note.text == "New words")
    #expect(note.fill == .yellow)
    #expect(note.style == MarkTextStyle(font: "Georgia", bold: true))
  }

  @Test func aMoveOffTheLimitedScreenChangesNothing() {
    let screen = CGRect(x: 0, y: 0, width: 400, height: 1000)
    let off = MarkEditor.apply(
      [MarkChange(.id(1), move: CGVector(dx: 500, dy: 0))], to: [Self.screenNote()], keepTo: screen)
    #expect(off.marks == [Self.screenNote()])
    #expect(off.report.outside == [.id(1)])
    let within = MarkEditor.apply(
      [MarkChange(.id(1), move: CGVector(dx: 50, dy: 0))], to: [Self.screenNote()], keepTo: screen)
    #expect(within.marks[0].rect.minX == 150)
    #expect(within.report.outside.isEmpty)
  }

  @Test func aNoteTakesCardWordsAndFont() throws {
    let change = MarkChange(
      .id(1), ink: Ink(rawValue: "#87CEEB"), textInk: .black, style: MarkTextStyle(font: "Georgia", italic: true))
    let outcome = MarkEditor.apply([change], to: [Self.screenNote()])
    let note = try #require(Self.look(outcome.marks[0]))
    #expect(note.fill?.rawValue == "#87CEEB" && note.ink == .black)
    #expect(note.style.font == "Georgia" && note.style.italic == true)
    #expect(outcome.report.notes.isEmpty)
    #expect(outcome.report.marks.first?.style == "card #87CEEB, words black, Georgia italic")
  }

  @Test func autoGivesANoteItsOwnLookBack() throws {
    let styled = Self.screenNote(fill: .purple)
    let outcome = MarkEditor.apply([MarkChange(.id(1), autoColour: true)], to: [styled])
    let note = try #require(Self.look(outcome.marks[0]))
    #expect(note.fill == nil && note.ink == nil)
    #expect(outcome.report.marks.first?.style == nil)
  }

  @Test func aSizeWordClearsPointsAndOwnFontClearsTheFont() throws {
    let styled = Self.screenNote(style: MarkTextStyle(font: "Georgia", points: 40))
    let outcome = MarkEditor.apply(
      [MarkChange(.id(1), size: .medium, style: MarkTextStyle(font: FontChoice.ownFont))], to: [styled])
    let note = try #require(Self.look(outcome.marks[0]))
    #expect(note.style.isDefault)
    #expect(note.size == .medium)
  }

  @Test func wordsHardToReadAreReported() {
    let outcome = MarkEditor.apply([MarkChange(.id(1), ink: .white, textInk: .white)], to: [Self.screenNote()])
    #expect(outcome.report.notes.contains { $0.contains("hard to read") && $0.contains("1.0:1") })
  }

  @Test func aNoteTooBigIsMadeSmallerAndSaysSo() throws {
    let screen = CGRect(x: 0, y: 0, width: 600, height: 600)
    let outcome = MarkEditor.apply(
      [MarkChange(.id(1), text: String(repeating: "Words ", count: 40), style: MarkTextStyle(points: 300))],
      to: [Self.screenNote()], screens: [screen])
    let note = try #require(Self.look(outcome.marks[0]))
    #expect(note.points < 300)
    #expect(outcome.report.notes.contains { $0.contains("made smaller to fit the screen") })
  }

  /// A resized note fits the screen's visible room, not the whole screen behind the menu bar and Dock.
  @Test func aResizedNoteFitsTheVisibleScreen() throws {
    let screen = CGRect(x: 0, y: 0, width: 600, height: 600)
    let visible = CGRect(x: 0, y: 80, width: 600, height: 300)
    let change = MarkChange(.id(1), text: String(repeating: "Words ", count: 30), style: MarkTextStyle(points: 40))
    let whole = MarkEditor.apply([change], to: [Self.screenNote()], screens: [screen])
    let inside = MarkEditor.apply([change], to: [Self.screenNote()], screens: [screen], visible: [visible])
    let wholeNote = try #require(Self.look(whole.marks[0]))
    let insideNote = try #require(Self.look(inside.marks[0]))
    #expect(insideNote.points < wholeNote.points)
    #expect(inside.marks[0].rect.height <= visible.height)
  }

  @Test func autoOnWritingSaysItHasNoAutoColour() {
    let writing = Mark(
      serial: 1, kind: .note(Note(text: "7", size: .medium, ink: .red)),
      rect: CGRect(x: 100, y: 500, width: 30, height: 24), label: nil, sticky: true, tag: MarkTag(id: 1),
      made: "writing")
    let outcome = MarkEditor.apply([MarkChange(.id(1), autoColour: true)], to: [writing])
    #expect(outcome.report.notes == ["m1 has no auto colour to go back to (only notes do); give it a colour"])
  }

  @Test func writingMadeSmallerSaysSo() {
    let writing = Mark(
      serial: 1, kind: .note(Note(text: "7", size: .medium, ink: .blue)),
      rect: CGRect(x: 100, y: 300, width: 30, height: 24), label: nil, sticky: true, tag: MarkTag(id: 1),
      made: "writing")
    let outcome = MarkEditor.apply(
      [MarkChange(.id(1), text: String(repeating: "Words ", count: 30), style: MarkTextStyle(points: 200))],
      to: [writing], screens: [CGRect(x: 0, y: 0, width: 600, height: 600)])
    #expect(outcome.report.notes.contains { $0.hasPrefix("m1: made smaller to fit the screen") })
  }

  @Test func writingTakesItsWordColourAndFont() throws {
    let writing = Mark(
      serial: 1, kind: .note(Note(text: "7", size: .medium, ink: .blue)),
      rect: CGRect(x: 100, y: 500, width: 30, height: 24), label: nil, sticky: true, tag: MarkTag(id: 1),
      made: "writing")
    let outcome = MarkEditor.apply(
      [MarkChange(.id(1), textInk: Ink(rawValue: "#00FF00"), style: MarkTextStyle(font: "Georgia", points: 48))],
      to: [writing])
    guard case .note(let note) = outcome.marks[0].kind else {
      Issue.record("not writing")
      return
    }
    #expect(note.ink.rawValue == "#00FF00")
    #expect(note.points == 48 && note.style.font == "Georgia")
    #expect(outcome.marks[0].rect.height > 24)
    #expect(outcome.report.marks.first?.style == "Georgia, 48 pt")
  }

  @Test func aHighlightKeepsItsColour() {
    let box = Mark(
      serial: 1, kind: .box, rect: CGRect(x: 0, y: 0, width: 50, height: 50), label: nil, sticky: true,
      tag: MarkTag(id: 1), made: "highlight")
    let outcome = MarkEditor.apply([MarkChange(.id(1), ink: .red)], to: [box])
    #expect(outcome.report.notes.contains { $0.contains("keeps its colour") })
  }
}
