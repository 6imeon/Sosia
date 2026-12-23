import AppKit
import SwiftUI
import Testing

@testable import Overlay

/// Times Sosia's own part of showing a reply's first word (plan 56): from having it to the screen having it. It shows
/// real panels for a moment. Run alone. Debug figures, as in the plan:
///   SOSIA_BENCH=1 swift test --filter ReplySpeed
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_BENCH"] == "1"), .serialized)
@MainActor
struct ReplySpeedTests {
  private func took(since start: ContinuousClock.Instant) -> Double {
    let taken = (ContinuousClock.now - start).components
    return Double(taken.attoseconds) / 1e15 + Double(taken.seconds) * 1000
  }

  private func report(_ name: String, _ spent: [Double]) {
    let spent = spent.sorted()
    print(
      String(
        format: "BENCH %@ median %.2f ms, p90 %.2f ms", name, spent[spent.count / 2], spent[spent.count * 9 / 10]))
  }

  /// As before plan 56: the words in the card under the bar, which notices still use.
  @Test func inTheCardUnderTheBar() async throws {
    var first: [Double] = []
    var more: [Double] = []
    for _ in 0..<20 {
      let model = IslandModel()
      model.quiet = true
      model.phase = .working
      model.shown = true
      let panel = OverlayPanel(frame: CGRect(x: 100, y: 300, width: 480, height: 320), interactive: false)
      let host = NSHostingView(
        rootView: IslandView(
          model: model, orb: OrbSurface(frame: CGRect(x: 0, y: 0, width: 52, height: 52)),
          wave: SoundWave(frame: .zero), pillLight: PillLight(frame: .zero)))
      panel.contentView = host
      panel.orderFrontRegardless()
      panel.displayIfNeeded()
      CATransaction.flush()
      try await Task.sleep(for: .milliseconds(60))
      func show(_ words: String) -> Double {
        let start = ContinuousClock.now
        model.caption = Caption(.sosia, words)
        _ = model.groupSize
        host.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        CATransaction.flush()
        return took(since: start)
      }
      first.append(show("Your "))
      more.append(show("Your timer is set for twenty minutes"))
      panel.orderOut(nil)
    }
    report("card: first word laid out, before its 260 ms fade", first)
    report("card: more words", more)
  }

  /// The reply's note, its room found while the model thought; and with only a map, no room yet, as when the words beat
  /// the search. A real picture of the screen may add up to `Tokens.Reply.mapWait` to that one.
  @Test(arguments: [true, false])
  func inANote(roomFound: Bool) async throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer { overlay.sleep() }
    overlay.setQuiet(true)
    let screen = try #require(overlay.activeScreenFrame)
    let frame = ScreenSpace.ax(fromAppKit: screen, primaryHeight: overlay.primaryHeight)
    let map = try NoteSpeedTests.busyMap(of: frame)
    overlay.quietSpace = { _ in map }
    try await Task.sleep(for: .milliseconds(500))
    var first: [Double] = []
    var more: [Double] = []
    for id in 1...30 {
      // The model thinks: room is found meanwhile.
      overlay.setPhase(.listening)
      overlay.setPhase(.working)
      try await Task.sleep(for: .milliseconds(200))
      if !roomFound { overlay.replyRoom = nil }
      let start = ContinuousClock.now
      overlay.showReply(ShownReply(id: id, text: "Your "))
      while overlay.replyNote?.panel == nil { await Task.yield() }
      // The overlay has sent it to the screen by now.
      first.append(took(since: start))
      let panel = try #require(overlay.replyNote?.panel)
      #expect(panel.card.shown == 1)
      try await Task.sleep(for: .milliseconds(60))
      let next = ContinuousClock.now
      overlay.showReply(ShownReply(id: id, text: "Your timer is set for twenty minutes "))
      CATransaction.flush()
      more.append(took(since: next))
      overlay.showReply(nil)
      try await Task.sleep(for: .milliseconds(120))
    }
    let name = roomFound ? "note" : "note, no room found ahead"
    report("\(name): first word on screen", first)
    report("\(name): more words taken in", more)
  }
}
