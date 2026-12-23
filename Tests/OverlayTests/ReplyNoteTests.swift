import AppKit
import Testing

@testable import Overlay

/// The reply's note, its spark and the pill's wave (plan 56). Some wake a real overlay for a moment.
@Suite(.serialized, .enabled(if: !NSScreen.screens.isEmpty)) @MainActor
struct ReplyNoteTests {
  @Test func onlyWholeWordsShowUntilTheMessageIsDone() {
    #expect(ShownReply(id: 1, text: "It").words.isEmpty)
    #expect(ShownReply(id: 1, text: "It's noo").words == "It's ")
    #expect(ShownReply(id: 1, text: "It's noon", isDone: true).words == "It's noon")
  }

  @Test func aVeryLongReplyIsCutAtAWord() {
    let long = ShownReply(id: 1, text: String(repeating: "word ", count: 400), isDone: true).words
    #expect(long.count <= Tokens.Reply.limit + 1)
    #expect(long.hasSuffix("word …"))
  }

  @Test func theSparkGoesFromTheOrbToTheNote() {
    let path = Spark.path(from: CGPoint(x: 700, y: 900), to: CGPoint(x: 300, y: 400))
    #expect(path.currentPoint == CGPoint(x: 300, y: 400))
    // It drops first: the middle of the way is lower than the straight line's.
    let middle = path.copy(dashingWithPhase: 0, lengths: [1]).boundingBoxOfPath
    #expect(middle.minY >= 399 && middle.maxY <= 901)
    // Its pieces are of one length, or the tail falls behind the head.
    var (last, lengths) = (CGPoint(x: 700, y: 900), [CGFloat]())
    path.applyWithBlock { element in
      guard element.pointee.type == .addLineToPoint else { return }
      let point = element.pointee.points[0]
      lengths.append(hypot(point.x - last.x, point.y - last.y))
      last = point
    }
    let mean = lengths.reduce(0, +) / CGFloat(lengths.count)
    #expect(lengths.count == 48 && lengths.allSatisfy { abs($0 - mean) < mean * 0.25 })
  }

  @Test func theWaveFollowsTheVoiceAndRestsOtherwise() {
    let rest = Tokens.Wave.rest
    #expect(SoundWave.heights(level: 1, now: 3, mode: .flat) == [rest, rest, rest, rest, rest])
    let loud = SoundWave.heights(level: 1, now: 3, mode: .still)
    #expect(loud[2] == Tokens.Wave.height && loud[0] < loud[1] && loud[4] < loud[3])
    // A quiet room ripples a little, but not with Reduce Motion.
    let quiet = (0..<60).flatMap { SoundWave.heights(level: 0, now: Double($0) / 20, mode: .live) }
    #expect(quiet.max().map { $0 > 4 && $0 < 5 } == true && quiet.min() == rest)
    #expect(SoundWave.heights(level: 0, now: 3, mode: .still) == [rest, rest, rest, rest, rest])
    #expect(SoundWave.heights(level: 5, now: 3, mode: .still)[2] == Tokens.Wave.height)
  }

  @Test func theLightIsRoundThePillOnlyWhileItIsOn() {
    let light = PillLight(frame: CGRect(x: 0, y: 0, width: 200, height: 56))
    light.show(true, theme: .day)
    #expect(light.isOn)
    light.show(false, theme: .day)
    #expect(!light.isOn)
  }

  /// An overlay awake with replies on screen, and a screen that is busy in its left half.
  private func overlay() throws -> (overlay: Overlay, map: BusyMap) {
    let overlay = Overlay()
    try #require(overlay.wake())
    overlay.setQuiet(true)
    let screen = try #require(overlay.activeScreenFrame)
    let frame = ScreenSpace.ax(fromAppKit: screen, primaryHeight: overlay.primaryHeight)
    let columns = Int((frame.width / BusyMap.cell).rounded(.up))
    let rows = Int((frame.height / BusyMap.cell).rounded(.up))
    let busy = (0..<columns * rows).map { $0 % columns < columns / 2 + 8 }
    let map = BusyMap(frame: frame, columns: columns, rows: rows, busy: busy, brightness: busy.map { _ in 240 })
    overlay.quietSpace = { _ in map }
    return (overlay, map)
  }

  private func until(_ condition: () -> Bool) async {
    for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(2)) }
  }

  @Test func theReplyKeepsToQuietSpaceWhenANoteTookItsRoom() async throws {
    let (overlay, map) = try overlay()
    defer { overlay.sleep() }
    overlay.setPhase(.working)
    await until { overlay.replyRoom != nil }
    let found = try #require(overlay.replyRoom?.spot.frame)
    #expect(map.busyShare(of: found) == 0)
    // A note takes the very room found for the reply.
    let note = try #require(overlay.note(NoteRequest("Tips for later", busy: map, tag: MarkTag(id: 1))))
    #expect(note.frame.intersects(found))
    overlay.showReply(ShownReply(id: 1, text: "It's noon."))
    let spot = try #require(overlay.replyNote?.spot?.frame)
    #expect(!spot.intersects(note.frame) && map.busyShare(of: spot) == 0)
  }

  @Test func theNextMessageKeepsOffANoteBesideTheLast() async throws {
    let (overlay, map) = try overlay()
    defer { overlay.sleep() }
    overlay.showReply(ShownReply(id: 1, text: "Let me look.", isDone: true))
    await until { overlay.replyNote?.panel != nil }
    let first = try #require(overlay.replyNote?.frame(primaryHeight: overlay.primaryHeight))
    let note = try #require(
      overlay.note(
        NoteRequest("Beside it", anchor: first, busy: map, tag: MarkTag(id: 1))))
    overlay.showReply(
      ShownReply(id: 2, text: String(repeating: "A much longer answer than the last. ", count: 6), isDone: true))
    let second = try #require(overlay.replyNote?.frame(primaryHeight: overlay.primaryHeight))
    #expect(!second.intersects(note.frame))
  }

  @Test func aReplyThatGoesWhileItsRoomIsFoundNeverShows() async throws {
    let (overlay, _) = try overlay()
    defer { overlay.sleep() }
    overlay.showReply(ShownReply(id: 1, text: "It's noon.", isDone: true))
    overlay.showReply(nil)
    try await Task.sleep(for: .milliseconds(50))
    #expect(overlay.replyNote == nil && !overlay.model.replying)
  }

  @Test func aClosedReplyStaysClosed() async throws {
    let (overlay, _) = try overlay()
    defer { overlay.sleep() }
    let question = ShownReply(id: 1, text: "Which one?", isDone: true, asks: true)
    overlay.showReply(question)
    await until { overlay.replyNote?.panel != nil }
    #expect(overlay.model.asking)
    overlay.replyNote?.panel?.card.close.onClose()
    #expect(overlay.replyNote == nil && !overlay.model.asking)
    // Noise brings a question back, but not one the owner closed.
    overlay.showReply(question)
    #expect(overlay.replyNote == nil)
    overlay.showReply(ShownReply(id: 2, text: "Done.", isDone: true))
    #expect(overlay.replyNote != nil)
  }

  @Test func clearingTheMarksLeavesTheReplyAndSleepTakesIt() async throws {
    let (overlay, _) = try overlay()
    overlay.showReply(ShownReply(id: 1, text: "It's noon.", isDone: true))
    await until { overlay.replyNote?.panel != nil }
    overlay.clearMarks()
    #expect(overlay.replyNote != nil)
    overlay.sleep()
    #expect(overlay.replyNote == nil)
  }

  @Test func aQuestionsNoteKeepsASteadyEdge() {
    let card = NoteCard(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
    let note = ScreenNote(text: "Which one?")
    var content = NoteCard.Content(
      note: note, look: note.look(auto: .dark), room: 1000, isOpen: false, asks: true, theme: .day,
      display: DisplayOptions())
    card.show(content)
    #expect(card.edge == Tokens.Reply.askLineWidth)
    content.asks = false
    card.show(content)
    #expect(card.edge == 0.5)
  }
}
