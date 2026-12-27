import AXKit
import Brain
import CoreGraphics
import Speaker
import Synchronization
import Testing

@testable import Overlay
@testable import SosiaApp

/// Notes written in the reply (plan 54): what is said, what is shown, and what a cut does.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ReplyNoteTests {
  nonisolated final class Pieces: Sendable {
    let list = Mutex<[TagPiece]>([])
    var all: [TagPiece] { list.withLock { $0 } }
    var words: String {
      all.compactMap { if case .words(let words) = $0 { words } else { nil } }.joined()
    }
    func take(_ piece: TagPiece) -> Bool {
      list.withLock { $0.append(piece) }
      return piece != .cut
    }
  }

  // MARK: The conversation

  @Test func aNoteIsShownNeverSaidAndEndsWithAKnock() async {
    let pieces = Pieces()
    let rig = Rig(
      onNote: { pieces.take($0) },
      script: FakeBrain.replying("<no", "te name=\"tips\"># Tips\n- Fo", "ld it</no", "te>\n"))
    await rig.conversation.wake()
    rig.say("Put up a note with tips")
    await rig.until("the knock") { rig.playback.queued == Cue.done.samples.count }
    #expect(pieces.all.first == .open(["name": "tips"]) && pieces.all.last == .close)
    #expect(pieces.words == "# Tips\n- Fold it")
    #expect(rig.voice.all.isEmpty)
    #expect(!rig.lineTexts.contains { $0.contains("Tips") || $0.contains("<") })
    await rig.close()
  }

  @Test func wordsRoundANoteAreSaidWithASpaceBetween() async {
    let pieces = Pieces()
    let rig = Rig(
      onNote: { pieces.take($0) }, script: FakeBrain.replying("Here it is.<note>Five steps</note>Shall I start?"))
    await rig.conversation.wake()
    rig.say("Make a plan")
    await rig.until("the reply") {
      rig.voice.text.contains("start") && rig.lineTexts.last == "Here it is. Shall I start?"
    }
    #expect(!rig.voice.text.contains("Five"))
    await rig.close()
  }

  @Test func onScreenRepliesKeepTheNoteOutOfTheCaption() async {
    let pieces = Pieces()
    let rig = Rig(
      replies: ReplyModeSetting(.onScreen), onNote: { pieces.take($0) },
      script: FakeBrain.replying("<note>Five steps</note>", "Done."))
    await rig.conversation.wake()
    rig.say("Make a plan")
    await rig.until("the reply") { rig.reply == "Done." }
    #expect(!rig.replies.contains { $0?.text.contains("Five") == true })
    await rig.close()
  }

  /// A note before a tool in the same message, as a guided step writes it: it closes before the tool starts, and
  /// isn't dropped as talk between steps is.
  @Test func aNoteBetweenToolsShowsAndClosesAtTheNextTool() async {
    let pieces = Pieces()
    let rig = Rig(onNote: { pieces.take($0) }) { _, continuation in
      let look = ToolCall(id: "1", name: "ui_snapshot", arguments: [:])
      continuation.yield(.toolStarted(look, summary: "Looking"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.words("Now this.<note at=\"e3\">Click Record"))
      continuation.yield(
        .toolStarted(ToolCall(id: "2", name: SosiaToolHost.waitTool, arguments: [:]), summary: "Your turn"))
    }
    await rig.conversation.wake()
    rig.say("Show me how to record")
    await rig.until("the note") { pieces.all.last == .close }
    #expect(pieces.all == [.open(["at": "e3"]), .words("Click Record"), .close])
    #expect(rig.voice.all.isEmpty)
    await rig.close()
  }

  @Test(arguments: [true, false])
  func aCutReplyTakesItsUnfinishedNote(bySleep: Bool) async {
    let pieces = Pieces()
    let rig = Rig(onNote: { pieces.take($0) }) { input, continuation in
      if input.text.contains("note") {
        continuation.yield(.words("<note>Half of it"))
      } else {
        continuation.yield(.done(.completed))
      }
    }
    await rig.conversation.wake()
    rig.say("Put up a note")
    await rig.until("the note to start") { pieces.words == "Half of it" }
    if bySleep { await rig.conversation.sleep() } else { rig.say("Never mind that") }
    await rig.until("the cut") { pieces.all.last == .cut }
    #expect(!pieces.all.contains(.close))
    await rig.close()
  }

  @Test func aFailureTakesItsUnfinishedNote() async {
    let pieces = Pieces()
    let rig = Rig(onNote: { pieces.take($0) }) { _, continuation in
      continuation.yield(.words("<note>Half of it"))
      continuation.yield(.done(.failed("I can't reach Claude.")))
    }
    await rig.conversation.wake()
    rig.say("Put up a note")
    await rig.until("the cut") { pieces.all.last == .cut }
    await rig.until("the words") { rig.voice.text.contains("reach Claude") }
    await rig.close()
  }

  /// A reply that begins again after a refused step (plan 100) doesn't write on in the note it had open.
  @Test func aReplyThatBeginsAgainLeavesItsUnfinishedNote() async {
    let pieces = Pieces()
    let rig = Rig(onNote: { pieces.take($0) }) { _, continuation in
      continuation.yield(.words("<note>Half of it"))
      continuation.yield(.restarted)
      continuation.yield(.words("I couldn't do that one."))
      continuation.yield(.done(.completed))
    }
    await rig.conversation.wake()
    rig.say("Put up a note")
    await rig.until("the words") { rig.voice.text.contains("do that one") }
    #expect(pieces.all.last == .cut && pieces.words == "Half of it")
    await rig.close()
  }

  /// The user goes on talking before anything showed: the note waits with the rest of the reply.
  @Test func aNoteWaitsWhileTheUserSpeaks() async {
    let pieces = Pieces()
    let go = Mutex<AsyncStream<BrainEvent>.Continuation?>(nil)
    let rig = Rig(onNote: { pieces.take($0) }) { _, continuation in go.withLock { $0 = continuation } }
    await rig.conversation.wake()
    rig.say("Put up a note")
    await rig.until("the brain") { go.withLock { $0 != nil } }
    rig.listen.yield(.speechStarted(atMs: 0))
    await rig.until("hearing") { rig.phases.last == .hearing }
    go.withLock { $0 }?.yield(.words("<note>Tips</note>"))
    try? await Task.sleep(for: .milliseconds(40))
    #expect(pieces.all.isEmpty)
    // The speech came to nothing: the note goes on.
    rig.listen.yield(.speechIgnored(atMs: 0))
    go.withLock { $0 }?.yield(.done(.completed))
    await rig.until("the note") { pieces.all == [.open([:]), .words("Tips"), .close] }
    await rig.until("the knock") { rig.playback.queued == Cue.done.samples.count }
    await rig.close()
  }

  /// The cut lands between a note's last words and its end, which came together.
  @Test func aCutBetweenTheLastWordsAndTheEndTakesTheNote() async {
    let pieces = Pieces()
    let gate = Mutex(false)
    let rig = Rig(
      onNote: { piece in
        let shown = pieces.take(piece)
        if case .words = piece { while !gate.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(1)) } }
        return shown
      }, script: { _, continuation in continuation.yield(.words("<note>All of it</note>")) })
    await rig.conversation.wake()
    rig.say("Put up a note")
    await rig.until("the words") { pieces.words == "All of it" }
    await rig.conversation.sleep()
    #expect(pieces.all.last == .cut)
    gate.withLock { $0 = true }
    try? await Task.sleep(for: .milliseconds(30))
    #expect(pieces.all.last == .cut && !pieces.all.contains(.close))
    await rig.close()
  }

  /// A held note let go, then its reply superseded while its place is found: none of it comes after.
  @Test func aHeldNoteOfAnOldReplyNeverShows() async {
    let pieces = Pieces()
    let gate = Mutex(false)
    let go = Mutex<AsyncStream<BrainEvent>.Continuation?>(nil)
    let rig = Rig(
      onNote: { piece in
        let shown = pieces.take(piece)
        if case .open = piece { while !gate.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(1)) } }
        return shown
      }, script: { _, continuation in go.withLock { $0 = $0 ?? continuation } })
    await rig.conversation.wake()
    rig.say("Put up a note")
    await rig.until("the brain") { go.withLock { $0 != nil } }
    rig.listen.yield(.speechStarted(atMs: 0))
    await rig.until("hearing") { rig.phases.last == .hearing }
    go.withLock { $0 }?.yield(.words("<note>Old words</note>"))
    try? await Task.sleep(for: .milliseconds(30))
    rig.listen.yield(.speechIgnored(atMs: 0))
    await rig.until("the open") { !pieces.all.isEmpty }
    await rig.conversation.sleep()
    gate.withLock { $0 = true }
    try? await Task.sleep(for: .milliseconds(30))
    #expect(pieces.all == [.open([:]), .cut])
    await rig.close()
  }

  // MARK: The host

  private func write(_ rig: HostRig, _ pieces: TagPiece...) async -> [Bool] {
    var shown: [Bool] = []
    for piece in pieces { shown.append(await rig.host.replyNote(piece)) }
    return shown
  }

  @Test func theHostShowsANoteAsItComesAndTellsTheModelItsID() async {
    let rig = HostRig(answer: .confirmed)
    let shown = await write(
      rig, .open(["name": " tips ", "size": "small"]), .words("Fold "), .words("it"), .close)
    #expect(shown == [true, true, true, true])
    #expect(
      rig.shown.written.withLock { $0 } == [
        .start(nil, MarkTag(id: 1, name: "tips"), .small), .words(1, "Fold "), .words(1, "Fold it"), .end(1, "Fold it"),
      ])
    let next = await rig.call("clear_marks", [:])
    #expect(next.content == [.text("ok"), .text("ok: m1 (tips), the note in your reply")])
    // Said once.
    #expect(await rig.call("clear_marks", [:]).content == [.text("ok")])
    // Ids go on counting for the note tool.
    #expect(await rig.call("note", ["text": "Hi"]).firstText?.hasPrefix("ok: m2,") == true)
  }

  @Test func aControlThatIsNotThereCostsThePlaceNotTheNote() async {
    let rig = HostRig(answer: .confirmed)
    #expect(await write(rig, .open(["at": "e99"]), .words("Reply"), .close) == [true, true, true])
    #expect(rig.shown.written.withLock { $0.first } == .start(nil, MarkTag(id: 1), .medium))
    let next = await rig.call("clear_marks", [:])
    #expect(next.content.count == 2)
    if case .text(let words)? = next.content.last { #expect(words.contains("empty space: stale_id"), "\(words)") }
  }

  @Test func aNoteInTheReplyIsCutAt600Characters() async {
    let rig = HostRig(answer: .confirmed)
    _ = await write(rig, .open([:]))
    for _ in 0..<50 { _ = await write(rig, .words(String(repeating: "word ", count: 10))) }
    let longest = rig.shown.written.withLock { $0 }.map { if case .words(_, let text) = $0 { text.count } else { 0 } }
      .max()
    #expect(longest == NoteRequest.limit)
  }

  @Test func afterStopNothingShows() async {
    let rig = HostRig(answer: .confirmed)
    #expect(await write(rig, .open([:]), .words("Half ")) == [true, true])
    rig.stop.stop()
    #expect(await write(rig, .words("more"), .close) == [false, false])
    #expect(rig.shown.written.withLock { $0.last } == .cut(1))
    #expect(await write(rig, .open([:]), .words("again"), .close) == [false, false, false])
  }

  @Test func aCutNoteGoesAndAnEmptyOneIsNotTold() async {
    let rig = HostRig(answer: .confirmed)
    #expect(
      await write(rig, .open([:]), .words("Half "), .cut, .words("more"), .close) == [true, true, false, false, false])
    #expect(rig.shown.written.withLock { $0.last } == .cut(1))
    #expect(await write(rig, .open([:]), .close) == [true, false])
    rig.shown.awake.withLock { $0 = false }
    #expect(await write(rig, .open([:]), .words("Asleep")) == [false, false])
    #expect(await rig.call("clear_marks", [:]).content == [.text("ok")])
  }

  /// The owner taking the mouse pauses what Sosia does, not its answer.
  @Test func aTakeoverDoesNotLoseTheAnswer() async {
    let rig = HostRig(answer: .confirmed)
    _ = rig.stop.begin()
    _ = rig.stop.userInput()
    #expect(rig.stop.halted == .userTookOver)
    #expect(await write(rig, .open([:]), .words("It opens at nine"), .close) == [true, true, true])
  }

  @Test func theModelHearsWhatTheTagDoesNotTake() async {
    let rig = HostRig(answer: .confirmed)
    #expect(await write(rig, .open(["color": "red", "size": "30"]), .words("Hi"), .close) == [true, true, true])
    let next = await rig.call("clear_marks", [:])
    guard case .text(let words)? = next.content.last else { return }
    #expect(words.contains("doesn't take color") && words.contains("small, medium or large"))
  }

  /// The busy map is made as the turn starts and used by the turn's notes, until a step may change the screen.
  @Test(arguments: [nil, "press", "wait_for_user"])
  func theBusyMapIsMadeWhileTheModelThinks(step: String?) async {
    let map = BusyMap(
      frame: CGRect(x: 0, y: 0, width: 1440, height: 900), columns: 1, rows: 1, busy: [false], brightness: [200])
    let rig = HostRig(answer: .confirmed, map: map)
    let maps = { rig.seen.all.filter { $0 == "map" }.count }
    _ = await rig.host.newTurn()
    await untilTrue { maps() == 1 }
    if let step { _ = await rig.call(step == "press" ? "key" : step, step == "press" ? ["keys": "a"] : ["seconds": 1]) }
    _ = await write(rig, .open([:]), .words("Hi"), .close)
    _ = await rig.call("note", ["text": "Hi"])
    #expect(maps() == (step == nil ? 1 : 3))
  }

  /// With replies on screen, a step that has nothing after it gets a new map while the model thinks, so the reply
  /// after it opens as fast as one before any (plan 56).
  @Test func aReplyAfterAStepFindsItsRoomAhead() async {
    let map = BusyMap(
      frame: CGRect(x: 0, y: 0, width: 1440, height: 900), columns: 1, rows: 1, busy: [false], brightness: [200])
    for mode in [ReplyMode.onScreen, .spoken] {
      let rig = HostRig(answer: .confirmed, replies: ReplyModeSetting(mode), map: map)
      let readied = { rig.seen.all.filter { $0 == "ready" }.count }
      _ = await rig.host.newTurn()
      #expect(rig.host.screenHolds())
      _ = await rig.call("key", ["keys": "a"])
      _ = await rig.call("key", ["keys": "b"])
      #expect(!rig.host.screenHolds())
      try? await Task.sleep(for: .milliseconds(mode == .onScreen ? 0 : 450))
      if mode == .onScreen { await untilTrue { readied() == 1 } }
      #expect(readied() == (mode == .onScreen ? 1 : 0))
      #expect(rig.host.screenHolds() == (mode == .onScreen))
    }
  }

  /// Kept to one screen, Sosia doesn't look at the other, even to find room for a reply (plan 28).
  @Test func aScreenOffLimitsIsNotLookedAt() async {
    let displays = [
      DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900)),
      DisplayInfo(number: 2, id: 2, frame: CGRect(x: 1440, y: 0, width: 1440, height: 900)),
    ]
    let map = BusyMap(frame: displays[0].frame, columns: 1, rows: 1, busy: [false], brightness: [200])
    let rig = HostRig(
      answer: .confirmed, displays: displays, fence: ScreenFenceSetting(ScreenFence(id: 2, name: "Desk")), map: map)
    #expect(await rig.host.busyMap(of: displays[0].frame) == nil)
    #expect(rig.seen.all.isEmpty)
    #expect(await rig.host.busyMap(of: displays[1].frame) == map)
  }

  @Test func afterStopTheScreenIsNotLookedAt() async {
    let map = BusyMap(
      frame: CGRect(x: 0, y: 0, width: 1440, height: 900), columns: 1, rows: 1, busy: [false], brightness: [200])
    let rig = HostRig(answer: .confirmed, replies: ReplyModeSetting(.onScreen), map: map)
    _ = await rig.call("key", ["keys": "a"])
    rig.stop.stop()
    try? await Task.sleep(for: .milliseconds(450))
    #expect(!rig.seen.all.contains("map") && !rig.seen.all.contains("ready"))
  }

  private func untilTrue(_ condition: () -> Bool) async {
    for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(2)) }
  }
}
