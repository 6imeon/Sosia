import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Overlay

/// Notes on the screen: their sizes, the busy map, where they go and how they change (plan 24).
@Suite struct ScreenNoteTests {
  // MARK: Metrics

  @Test func dashesAndStarsBecomeBullets() {
    #expect(
      NoteMetrics.shown("Plan:\n- drop the long bar\n  * keep it flat\n-not this")
        == "Plan:\n• drop the long bar\n• keep it flat\n-not this")
  }

  @Test func aNoteIsAtMost360Wide() {
    let short = NoteMetrics.size(of: "Yes")
    #expect(short.width < 100)
    let long = NoteMetrics.size(of: String(repeating: "a long line of words ", count: 20))
    #expect(long.width == 360)
    #expect(long.height > short.height * 3)
  }

  @Test func theCloseButtonSitsOnTheTopRightCorner() {
    let box = CGRect(x: 100, y: 100, width: 200, height: 80)
    let close = NoteMetrics.closeRect(of: box)
    #expect(close.width == 22 && close.height == 22)
    #expect(close.midX == 298 && close.midY == 178)
    #expect(NoteMetrics.hitRects(of: box) == [box, close])
  }

  @Test func aNoteThatFadesStaysLongEnoughToRead() {
    #expect(NoteMetrics.life(of: "Yes") == .milliseconds(15_300))
    #expect(NoteMetrics.life(of: String(repeating: "word ", count: 500)) == .seconds(60))
  }

  // MARK: The busy map

  /// A display of 320 × 160 points: white, with a black and white check over its top-left quarter.
  private static func striped() -> CGImage? {
    guard
      let context = CGContext(
        data: nil, width: 320, height: 160, bitsPerComponent: 8, bytesPerRow: 320,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 320, height: 160))
    context.setFillColor(gray: 0, alpha: 1)
    // y up: the top of the image is y 80–160. Squares of 4 points, as dense as text.
    for y in stride(from: 80, to: 160, by: 4) {
      for x in stride(from: (y / 4) % 2 * 4, to: 160, by: 8) { context.fill(CGRect(x: x, y: y, width: 4, height: 4)) }
    }
    return context.makeImage()
  }

  @Test func aCheckIsBusyAndPlainIsFree() throws {
    let image = try #require(Self.striped())
    let map = try #require(BusyMap.make(image: image, frame: CGRect(x: 0, y: 0, width: 320, height: 160)))
    #expect(map.columns == 20 && map.rows == 10)
    #expect(map.busyShare(of: CGRect(x: 0, y: 0, width: 160, height: 80)) == 1)
    #expect(map.busyShare(of: CGRect(x: 160, y: 0, width: 160, height: 160)) == 0)
    #expect(map.busyShare(of: CGRect(x: 0, y: 80, width: 160, height: 80)) == 0)
    #expect(try #require(map.brightness(of: CGRect(x: 160, y: 80, width: 160, height: 80))) > 0.99)
    // Off the display: free, and no brightness.
    #expect(map.busyShare(of: CGRect(x: 400, y: 0, width: 50, height: 50)) == 0)
    #expect(map.brightness(of: CGRect(x: 400, y: 0, width: 50, height: 50)) == nil)
  }

  /// A display of 320 × 160 points in `page`, with a flat block of `block` over its top-left quarter.
  private static func board(page: CGFloat, block: CGFloat) -> CGImage? {
    guard
      let context = CGContext(
        data: nil, width: 320, height: 160, bitsPerComponent: 8, bytesPerRow: 320,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    context.setFillColor(gray: page, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 320, height: 160))
    context.setFillColor(gray: block, alpha: 1)
    context.fill(CGRect(x: 0, y: 80, width: 160, height: 80))
    return context.makeImage()
  }

  /// A flat game board on a plain page is something to see, not quiet space (found in the owner's check).
  @Test func aFlatBoardOnAPlainPageIsBusy() throws {
    // 2048's board is about 0.7 on a page of about 0.97.
    let image = try #require(Self.board(page: 0.97, block: 0.7))
    let map = try #require(BusyMap.make(image: image, frame: CGRect(x: 0, y: 0, width: 320, height: 160)))
    #expect(map.busyShare(of: CGRect(x: 0, y: 0, width: 160, height: 80)) == 1)
    #expect(map.busyShare(of: CGRect(x: 160, y: 0, width: 160, height: 160)) == 0)
    #expect(map.busyShare(of: CGRect(x: 0, y: 80, width: 160, height: 80)) == 0)
  }

  @Test func aShadeCloseToThePageIsStillQuiet() throws {
    // A faint panel, 4 levels off the page: still the background, so a note may go there.
    let image = try #require(Self.board(page: 0.5, block: 0.5 + 4 / 255))
    let map = try #require(BusyMap.make(image: image, frame: CGRect(x: 0, y: 0, width: 320, height: 160)))
    #expect(map.busyShare(of: CGRect(x: 0, y: 0, width: 320, height: 160)) == 0)
  }

  @Test func theBackgroundIsWhatMostPlainCellsShare() {
    // Six plain cells: four of the page at 250, two of a board at 180, and one busy cell, which doesn't count.
    let busy = [false, false, false, false, false, false, true]
    let brightness: [UInt8] = [250, 249, 251, 250, 180, 181, 180]
    #expect(BusyMap.marked(busy, brightness: brightness) == [false, false, false, false, true, true, true])
    // Nothing plain: nothing more is marked.
    #expect(BusyMap.marked([true, true], brightness: [0, 255]) == [true, true])
  }

  @Test func theMapFollowsItsDisplaysOrigin() throws {
    let image = try #require(Self.striped())
    let map = try #require(BusyMap.make(image: image, frame: CGRect(x: 1000, y: -200, width: 320, height: 160)))
    #expect(map.busyShare(of: CGRect(x: 1000, y: -200, width: 160, height: 80)) == 1)
  }

  @Test func aMapFromJPEGDataWorks() throws {
    let image = try #require(Self.striped())
    let data = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    let jpeg = data as Data
    let map = try #require(BusyMap.make(jpeg: jpeg, frame: CGRect(x: 0, y: 0, width: 320, height: 160)))
    #expect(map.busyShare(of: CGRect(x: 0, y: 0, width: 160, height: 80)) > 0.9)
    #expect(map.busyShare(of: CGRect(x: 160, y: 0, width: 160, height: 160)) < 0.1)
  }

  // MARK: Placing

  /// A map of `width` × `height` points, busy wherever `busy` says, at one brightness.
  static func map(
    width: Int = 1600, height: Int = 1000, brightness: UInt8 = 240, busy: (CGRect) -> Bool = { _ in false }
  ) -> BusyMap {
    let columns = width / 16
    let rows = height / 16
    var cells: [Bool] = []
    for row in 0..<rows {
      for column in 0..<columns {
        cells.append(busy(CGRect(x: column * 16, y: row * 16, width: 16, height: 16)))
      }
    }
    return BusyMap(
      frame: CGRect(x: 0, y: 0, width: width, height: height), columns: columns, rows: rows, busy: cells,
      brightness: [UInt8](repeating: brightness, count: columns * rows))
  }

  private let visible = CGRect(x: 8, y: 40, width: 1584, height: 900)
  private let home = CGPoint(x: 800, y: 120)
  private let size = CGSize(width: 200, height: 80)

  @Test func aNoteGoesRightOfItsAnchorWhenThatIsFree() {
    let anchor = CGRect(x: 400, y: 400, width: 300, height: 300)
    let spot = NotePlacer.place(
      size: size, anchor: anchor, home: home, visible: visible, keepOut: [], busy: Self.map())
    #expect(spot.besideAnchor)
    #expect(spot.frame.minX == anchor.maxX + 12 && spot.frame.minY == anchor.minY)
  }

  @Test func aBusyRightSideSendsItLeft() {
    let anchor = CGRect(x: 600, y: 400, width: 300, height: 300)
    let map = Self.map { $0.minX >= 900 }
    let spot = NotePlacer.place(size: size, anchor: anchor, home: home, visible: visible, keepOut: [], busy: map)
    #expect(spot.frame.maxX <= anchor.minX)
    #expect(map.busyShare(of: spot.frame) == 0)
  }

  @Test func aNoteNeverCoversItsAnchorOrSosiasThings() {
    // The anchor fills the right of the screen: the note can't go right of it.
    let anchor = CGRect(x: 1300, y: 300, width: 290, height: 300)
    let island = CGRect(x: 700, y: 40, width: 200, height: 80)
    let spot = NotePlacer.place(
      size: size, anchor: anchor, home: home, visible: visible, keepOut: [island], busy: Self.map())
    #expect(!spot.frame.intersects(anchor.insetBy(dx: -8, dy: -8)))
    #expect(!spot.frame.intersects(island.insetBy(dx: -8, dy: -8)))
    #expect(visible.contains(spot.frame))
  }

  @Test func withNoAnchorItGoesInEmptySpaceNearTheIsland() {
    // Text everywhere but a margin on the right.
    let map = Self.map { $0.minX < 1200 }
    let spot = NotePlacer.place(size: size, anchor: nil, home: home, visible: visible, keepOut: [], busy: map)
    #expect(!spot.besideAnchor)
    #expect(spot.frame.minX >= 1200)
    #expect(map.busyShare(of: spot.frame) == 0)
    // Of the free margin, the part nearest the island: its top.
    #expect(spot.frame.minY < 200)
  }

  @Test func withoutAMapItStillAvoidsWhatItMust() {
    let island = CGRect(x: 700, y: 40, width: 200, height: 80)
    let spot = NotePlacer.place(size: size, anchor: nil, home: home, visible: visible, keepOut: [island], busy: nil)
    #expect(spot.tone == nil)
    #expect(!spot.frame.intersects(island.insetBy(dx: -8, dy: -8)))
  }

  @Test func brightBehindMeansADarkNote() {
    let anchor = CGRect(x: 400, y: 400, width: 300, height: 300)
    let bright = NotePlacer.place(
      size: size, anchor: anchor, home: home, visible: visible, keepOut: [], busy: Self.map(brightness: 240))
    #expect(bright.tone == .dark)
    let dark = NotePlacer.place(
      size: size, anchor: anchor, home: home, visible: visible, keepOut: [], busy: Self.map(brightness: 20))
    #expect(dark.tone == .light)
  }

  @Test func withNoRoomItFallsBackUnderTheIsland() {
    let small = CGRect(x: 0, y: 0, width: 150, height: 60)
    let spot = NotePlacer.place(
      size: size, anchor: nil, home: CGPoint(x: 75, y: 10), visible: small, keepOut: [], busy: nil)
    #expect(!spot.besideAnchor)
    #expect(spot.frame.minX == 0 && spot.frame.minY == 0)
  }

  @Test func aNoteForAWholePageGoesWhereverIsFree() {
    // The anchor fills the screen: no side and no scan spot leaves it clear, so it may cover the anchor, but not
    // Sosia's own things.
    let island = CGRect(x: 600, y: 40, width: 400, height: 100)
    let spot = NotePlacer.place(
      size: size, anchor: visible, home: home, visible: visible, keepOut: [island], busy: Self.map())
    #expect(!spot.besideAnchor)
    #expect(!spot.frame.intersects(island.insetBy(dx: -NotePlacer.room, dy: -NotePlacer.room)))
    #expect(visible.contains(spot.frame))
  }

  @Test func aRewrittenNoteStaysWhereItIsWhenThatIsFree() {
    let anchor = CGRect(x: 400, y: 400, width: 300, height: 300)
    let now = CGRect(x: 1200, y: 600, width: 200, height: 80)
    let spot = NotePlacer.place(
      size: size, anchor: anchor, home: home, visible: visible, keepOut: [], busy: nil, stay: now)
    #expect(spot.frame.origin == now.origin)
  }

  @Test func aRewrittenNoteThatWouldCoverItsAnchorMoves() {
    let anchor = CGRect(x: 400, y: 400, width: 300, height: 300)
    // Left of the anchor, and now too wide for the room there.
    let now = CGRect(x: 300, y: 400, width: 88, height: 80)
    let spot = NotePlacer.place(
      size: size, anchor: anchor, home: home, visible: visible, keepOut: [], busy: nil, stay: now)
    #expect(!spot.frame.intersects(anchor))
    #expect(spot.besideAnchor)
  }

  // MARK: Changing notes

  private func note(_ text: String, at rect: CGRect) -> Mark {
    Mark(
      serial: 1, kind: .screenNote(ScreenNote(text: text, tone: .light)), rect: rect, label: nil, sticky: true,
      tag: MarkTag(id: 7, name: "plan"), made: "note")
  }

  @Test func rewritingANoteKeepsItsTopLeftAndGrowsDown() throws {
    let first = NoteMetrics.size(of: "Short")
    let mark = note("Short", at: CGRect(x: 100, y: 500, width: first.width, height: first.height))
    let longer = "A much longer note that wraps onto a second line and then a third line as well, at least."
    let outcome = MarkEditor.apply([MarkChange(.id(7), text: longer)], to: [mark])
    let changed = try #require(outcome.marks.first)
    #expect(changed.rect.minX == 100 && changed.rect.maxY == mark.rect.maxY)
    #expect(changed.rect.size == NoteMetrics.size(of: longer))
    #expect(changed.words == longer)
    #expect(outcome.touched == [1])
  }

  @Test func aHighlightsLabelIsStillCutTo200Characters() throws {
    let box = Mark(
      serial: 2, kind: .box, rect: .zero, label: "old", sticky: true, tag: MarkTag(id: 8, name: nil),
      made: "highlight")
    let outcome = MarkEditor.apply([MarkChange(.id(8), text: String(repeating: "y", count: 500))], to: [box])
    #expect(try #require(outcome.marks.first).label?.count == Writing.limit)
  }

  /// Plan 27 turned this round: a note takes the colour the owner asks for, on its card.
  @Test func notesTakeTheColourAsked() {
    let mark = note("Hi", at: CGRect(x: 0, y: 0, width: 60, height: 44))
    let outcome = MarkEditor.apply([MarkChange(.id(7), ink: .red)], to: [mark])
    guard case .screenNote(let changed) = outcome.marks.first?.kind else {
      Issue.record("not a note")
      return
    }
    #expect(changed.fill == .red && changed.ink == nil)
    #expect(outcome.report.notes.isEmpty)
  }

  @Test func notesAreListedAndRemovedLikeOtherMarks() {
    let mark = note("Sources: the wiki", at: CGRect(x: 0, y: 0, width: 160, height: 44))
    #expect(
      MarkEditor.list([mark]) == [
        MarkSummary(id: 7, name: "plan", made: "note", text: "Sources: the wiki", ink: nil, sticky: true)
      ])
    #expect(MarkEditor.apply([MarkChange(.name("plan"), remove: true)], to: [mark]).marks.isEmpty)
  }

  @Test func aNoteRequestIsCutTo600Characters() {
    let request = NoteRequest(String(repeating: "x", count: 700), tag: MarkTag(id: 1))
    #expect(request.text.count == 600)
    #expect(MarkChange(.id(1), text: String(repeating: "y", count: 700)).text?.count == 600)
  }
}
