import AXKit
import AudioIO
import Brain
import CoreGraphics
import Eyes
import Foundation
import Speaker
import Synchronization
import Testing

@testable import Overlay
@testable import SosiaApp

/// Explaining with a drawing (plan 99): each piece is drawn as its sentence is heard.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ExplainingTests {
  /// A turn at work, as when the first piece's call has begun.
  private static func explaining(
    replies: ReplyModeSetting = ReplyModeSetting(), timing: Conversation.Timing = Conversation.Timing(),
    speakerPause: Duration = .milliseconds(4)
  ) async -> Rig {
    let rig = Rig(
      timing: timing, gate: SteeringTests.quickGate(), replies: replies, speakerPause: speakerPause,
      script: { input, continuation in
        guard input.text == "Draw me how tides work" else { return }
        continuation.yield(
          .toolStarted(ToolCall(id: "1", name: "sketch", arguments: ["say": "The Moon"]), summary: "Drawing"))
      })
    await rig.conversation.wake()
    rig.say("Draw me how tides work")
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Drawing")) }
    return rig
  }

  // MARK: The voice

  @Test func aSentenceBeginsWhereTheOneBeforeItEnds() async {
    let rig = await Self.explaining()
    let (one, two) = ("The Moon pulls on the sea.", "So the sea bulges out towards it.")
    #expect(await rig.conversation.tell(one) == .begun)
    #expect(rig.playback.played < ToneVoice.samples(for: one))
    #expect(await rig.conversation.tell(two) == .begun)
    // Not before the first was heard to its end.
    #expect(rig.playback.played >= rig.playback.queued - ToneVoice.samples(for: two))
    #expect(rig.voice.all.count >= 2 && rig.voice.text.contains("bulges"))
    await rig.until("speaking") { rig.phases.last == .speaking }
    await rig.close()
  }

  @Test func aPieceSentAgainIsNotExplainedTwice() async {
    let rig = await Self.explaining()
    #expect(await rig.conversation.tell("The Moon pulls on the sea.") == .begun)
    #expect(await rig.conversation.tell("The Moon pulls on the sea.") == .begun)
    #expect(rig.voice.text.components(separatedBy: "Moon").count == 2)
    await rig.close()
  }

  @Test func whatTheOwnerSaysComesBeforeTheNextPiece() async {
    let rig = await Self.explaining(speakerPause: .milliseconds(30))
    let conversation = rig.conversation
    _ = await conversation.tell("The Moon pulls on the sea, all day and all night long.")
    let next = Task { await conversation.tell("So the sea bulges out towards it.") }
    await rig.until("the next one queued") { rig.lineTexts.last?.contains("bulges") == true }
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "what about the sun", ms: 1))
    rig.listen.yield(.interrupted(atMs: 0))
    rig.listen.yield(.turnEnded(atMs: 0, text: "what about the sun", reason: .smartTurn))
    #expect(await next.value == .spokenOver)
    #expect(rig.brain.steers.map(\.text) == ["what about the sun"])
    // Not said, so it may be said when the piece comes again.
    #expect(await conversation.tell("So the sea bulges out towards it.") == .begun)
    await rig.close()
  }

  @Test func stopLetsGoOfASentenceAtOnce() async {
    let rig = await Self.explaining(speakerPause: .milliseconds(30))
    let conversation = rig.conversation
    _ = await conversation.tell("The Moon pulls on the sea, all day and all night long.")
    let next = Task { await conversation.tell("So the sea bulges out towards it.") }
    await rig.until("the next one queued") { rig.lineTexts.last?.contains("bulges") == true }
    _ = await conversation.sleep()
    #expect(await next.value == .over)
    await rig.close()
  }

  @Test func onScreenEachSentenceHasItsTimeAndNothingIsSaid() async {
    var timing = Conversation.Timing()
    timing.captionTime = { _ in .milliseconds(150) }
    let rig = await Self.explaining(replies: ReplyModeSetting(.onScreen), timing: timing)
    let start = ContinuousClock.now
    #expect(await rig.conversation.tell("The Moon pulls on the sea.") == .begun)
    #expect(await rig.conversation.tell("So the sea bulges.") == .begun)
    #expect(ContinuousClock.now - start >= .milliseconds(150))
    await rig.until("the second") { rig.reply == "So the sea bulges." }
    #expect(rig.voice.all.isEmpty)
    await rig.close()
  }

  // MARK: The drawing

  private static func piece(_ piece: String, _ more: [String: JSONValue] = [:]) -> JSONValue {
    .object(
      ["piece": .string(piece), "how": "screen", "because": "user", "parts": [["path": "M0 0L100 0L100 100Z"]]]
        .merging(more) { $1 })
  }

  @Test func theModelWritesTheNextPieceWhileOneIsExplained() async throws {
    let (heard, sink) = AsyncStream.makeStream(of: Void.self)
    let rig = HostRig(
      answer: .confirmed,
      tell: { _ in
        for await _ in heard { break }
        return .begun
      })
    // Answered though its sentence isn't heard yet, and nothing is drawn before it is.
    #expect(
      await rig.call("sketch", Self.piece("first", ["say": "The Moon."])).firstText == SosiaToolHost.pieceDrawn)
    #expect(rig.shown.drawings.withLock { $0.isEmpty })
    sink.yield()
    sink.yield()
    #expect(await rig.call("sketch", Self.piece("last", ["say": "It pulls."])).isError == false)
    #expect(rig.shown.drawings.withLock { $0.count } == 2)
  }

  @Test func aPieceThatWasNotDrawnIsTheNextCallsAnswer() async {
    let rig = HostRig(answer: .confirmed, tell: { _ in .spokenOver })
    let first = await rig.call("sketch", Self.piece("first", ["say": "The Moon."]))
    #expect(first.firstText == SosiaToolHost.pieceDrawn)
    let more = await rig.call("sketch", Self.piece("more", ["say": "It pulls."]))
    #expect(more.firstText == SosiaToolHost.spokenOverWords && more.endsBatch)
    #expect(rig.shown.drawings.withLock { $0.isEmpty })
    // So is any other tool's.
    _ = await rig.call("sketch", Self.piece("first", ["say": "The Moon."]))
    let pace = await rig.call("pace", ["pace": "normal"])
    #expect(pace.endsBatch && pace.content.contains(.text(SosiaToolHost.spokenOverWords)))
  }

  @Test func piecesWrittenBeforeTheOwnerSpokeWait() async {
    let rig = HostRig(answer: .confirmed)
    _ = await rig.call("sketch", Self.piece("first", ["say": "The Moon."]))
    // Any tool waits for the piece.
    _ = await rig.call("pace", ["pace": "normal"])
    _ = await rig.host.steerNote("what about the sun")
    let old = await rig.call("sketch", Self.piece("more", ["say": "It pulls."]))
    #expect(old.firstText == SosiaToolHost.spokenOverWords && old.endsBatch)
    #expect(await rig.call("sketch", Self.piece("last", ["say": "And the Sun."])).endsBatch == false)

    // A picture that isn't explained goes on, as it is quick.
    _ = await rig.call("sketch", Self.piece("first"))
    _ = await rig.call("pace", ["pace": "normal"])
    _ = await rig.host.steerNote("make it red")
    #expect(await rig.call("sketch", Self.piece("last")).endsBatch == false)
  }

  @Test func stopDropsThePieceBeingExplained() async {
    let rig = HostRig(
      answer: .confirmed,
      tell: { _ in
        try? await Task.sleep(for: .seconds(30))
        return .over
      })
    _ = await rig.call("sketch", Self.piece("first", ["say": "The Moon."]))
    rig.host.halt()
    #expect(rig.host.state.withLock { $0.drawing == nil })
    _ = await rig.call("sketch", Self.piece("last", ["say": "It pulls."]))
    #expect(rig.shown.drawings.withLock { $0.isEmpty })
  }

  /// Its sentence is waiting when the reply ends for some other reason: another turn, or somebody else's "stop".
  @Test(arguments: [true, false]) func aCutReplyDropsThePieceBeingExplained(_ byNewTurn: Bool) async {
    let begun = Mutex(false)
    let rig = HostRig(
      answer: .confirmed,
      tell: { _ in
        begun.withLock { $0 = true }
        try? await Task.sleep(for: .seconds(30))
        return .begun
      })
    _ = await rig.call("sketch", Self.piece("first", ["say": "The Moon."]))
    while !begun.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(2)) }
    if byNewTurn { _ = await rig.host.newTurn("something else") } else { rig.host.replyCut() }
    try? await Task.sleep(for: .milliseconds(50))
    #expect(rig.shown.drawings.withLock { $0.isEmpty })
    // A call that was on its way when the reply was cut draws nothing; the next turn's does.
    #expect(await rig.call("sketch", Self.piece("last")).endsBatch)
    _ = await rig.host.newTurn("draw a cat")
    #expect(
      await rig.call("sketch", ["how": "screen", "because": "user", "parts": [["path": "M0 0L9 9"]]]).isError == false)
    #expect(rig.shown.drawings.withLock { $0.count } == 1)
  }

  @Test func aVoiceThatStopsDoesNotHoldTheDrawing() async {
    var timing = Conversation.Timing()
    timing.sentenceWait = .milliseconds(150)
    // Speakers so slow they may as well be unplugged.
    let rig = await Self.explaining(timing: timing, speakerPause: .seconds(20))
    _ = await rig.conversation.tell("The Moon pulls on the sea.")
    let start = ContinuousClock.now
    #expect(await rig.conversation.tell("So the sea bulges.") == .begun)
    #expect(ContinuousClock.now - start < .seconds(3))
    await rig.close()
  }

  @Test func aReplyWaitsForItsLastPiece() async {
    let (drawn, sink) = AsyncStream.makeStream(of: Void.self)
    let conversation = Mutex<Conversation?>(nil)
    let rig = Rig(
      gate: SteeringTests.quickGate(),
      onFinish: {
        _ = await conversation.withLock { $0 }?.tell("And that is a tide.")
        for await _ in drawn { break }
      },
      script: { _, continuation in
        continuation.yield(
          .toolStarted(ToolCall(id: "1", name: "sketch", arguments: ["say": "The Moon"]), summary: "Drawing"))
        continuation.yield(.done(.completed))
        continuation.finish()
      })
    conversation.withLock { $0 = rig.conversation }
    await rig.conversation.wake()
    rig.say("Draw me how tides work")
    await rig.until("the last sentence") { rig.voice.text.contains("tide") && rig.phases.last == .speaking }
    try? await Task.sleep(for: .milliseconds(80))
    #expect(rig.phases.last != .listening)
    sink.yield()
    await rig.until("the end") { rig.phases.last == .listening }
    await rig.close()
  }

  @Test func aLongSentenceIsRefused() async {
    let rig = HostRig(answer: .confirmed)
    let long = JSONValue.string(String(repeating: "word ", count: 60))
    #expect(await rig.call("sketch", Self.piece("first", ["say": long])).firstText?.contains("bad_args: say") == true)
  }

  // MARK: Things that move together

  @Test func aThingAndItsWordGoOnTogether() throws {
    let request = try SketchingTests.request([
      "because": "user",
      "parts": [
        ["path": "M0 0L9 0L9 9Z"], ["path": "M50 0L90 0L90 40Z", "group": "moon"],
        ["text": "Moon", "at": [70, 60], "group": "moon"], ["path": "M0 0L9 9", "group": "pull"],
      ],
    ])
    #expect(request.things == [0..<1, 1..<3, 3..<4])
    let runs = try #require(
      PictureDrivers.runs(
        request.placed(in: CGRect(x: 0, y: 0, width: 400, height: 400)), things: request.things,
        in: ExcalidrawDriver(), opening: nil, zoom: 1, together: false))
    let pastes = runs.map { $0.compactMap { if case .paste(let text) = $0 { text } else { nil } } }
    #expect(pastes.map(\.count) == [1, 1, 1])
    #expect(pastes[1][0].contains("Moon") && pastes[1][0].contains("groupIds") && !pastes[0][0].contains("groupIds"))
  }

  @Test func onTheScreenAGroupIsNamedWithItsMarks() async {
    let rig = HostRig(answer: .confirmed)
    let sun: JSONValue = [
      "name": "tides", "how": "screen", "because": "user",
      "parts": [
        ["path": "M0 0L9 0L9 9Z", "fill": "blue"], ["path": "M50 0L90 0L90 40Z", "group": "moon"],
        ["text": "Moon", "at": [70, 60], "group": "moon"],
      ],
    ]
    let said = await rig.call("sketch", sun).firstText
    #expect(said?.contains("moon: m2, m3") == true)
  }

  @Test func aPageStillLoadingIsNotDrawnIn() {
    func snapshot(tools: Int) -> UISnapshot {
      func node(_ id: Int, _ role: String, _ value: String?, _ frame: CGRect) -> UINode {
        UINode(id: ElementID(id), axRole: role, value: value, frame: frame)
      }
      let page = CGRect(x: 0, y: 100, width: 1000, height: 700)
      let bar = node(1, "AXTextField", "excalidraw.com", CGRect(x: 100, y: 20, width: 500, height: 30))
      let buttons = (0..<tools).map {
        node($0 + 3, "AXButton", nil, CGRect(x: 100 + 40 * $0, y: 120, width: 30, height: 30))
      }
      return UISnapshot(
        app: AppInfo(pid: 1, bundleID: "com.google.Chrome", name: "Chrome"),
        display: DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900)), scope: .window,
        nodes: [bar, node(2, "AXWebArea", nil, page)] + buttons, seen: tools + 2)
    }
    #expect(!Whiteboards.isLoaded(snapshot(tools: 0)))
    #expect(Whiteboards.isLoaded(snapshot(tools: 20)))
  }

  /// A drawing in one corner of the picture's place is enough to page down; one beside it isn't.
  @Test func aDrawingWhereThePictureGoesIsNotClear() {
    let map = BusyMap(
      frame: CGRect(x: 0, y: 0, width: 100 * BusyMap.cell, height: 100 * BusyMap.cell), columns: 100, rows: 100,
      busy: (0..<10_000).map { $0 % 100 < 20 && $0 / 100 < 20 }, brightness: Array(repeating: 255, count: 10_000))
    func place(from column: CGFloat) -> CGRect {
      CGRect(x: column * BusyMap.cell, y: 10 * BusyMap.cell, width: 60 * BusyMap.cell, height: 60 * BusyMap.cell)
    }
    #expect(!SosiaToolHost.isClear(place(from: 10), in: map))
    #expect(SosiaToolHost.isClear(place(from: 30), in: map))
  }

  @Test func onlyWhiteboardsCountAsOpened() throws {
    #expect(Whiteboards.isBoard(try #require(URL(string: "https://excalidraw.com"))))
    #expect(!Whiteboards.isBoard(try #require(URL(string: "https://excalidraw.com.example.org"))))
  }
}
