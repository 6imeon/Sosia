import AXKit
import Brain
import Eyes
import Foundation
import Hands
import Overlay
import Safety
import Synchronization
import Testing

@testable import SosiaApp

@Suite struct ToolSchemaTests {
  @Test func thereAreFifteenToolsAndNoneTakesUnknownArguments() {
    let names = ToolSchemas.all.map(\.name)
    #expect(
      names == [
        "ui_snapshot", "ui_act", "open", "point", "highlight", "draw", "write", "clear_marks", "transcript",
        "ask_confirm", "screenshot", "click", "type", "key", "scroll",
      ])
    for spec in ToolSchemas.all {
      #expect(spec.inputSchema["additionalProperties"] == false, "\(spec.name)")
      #expect(spec.inputSchema["type"] == "object", "\(spec.name)")
    }
  }

  @Test func everyActingToolNeedsBecause() {
    for name in ["ui_act", "open", "click", "type", "key"] {
      let required = ToolSchemas.all.first { $0.name == name }?.inputSchema["required"]?.array ?? []
      #expect(required.contains("because"), "\(name)")
    }
    #expect(ToolSchemas.argumentNames["scroll"]?.contains("because") == false)
  }
}

@Suite struct ToolArgsTests {
  @Test func unknownArgumentsAndWrongTypesAreRefused() {
    #expect(throws: ToolArgs.Bad(words: "bad_args: unknown argument zzz")) {
      try ToolArgs(["zzz": 1], known: ["id"])
    }
    #expect(throws: ToolArgs.Bad(words: "bad_args: the arguments must be an object")) {
      try ToolArgs([1, 2], known: [])
    }
    let args = try? ToolArgs(
      ["id": "button", "x": 3, "count": 4, "because": "maybe"], known: ["id", "x", "count", "because"])
    #expect(throws: ToolArgs.Bad.self) { try args?.id() }
    #expect(throws: ToolArgs.Bad(words: "bad_args: give both x and y")) { try args?.point() }
    #expect(throws: ToolArgs.Bad.self) { try args?.int("count", in: 1...3, default: 1) }
    #expect(throws: ToolArgs.Bad(words: "bad_args: because must be user or screen")) { try args?.because() }
  }

  @Test func goodArgumentsRead() throws {
    let args = try ToolArgs(
      ["id": "e12", "x": 10, "y": 20.5, "because": "screen", "rect": [1, 2, 3, 4], "menu": ["File", "Save"]],
      known: ["id", "x", "y", "because", "rect", "menu", "count"])
    #expect(try args.id() == ElementID(12))
    #expect(try args.point() == CGPoint(x: 10, y: 20.5))
    #expect(try args.because() == .screen)
    #expect(try args.rect("rect") == CGRect(x: 1, y: 2, width: 3, height: 4))
    #expect(try args.strings("menu") == ["File", "Save"])
    #expect(try args.int("count", in: 1...3, default: 1) == 1)
    #expect(try ToolArgs(.null, known: []).has("id") == false)
  }

  @Test func pairsAndPointListsRead() throws {
    let args = try ToolArgs(
      ["from": [1, 2], "points": [[1, 2], [3, 4.5]], "short": [[1, 2]], "odd": [[1, 2], [3]]],
      known: ["from", "points", "short", "odd"])
    #expect(try args.pair("from") == CGPoint(x: 1, y: 2))
    #expect(try args.pairs("points", count: 2...50) == [CGPoint(x: 1, y: 2), CGPoint(x: 3, y: 4.5)])
    #expect(throws: ToolArgs.Bad.self) { try args.pairs("short", count: 2...50) }
    #expect(throws: ToolArgs.Bad.self) { try args.pairs("odd", count: 2...50) }
    #expect(try args.pairs("none", count: 2...50) == nil)
  }

  @Test func rectsNeedFourNumbersAndASize() throws {
    let args = try ToolArgs(["a": [1, 2, 3], "b": [1, 2, 0, 4], "c": [1, "2", 3, 4]], known: ["a", "b", "c"])
    #expect(throws: ToolArgs.Bad.self) { try args.rect("a") }
    #expect(throws: ToolArgs.Bad.self) { try args.rect("b") }
    #expect(throws: ToolArgs.Bad.self) { try args.rect("c") }
  }
}

nonisolated final class Asked: Sendable {
  let list = Mutex<[ConfirmRequest]>([])
}

/// What the overlay was asked to show.
nonisolated final class Shown: Sendable {
  let drawings = Mutex<[Drawing]>([])
  let writings = Mutex<[Writing]>([])
  let transcript = Mutex<[Bool]>([])
}

nonisolated final class Seen: Sendable {
  let list = Mutex<[String]>([])
  func add(_ item: String) { list.withLock { $0.append(item) } }
  var all: [String] { list.withLock { $0 } }
}

/// A host with no Hands and a confirm gate a test answers.
@MainActor
final class HostRig {
  let answer: ConfirmAnswer
  let broker: ConfirmBroker
  let host: SosiaToolHost
  let asked = Asked()
  let folder = FileManager.default.temporaryDirectory.appending(path: "sosia-tools-\(UUID().uuidString)")

  let stop = StopController()
  /// What the ghost pointer, the gate and the step did, in order.
  let seen = Seen()
  let shown = Shown()

  init(
    answer: ConfirmAnswer, moving: @escaping @MainActor @Sendable (StopController) -> Void = { _ in },
    confirmed: @escaping @Sendable () async -> Bool = { true }
  ) {
    self.answer = answer
    let holder = Mutex<ConfirmBroker?>(nil)
    let (asked, seen, stop, shown) = (asked, seen, stop, shown)
    let broker = ConfirmBroker(timeout: .seconds(5)) { request in
      guard let request else { return }
      asked.list.withLock { $0.append(request) }
      seen.add("ask")
      // The user answers a moment later, as a real one would.
      Task {
        try? await Task.sleep(for: .milliseconds(20))
        holder.withLock { $0 }?.answer(answer, to: request.id)
      }
    }
    holder.withLock { $0 = broker }
    self.broker = broker
    let ax = AXService()
    host = SosiaToolHost(
      parts: SosiaToolHost.Parts(
        ax: ax, snapshotter: Snapshotter(ax: ax), capture: ScreenCapture(excluded: { [] }), hands: nil,
        broker: broker, log: ActionLog(folder: folder), stop: stop, excluded: { Exclusions.defaults },
        userWords: { "" }, willAct: {}, canWatch: { true },
        screen: SosiaToolHost.Screen(
          point: { _, _ in }, highlight: { _, _, _ in }, clearMarks: {}, needs: { _ in },
          movePointer: { _ in
            seen.add("move")
            moving(stop)
          },
          click: { seen.add("press") },
          draw: { drawing in shown.drawings.withLock { $0.append(drawing) } },
          write: { writing in shown.writings.withLock { $0.append(writing) } },
          transcript: { show in shown.transcript.withLock { $0.append(show) } }),
        turnConfirmed: {
          seen.add("gate")
          return await confirmed()
        }, turnSeen: { seen.add("seen") }))
  }

  func call(_ name: String, _ arguments: JSONValue) async -> ToolResult {
    await host.call(ToolCall(id: "1", name: name, arguments: arguments))
  }

  deinit { try? FileManager.default.removeItem(at: folder) }
}

extension ToolResult {
  var firstText: String? {
    if case .text(let text)? = content.first { text } else { nil }
  }
}

@Suite(.timeLimit(.minutes(1)))
struct ToolHostTests {
  @Test func askConfirmWaitsForTheUsersAnswer() async {
    let yes = HostRig(answer: .confirmed)
    let confirmed = await yes.call("ask_confirm", ["summary": "Send the reply to Sam", "risk": "send"])
    #expect(confirmed.isError == false)
    #expect(confirmed.firstText?.hasPrefix("confirmed") == true)
    #expect(yes.asked.list.withLock { $0.map(\.button) } == ["Send"])

    let no = HostRig(answer: .cancelled)
    let cancelled = await no.call("ask_confirm", ["summary": "Delete the file", "risk": "delete"])
    #expect(cancelled.firstText?.hasPrefix("cancelled_by_user") == true)
  }

  @Test func nothingIsAskedAfterStopUntilTheNextTurn() async {
    let rig = HostRig(answer: .confirmed)
    rig.host.halt()
    let result = await rig.call("ask_confirm", ["summary": "Send the reply to Sam", "risk": "send"])
    #expect(result.firstText?.hasPrefix("stopped") == true)
    #expect(rig.asked.list.withLock { $0.isEmpty })
    rig.stop.resume()
    let again = await rig.call("ask_confirm", ["summary": "Send the reply to Sam", "risk": "send"])
    #expect(again.firstText?.hasPrefix("confirmed") == true)
  }

  @Test func anActionToConfirmIsCheckedBeforeTheUserIsAsked() async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call(
      "ask_confirm",
      [
        "summary": "Press Send", "risk": "send",
        "action": ["tool": "open", "args": ["app": "Mail", "because": "user"]],
      ])
    #expect(result.isError)
    #expect(result.firstText?.hasPrefix("bad_args: action.tool") == true)
    #expect(rig.asked.list.withLock { $0.isEmpty })
  }

  @Test func actingWithoutInputEventsSaysSo() async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("click", ["x": 10, "y": 10, "because": "user"])
    #expect(result.isError)
    #expect(result.firstText?.hasPrefix("unavailable") == true)
  }

  @Test func badCallsAreTheModelsToFix() async {
    let rig = HostRig(answer: .confirmed)
    #expect(await rig.call("format_disk", [:]).firstText == "unknown_tool: format_disk")
    let scope = await rig.call("ui_snapshot", ["scope": "everything"])
    #expect(scope.isError)
    #expect(scope.firstText?.hasPrefix("bad_args: scope must be one of") == true)
    #expect(await rig.call("point", [:]).firstText == "bad_args: give id, or x and y")
  }

  @Test func stepLabelsSayWhatIsHappening() async {
    let rig = HostRig(answer: .confirmed)
    let host = rig.host
    #expect(host.summary(for: ToolCall(id: "1", name: "open", arguments: ["app": "Mail"])) == "Opening Mail")
    #expect(
      host.summary(
        for: ToolCall(id: "1", name: "ui_act", arguments: ["action": "menu", "path": ["File", "Save"]]))
        == "Choosing File → Save")
    #expect(host.summary(for: ToolCall(id: "1", name: "key", arguments: ["keys": "cmd+n"])) == "Pressing cmd+n")
    #expect(host.summary(for: ToolCall(id: "1", name: "draw", arguments: ["shape": "arrow"])) == "Showing you")
    #expect(
      host.summary(for: ToolCall(id: "1", name: "transcript", arguments: ["show": true])) == "Opening the transcript")
    #expect(
      host.summary(for: ToolCall(id: "1", name: "transcript", arguments: ["show": false])) == "Closing the transcript")
  }
}

/// Drawing, writing and the transcript only touch Sosia's own overlay (draw-write-transcript.md §4).
@Suite(.timeLimit(.minutes(1)))
struct DrawWriteToolTests {
  @Test func theyRunBeforeTheTurnIsConfirmed() async {
    let rig = HostRig(answer: .confirmed, confirmed: { false })
    #expect(await rig.call("draw", ["shape": "circle", "x": 100, "y": 100]).isError == false)
    #expect(await rig.call("write", ["text": "Here", "x": 100, "y": 100]).isError == false)
    #expect(await rig.call("transcript", ["show": true]).isError == false)
    #expect(!rig.seen.all.contains("gate"))
    #expect(SosiaToolHost.readOnly.isSuperset(of: ["draw", "write", "transcript"]))
  }

  @Test func drawingsKeepTheirShapeInkAndLabel() async {
    let rig = HostRig(answer: .confirmed)
    let circle = await rig.call(
      "draw", ["shape": "circle", "x": 200, "y": 150, "color": "red", "label": "This one", "sticky": true])
    #expect(circle.firstText == "ok: drawn until cleared")
    let arrow = await rig.call("draw", ["shape": "arrow", "rect": [10, 10, 50, 20], "from": [300, 300]])
    #expect(arrow.firstText == "ok: drawn for 8 s")
    #expect(await rig.call("draw", ["shape": "line", "points": [[0, 0], [40, 40], [80, 0]]]).isError == false)

    let drawings = rig.shown.drawings.withLock { $0 }
    #expect(drawings.count == 3)
    guard drawings.count == 3 else { return }
    #expect(drawings[0].ink == .red)
    #expect(drawings[0].label == "This one")
    #expect(drawings[0].sticky)
    if case .circle(let box) = drawings[0].shape {
      #expect(box.size == CGSize(width: SosiaToolHost.pointMark, height: SosiaToolHost.pointMark))
    } else {
      Issue.record("not a circle")
    }
    if case .arrow(.rect(let rect), let tail?) = drawings[1].shape {
      // Model space may be scaled on a large display: the shape holds, not the size.
      #expect(abs(rect.width / rect.height - 2.5) < 0.01)
      #expect(tail.x > rect.maxX && tail.y > rect.maxY)
    } else {
      Issue.record("not an arrow at a rect with a tail")
    }
    #expect(drawings[1].ink == .blue)
    if case .line(let points) = drawings[2].shape { #expect(points.count == 3) } else { Issue.record("not a line") }
  }

  @Test func badDrawingsAreRefused() async {
    let rig = HostRig(answer: .confirmed)
    #expect(await rig.call("draw", ["x": 1, "y": 1]).firstText == "bad_args: shape is required")
    #expect(await rig.call("draw", ["shape": "circle"]).firstText == "bad_args: give id, rect, or x and y")
    #expect(await rig.call("draw", ["shape": "line", "points": [[1, 1]]]).isError)
    #expect(await rig.call("draw", ["shape": "tick", "x": 1, "y": 1, "color": "teal"]).isError)
    #expect(rig.shown.drawings.withLock { $0.isEmpty })
  }

  @Test func writingIsTrimmedSizedAndNeverEmpty() async {
    let rig = HostRig(answer: .confirmed)
    let done = await rig.call("write", ["text": "  Click here \n", "x": 50, "y": 60, "size": "large"])
    #expect(done.firstText == "ok: written for 15 s")
    #expect(await rig.call("write", ["text": "   ", "x": 50, "y": 60]).firstText == "bad_args: text is empty")
    #expect(await rig.call("write", ["text": "Hi"]).firstText == "bad_args: give id, or x and y")
    let writings = rig.shown.writings.withLock { $0 }
    #expect(writings.map(\.text) == ["Click here"])
    #expect(writings.first?.size == .large)
    #expect(writings.first?.ink == .blue)
  }

  @Test func afterStopNothingNewIsDrawnOrSwitched() async {
    let rig = HostRig(answer: .confirmed)
    rig.host.halt()
    #expect(await rig.call("draw", ["shape": "tick", "x": 10, "y": 10]).firstText?.hasPrefix("stopped") == true)
    #expect(await rig.call("transcript", ["show": true]).firstText?.hasPrefix("stopped") == true)
    #expect(await rig.call("clear_marks", [:]).isError == false)
    #expect(rig.shown.drawings.withLock { $0.isEmpty })
    #expect(rig.shown.transcript.withLock { $0.isEmpty })
  }

  @Test func coordinatesFarOffEveryScreenAreRefused() async {
    let rig = HostRig(answer: .confirmed)
    let arrow = await rig.call("draw", ["shape": "arrow", "x": 0, "y": 0, "from": [1e21, 0]])
    #expect(arrow.firstText == "bad_args: from is far off every screen")
    #expect(await rig.call("write", ["text": "Hi", "x": 1e9, "y": 0]).isError)
    #expect(await rig.call("draw", ["shape": "line", "points": [[0, 0], [0, -1e6]]]).isError)
    #expect(await rig.call("draw", ["shape": "circle", "rect": [0, 0, 1e7, 10]]).isError)
    #expect(rig.shown.drawings.withLock { $0.isEmpty })
  }

  @Test func theTranscriptToolShowsAndHides() async {
    let rig = HostRig(answer: .confirmed)
    #expect(await rig.call("transcript", ["show": true]).firstText == "ok: the transcript is showing")
    #expect(await rig.call("transcript", ["show": false]).firstText == "ok: the transcript is hidden")
    #expect(rig.shown.transcript.withLock { $0 } == [true, false])
    #expect(await rig.call("transcript", [:]).firstText == "bad_args: show is required")
    #expect(!TurnTiming.isSeen("transcript"))
    #expect(TurnTiming.isSeen("draw"))
  }

  @Test func theInksOfferedAreTheOverlays() {
    let spec = ToolSchemas.all.first { $0.name == "draw" }
    let offered = spec?.inputSchema["properties"]?["color"]?["enum"]?.array?.compactMap(\.string) ?? []
    #expect(offered == Ink.allCases.map(\.rawValue))
    let shapes = spec?.inputSchema["properties"]?["shape"]?["enum"]?.array?.compactMap(\.string) ?? []
    #expect(shapes == ["arrow", "circle", "underline", "tick", "cross", "line"])
  }
}

@Suite(.timeLimit(.minutes(1)))
struct ConfirmConversationTests {
  @Test func whileAStepWaitsForReturnSpeechNeitherApprovesNorStartsATurn() async {
    let heard = SpokenWords()
    let rig = Rig(heard: heard) { _, continuation in
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "ui_act", arguments: [:]), summary: "Pressing “Send”"))
    }
    await rig.conversation.wake()
    rig.say("Reply to Sam")
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Pressing “Send”")) }
    #expect(heard.all == "Reply to Sam")

    await rig.conversation.confirm(pending: "Press “Send” in Mail")
    await rig.until("waiting") { rig.updates.contains(.phase(.waiting, step: "Press “Send” in Mail")) }
    // The question is said once as it appears.
    let line = "Press Return to confirm"
    await rig.until("the question") { rig.voice.text.components(separatedBy: line).count == 2 }
    rig.listen.yield(.interrupted(atMs: 0))
    rig.say("yes")
    // A spoken "yes" only gets the same words again.
    await rig.until("the answer") { rig.voice.text.components(separatedBy: line).count == 3 }
    // In the transcript the answer goes under the user's "yes", on a line of its own.
    let yes = rig.lines.last { $0.source == .you && $0.text == "yes" }
    let answer = rig.lines.last { $0.source == .sosia }
    #expect((answer?.id ?? 0) > (yes?.id ?? .max))
    #expect(answer?.text == TalkWords.confirmByKey)
    #expect(rig.brain.inputs.count == 1)
    #expect(rig.brain.interrupts == 0)
    #expect(heard.all == "Reply to Sam")

    await rig.conversation.confirm(pending: nil)
    await rig.until("back to work") { rig.phases.last != .waiting }
    await rig.close()
  }

  @Test func sleepForgetsWhatWasSaid() async {
    let heard = SpokenWords()
    let rig = Rig(heard: heard, script: FakeBrain.replying("Done."))
    await rig.conversation.wake()
    rig.say("Open Notes")
    await rig.until("the turn") { heard.all == "Open Notes" }
    await rig.conversation.sleep()
    #expect(heard.all.isEmpty)
    await rig.close()
  }
}

/// The gate's order (edge-look.md §6.2): the pointer, then the question, then the press and the step; and a halt
/// while the pointer moves ends the step even if a new turn lifts it.
@Suite(.timeLimit(.minutes(1)))
struct GateOrderTests {
  static func step(
    _ tool: String, label: String, kind: ActionKind, presses: Bool, seen: Seen
  ) -> SosiaToolHost.Step {
    SosiaToolHost.Step(
      tool: tool, action: tool, kind: kind,
      facts: TargetFacts(bundleID: "com.apple.mail", appName: "Mail", role: "AXButton", label: label), app: nil,
      id: nil, frame: nil, because: .user, hashParts: [tool, label], typed: nil, aim: CGPoint(x: 40, y: 40),
      presses: presses
    ) { () throws(HandsError) in
      seen.add("run")
      return StepResult(via: .ax, changed: true, elapsed: .milliseconds(5))
    }
  }

  @Test func aStepThatFailsWhileRunningEndsItsBatch() async {
    let rig = HostRig(answer: .confirmed)
    let type = SosiaToolHost.Step(
      tool: "type", action: "type", kind: .element(verb: "type"),
      facts: TargetFacts(bundleID: "com.apple.mail", appName: "Mail", role: "AXTextArea", label: "Body"), app: nil,
      id: nil, frame: nil, because: .user, hashParts: ["type", "Body"], typed: nil, aim: nil, presses: false
    ) { () throws(HandsError) in
      throw .failed("the text didn't go in")
    }
    let result = await rig.host.perform(type, approved: false)
    #expect(result.isError)
    // The Send queued behind it must not run.
    #expect(result.endsBatch)
  }

  @Test func thePointerGoesFirstThenTheQuestionThenThePress() async {
    let rig = HostRig(answer: .confirmed)
    let send = Self.step("click", label: "Send", kind: .click(count: 1, button: "left"), presses: true, seen: rig.seen)
    _ = await rig.host.perform(send, approved: false)
    #expect(rig.seen.all == ["move", "ask", "press", "run"])
  }

  @Test func onlyAPressShowsTheRipple() async {
    let rig = HostRig(answer: .confirmed)
    let focus = Self.step("ui_act", label: "Subject", kind: .element(verb: "focus"), presses: false, seen: rig.seen)
    _ = await rig.host.perform(focus, approved: false)
    #expect(rig.seen.all == ["move", "run"])
  }

  @Test func aStopWhileThePointerMovesEndsTheStepEvenAfterANewTurn() async {
    // Stop, then the user wakes Sosia again before the pointer arrives.
    let rig = HostRig(answer: .confirmed) { stop in
      stop.stop()
      stop.resume()
    }
    let send = Self.step("click", label: "Send", kind: .click(count: 1, button: "left"), presses: true, seen: rig.seen)
    let result = await rig.host.perform(send, approved: false)
    #expect(result.firstText?.hasPrefix("stopped") == true)
    #expect(rig.seen.all == ["move"])
  }
}

/// Early start (SPEC §9): before the turn is confirmed, only tools that change nothing run.
struct EarlyStartTests {
  @Test func aSupersededTurnsActingToolDoesNothing() async {
    let rig = HostRig(answer: .confirmed, confirmed: { false })
    let result = await rig.call("key", ["keys": "cmd+a"])
    #expect(result.firstText == SosiaToolHost.superseded)
    #expect(result.endsBatch)
    #expect(rig.seen.all == ["gate"])
    let asked = await rig.call("ask_confirm", ["summary": "Send it"])
    #expect(asked.firstText == SosiaToolHost.superseded)
    #expect(rig.asked.list.withLock { $0.isEmpty })
  }

  @Test func lookingAndShowingDoNotWait() async {
    let rig = HostRig(answer: .confirmed, confirmed: { false })
    let result = await rig.call("clear_marks", [:])
    #expect(result.firstText == "ok")
    // Clearing the marks away isn't the first thing the user sees happen either.
    #expect(rig.seen.all.isEmpty)
  }

  @Test func aConfirmedTurnActs() async {
    let rig = HostRig(answer: .confirmed)
    _ = await rig.call("ask_confirm", ["summary": "Send it"])
    // Past the gate, the step is the turn's first visible action.
    #expect(rig.seen.all == ["gate", "seen", "ask"])
  }
}
