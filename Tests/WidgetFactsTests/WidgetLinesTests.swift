import Foundation
import Testing

@testable import WidgetFacts

@Suite struct WidgetLinesTests {
  static let text = """
    # Five tallest buildings
    ! 828 m | Burj Khalifa, the tallest | star
    = Floors | 163
    = Opened | 2010
    ~ bars | Burj Khalifa 828 | Merdeka 118 679 | Shanghai Tower 1,632.5
    | Building | City
    | --- | :-: |
    | Burj Khalifa | Dubai | extra |
    | Merdeka 118
    - One
    - **Two**
    - 9:00 | Coffee | and cake
    Any other words
    """

  @Test func everyKindOfLineIsRead() throws {
    let widget = try #require(WidgetLines.read(Self.text, isWhole: true))
    #expect(widget.title == "Five tallest buildings")
    #expect(
      widget.blocks == [
        .figure("828 m", words: "Burj Khalifa, the tallest", symbol: .star),
        .facts([.init("Floors", "163"), .init("Opened", "2010")]),
        .bars([.init("Burj Khalifa", 828), .init("Merdeka 118", 679), .init("Shanghai Tower", 1632.5)]),
        .table(header: ["Building", "City"], rows: [["Burj Khalifa", "Dubai"], ["Merdeka 118", ""]]),
        .items(["One", "Two"]), .times([.init("9:00", "Coffee and cake")]), .words("Any other words"),
      ])
  }

  /// Written a letter at a time, it only ever grows by whole lines.
  @Test func itGrowsAWholeLineAtATime() throws {
    var seen: [WidgetCard] = []
    for end in Self.text.indices {
      guard let widget = WidgetLines.read(String(Self.text[...end]), isWhole: false), widget != seen.last else {
        continue
      }
      seen.append(widget)
    }
    // The title, then each line but the markdown rule; the last has no line break yet.
    #expect(seen.count == 11)
    #expect(seen.allSatisfy { $0.title == "Five tallest buildings" })
    #expect(WidgetLines.read("# Half a ti", isWhole: false) == nil)
  }

  /// A slip in a line never loses the answer.
  @Test func aLineThatCannotBeDrawnIsWords() {
    let widget = WidgetLines.read(
      "~ bars | A 1\n~ bars | A -1 | B 2\n~ line | A 1 | B\n= lonely\n! | big", isWhole: true)
    #expect(widget?.blocks == [.words("A 1"), .words("A -1, B 2"), .words("A 1, B"), .words("lonely"), .words("big")])
  }

  @Test func aNumberKeepsItsUnit() {
    let chart = WidgetLines.read("~ bars | Old £45 | Big tower 828 m | Rich $1.2M | Less 900K", isWhole: true)
    #expect(
      chart?.blocks == [
        .bars([
          .init("Old", 45, words: "£45"), .init("Big tower", 828, words: "828 m"),
          .init("Rich", 1_200_000, words: "$1.2M"), .init("Less", 900_000, words: "900K"),
        ])
      ])
    #expect(WidgetLines.number("2k") == 2000 && WidgetLines.number("3 bn") == 3e9 && WidgetLines.number("5km") == 5)
  }

  @Test func nothingToReadIsNothing() {
    #expect(WidgetLines.read("", isWhole: true) == nil)
    #expect(WidgetLines.read("~ bars\n| - | - |\n=\n!", isWhole: true) == nil)
    #expect(WidgetLines.number("nan") == nil && WidgetLines.number("-4°") == -4 && WidgetLines.number("--") == nil)
  }

  /// What a small model wrote: a chart named for what it shows, and an empty cell before every row.
  @Test func nearlyRightLinesStillDraw() {
    let widget = WidgetLines.read("~ Height in metres | A 1 | B 2\n| | City | Year\n| | Dubai | 2010", isWhole: true)
    #expect(
      widget?.blocks == [
        .bars([.init("A", 1), .init("B", 2)]), .table(header: ["City", "Year"], rows: [["Dubai", "2010"]]),
      ])
  }

  @Test func aLongOneIsCut() throws {
    let rows = "| a | b\n" + String(repeating: "| 1 | 2\n", count: 100)
    guard case .table(_, let kept)? = WidgetLines.read(rows, isWhole: true)?.blocks.first else {
      Issue.record("no table")
      return
    }
    #expect(kept.count == WidgetLines.rowLimit)
    let words = try #require(WidgetLines.read("# " + String(repeating: "x", count: 5000), isWhole: true))
    #expect(words.title.count == WidgetLines.wordLimit)
  }
}
