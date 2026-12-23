import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Overlay

/// Times Sosia's own part of showing a note, step by step (plan 54). It shows a real, empty-handed panel for a
/// moment. Run alone. Debug figures, as in the research:
///   SOSIA_BENCH=1 swift test --filter NoteSpeed
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_BENCH"] == "1"), .serialized)
@MainActor
struct NoteSpeedTests {
  static let text = """
    Fly it further
    - Fold every crease sharp and even so both wings match.
    - Add weight to the nose with extra folds or a paperclip.
    - Bend the back edges of the wings up slightly for lift.
    """

  /// Runs `body` `times` and prints its median and 90th percentile.
  private func time(_ name: String, _ times: Int = 60, _ body: () throws -> Void) rethrows {
    var spent: [Double] = []
    for _ in 0..<times {
      let start = ContinuousClock.now
      try body()
      let taken = (ContinuousClock.now - start).components
      spent.append(Double(taken.attoseconds) / 1e15 + Double(taken.seconds) * 1000)
    }
    spent.sort()
    print(
      String(
        format: "BENCH %@ median %.2f ms, p90 %.2f ms", name, spent[times / 2], spent[times * 9 / 10]))
  }

  @Test func eachStep() throws {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let jpeg = try Self.picture(of: screen.size)
    let busy = try #require(BusyMap.make(jpeg: jpeg, frame: screen))
    try time("busy map from a screenshot") { _ = try #require(BusyMap.make(jpeg: jpeg, frame: screen)) }
    let note = ScreenNote(text: Self.text)
    var size = CGSize.zero
    time("measure the words") {
      size = NoteMetrics.size(of: NoteMetrics.fitted(note, in: screen.size), within: NoteMetrics.textRoom(screen.size))
    }
    time("find a place") {
      _ = NotePlacer.place(
        size: size, anchor: nil, line: false, home: CGPoint(x: 756, y: 100), visible: screen, keepOut: [], busy: busy,
        stay: nil)
    }
    // As a note in the reply opens: its first word, on a panel made ahead of time.
    var spare = (0..<25).map { _ in NotePanel() }
    var used: [NotePanel] = []
    time("first word on screen", 25) {
      let panel = spare.removeLast()
      used.append(panel)
      panel.show(content("Fly ", open: true), at: CGPoint(x: 100, y: 500), size: size, on: screen)
      panel.panel.displayIfNeeded()
      CATransaction.flush()
    }
    used.forEach { $0.panel.orderOut(nil) }
    time("make the spare panel, after the note", 25) { spare.append(NotePanel()) }
    let shown = NotePanel()
    var words = 0
    let all = Self.text.split(separator: " ")
    time("a few more words arrive", 40) {
      words = words % all.count + 1
      shown.show(
        content(all.prefix(words).joined(separator: " ") + " ", open: true), at: CGPoint(x: 100, y: 500), size: size,
        on: screen)
      CATransaction.flush()
    }
    time("one frame of writing", 200) {
      shown.card.step(dt: 1.0 / 60)
      CATransaction.flush()
    }
    shown.panel.orderOut(nil)
  }

  private func content(_ text: String, open: Bool) -> NoteCard.Content {
    let note = ScreenNote(text: text)
    return NoteCard.Content(
      note: note, look: note.look(auto: .dark), room: 1000, isOpen: open, theme: .day, display: DisplayOptions())
  }

  /// The busy map of a page of words.
  static func busyMap(of frame: CGRect) throws -> BusyMap {
    try #require(BusyMap.make(jpeg: try picture(of: frame.size), frame: frame))
  }

  /// A screenshot-like JPEG: rows of dark words on a pale page.
  private static func picture(of size: CGSize) throws -> Data {
    let context = try #require(
      CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(gray: 0.96, alpha: 1))
    context.fill(CGRect(origin: .zero, size: size))
    context.setFillColor(CGColor(gray: 0.1, alpha: 1))
    for row in 0..<40 {
      for word in 0..<14 { context.fill(CGRect(x: 60 + word * 62, y: 40 + row * 22, width: 48, height: 9)) }
    }
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let to = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
    #expect(CGImageDestinationFinalize(to))
    return data as Data
  }
}
