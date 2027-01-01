import AXKit
import ApplicationServices
import Brain
import CoreGraphics
import Eyes
import Foundation
import Hands
import Overlay
import Safety
import Testing

@testable import SosiaApp

/// Pictures with curves (plan 97).
@Suite struct SketchingTests {
  static func request(_ arguments: JSONValue) throws -> PictureRequest {
    try PictureRequest(ToolArgs(arguments, known: ToolSchemas.argumentNames["sketch"] ?? []))
  }

  private static func close(_ a: CGPoint?, _ x: CGFloat, _ y: CGFloat) -> Bool {
    a.map { hypot($0.x - x, $0.y - y) < 0.01 } ?? false
  }

  // MARK: SVG paths

  @Test func everyCommandIsRead() throws {
    let square = try SVGPath("M10 10 h20 v20 H10 z")
    #expect(square.lines.count == 1 && square.lines[0].isClosed)
    #expect(square.lines[0].points.last == CGPoint(x: 10, y: 10) && square.lines[0].points.count == 5)
    // Pairs after a move are lines; a new move starts a new line; numbers may run together.
    let two = try SVGPath("m1,1 2-2.5.5.5L9 9M0 0l1 1")
    #expect(two.lines.map(\.points.count) == [4, 2])
    for path in ["M0 0C0 50 50 50 50 0S100-50 100 0", "M0 0Q25 50 50 0T100 0", "M0 0A50 50 0 0 1 100 0"] {
      #expect(Self.close(try SVGPath(path).lines[0].points.last, 100, 0), "\(path)")
    }
  }

  @Test func anArcIsRound() throws {
    // Half a circle of 50 round (50, 0), over the top: SVG's y goes down, and sweep 1 is clockwise on screen.
    let over = try SVGPath("M0 0A50 50 0 0 1 100 0").lines[0].points
    #expect(over.allSatisfy { abs(hypot($0.x - 50, $0.y) - 50) < 0.01 && $0.y < 0.01 })
    // The two halves models write a circle with, its flags touching what follows.
    let circle = try SVGPath("M163 182a9 9 0 1018 0a9 9 0 10-18 0Z").lines[0]
    #expect(circle.isClosed && circle.points.allSatisfy { abs(hypot($0.x - 172, $0.y - 182) - 9) < 0.01 })
  }

  @Test func aBadPathSaysWhy() {
    for path in ["", "10 10 L20 20", "L20 20", "M10", "M0 0 X5 5", "M0 0", "M0 0L1e9 0", "M0 0L1 1Z 4 4"] {
      #expect(throws: SVGPath.Bad.self, "\(path)") { try SVGPath(path) }
    }
  }

  // MARK: The request

  @Test func partsAreReadAndABadOneIsNamed() throws {
    let picture = try Self.request([
      "parts": [
        ["path": "M0 0L10 0L10 10Z", "fill": "#F2A7B0", "stroke": "none"], ["path": "M0 0L10 0"],
        ["text": "Hop", "at": [200, 380]],
      ], "because": "user",
    ])
    guard case .shape(let first) = picture.items[0], case .shape(let second) = picture.items[1] else {
      Issue.record("not shapes")
      return
    }
    #expect(first.ink == nil && first.fill?.hex == "#f2a7b0")
    #expect(second.ink == .black && second.fill == nil && second.width == 2)
    #expect(picture.words == "Hop")
    let bad = #expect(throws: ToolArgs.Bad.self) {
      try Self.request(["parts": [["path": "M0 0L10 0"], ["path": "nonsense"]], "because": "user"])
    }
    #expect(bad?.words.contains("part 2") == true)
    for part: JSONValue in [
      ["path": "M0 0L1 1", "stroke": "none"], ["text": "Hop"], ["text": "Hop", "at": [1, 1], "size": 1e19],
      ["text": "Hop", "at": [1e300, 1]], ["text": "Hop", "path": "M0 0L1 1", "at": [1, 1]],
    ] {
      #expect(throws: ToolArgs.Bad.self) { try Self.request(["parts": [part], "because": "user"]) }
    }
  }

  @Test func aPictureKeepsItsShapeInTheMiddleOfItsPlace() throws {
    let picture = try Self.request([
      "parts": [["path": "M0 0H400V400H0Z", "width": 4]], "because": "user",
    ])
    let items = picture.placed(in: CGRect(x: 100, y: 100, width: 400, height: 200))
    #expect(items.frame == CGRect(x: 200, y: 100, width: 200, height: 200))
    guard case .shape(let shape) = items[0] else { return }
    #expect(shape.width == 2)
    #expect(picture.middle(of: CGRect(x: 0, y: 0, width: 1000, height: 200)).height == 180)
  }

  // MARK: In the apps

  private static let area = CGRect(x: 0, y: 0, width: 800, height: 600)
  private static let spot = CGPoint(x: 64, y: 300)

  private static func ear(_ more: [String: JSONValue] = [:]) throws -> [PictureRequest.Item] {
    let part: [String: JSONValue] = ["path": "M0 100C0 0 60 0 60 100", "fill": "#ffc9c9"]
    return try request(["parts": [.object(part.merging(more) { $1 })], "box": [100, 100], "because": "user"])
      .placed(in: CGRect(x: 100, y: 100, width: 100, height: 100))
  }

  private static func elements(_ paste: String) throws -> [[String: Any]] {
    let scene = try #require(try JSONSerialization.jsonObject(with: Data(paste.utf8)) as? [String: Any])
    #expect(scene["type"] as? String == "excalidraw-api/clipboard")
    return try #require(scene["elements"] as? [[String: Any]])
  }

  /// Excalidraw fills only a closed line: without the closed one under it, an ear had no colour (research §3).
  @Test func anOpenLineWithAFillGetsAClosedOneUnderIt() throws {
    let elements = try Self.elements(PictureDrivers.excalidraw(try Self.ear(), zoom: 1))
    #expect(elements.map { $0["strokeColor"] as? String } == ["transparent", "#1c1c1e"])
    #expect(elements.map { $0["backgroundColor"] as? String } == ["#ffc9c9", "transparent"])
    let fill = try #require(elements[0]["points"] as? [[Double]])
    #expect(fill.first == fill.last)
    #expect(elements.map { $0["roughness"] as? Int } == [0, 1])
    #expect(elements.allSatisfy { ($0["groupIds"] as? [String]) == ["sosia-picture"] })
  }

  @Test func aZoomedCanvasGetsABiggerOrSmallerPaste() throws {
    let half = try Self.elements(PictureDrivers.excalidraw(try Self.ear(), zoom: 0.5))
    #expect(half[1]["width"] as? Double == 120 && half[1]["strokeWidth"] as? Double == 4)
    #expect(PictureDrivers.zoom(in: ["Undo", "80%", "Zoom: 90%"]) == 0.9)
    #expect(PictureDrivers.zoom(in: ["100%"]) == 1)
    #expect(PictureDrivers.zoom(in: ["Up 5% today", "0%"]) == nil)
    // Read off the picture.
    #expect(PictureDrivers.zoom(seen: ["- 100% +", "?"]) == 1)
    #expect(PictureDrivers.zoom(seen: ["65%"]) == 0.65)
    #expect(PictureDrivers.zoom(seen: ["100%", "50% of people"]) == nil)
    #expect(PictureDrivers.zoom(seen: ["12.5%", "Minus"]) == nil)
  }

  @Test func partsGoOnOneAtATimeUnlessTogetherOrTheZoomIsUnknown() throws {
    let items = try Self.ear() + Self.ear() + Self.ear()
    #expect(
      PictureDrivers.runs(items, in: ExcalidrawDriver(), opening: Self.spot, zoom: 1, together: false)?.count == 3)
    #expect(PictureDrivers.runs(items, in: ExcalidrawDriver(), opening: Self.spot, zoom: 1, together: true)?.count == 1)
    #expect(
      PictureDrivers.runs(items, in: ExcalidrawDriver(), opening: Self.spot, zoom: nil, together: false)?.count == 1)
    // A part's paste is centred on the pointer, so the pointer is on the middle of the part.
    let first = try #require(
      PictureDrivers.runs(items, in: ExcalidrawDriver(), opening: Self.spot, zoom: 1, together: false)?.first)
    // The menu in the middle of an empty Excalidraw is cleared away first, and never clicked.
    #expect(first.starts(with: ExcalidrawDriver().opening(at: Self.spot)))
    #expect(first.first == .click(Self.spot))
    #expect(first.contains { if case .move(let at) = $0 { hypot(at.x - 130, at.y - 162.5) < 0.6 } else { false } })
  }

  @Test func drawioGetsOnePasteOfPolygons() throws {
    let xml = PictureDrivers.drawio(try Self.ear(), in: CGRect(x: 0, y: 0, width: 260, height: 325), zoom: 1)
    #expect(xml.components(separatedBy: "mxgraph.basic.polygon").count == 3)
    #expect(xml.components(separatedBy: "polyline=1").count == 2)
    #expect(try XMLDocument(xmlString: xml).rootElement()?.name == "mxGraphModel")
  }

  @Test func theFirstBoxesOfADiagramClearTheMenuTooAndLaterOnesDoNot() throws {
    let ask: JSONValue = ["add": [["name": "top", "label": "Top"]], "because": "user"]
    let request = try DiagramRequest(ToolArgs(ask, known: ToolSchemas.argumentNames["diagram"] ?? []))
    let driver = ExcalidrawDriver()
    let first = try DiagramPlanner.plan(
      request, on: DiagramBoard(), area: Self.area, driver: driver, opening: Self.spot)
    #expect(first.gestures.starts(with: driver.opening(at: Self.spot)))
    #expect(first.aim == first.board["top"]?.centre)
    let ready = driver.opening(at: Self.spot).count
    #expect(first.board(after: ready)?.boxes.isEmpty == true)
    let more: JSONValue = ["add": [["name": "next", "label": "Next", "below": "top"]], "because": "user"]
    let next = try DiagramRequest(ToolArgs(more, known: ToolSchemas.argumentNames["diagram"] ?? []))
    let second = try DiagramPlanner.plan(next, on: first.board, area: Self.area, driver: driver)
    #expect(second.gestures.first == .click(try #require(second.board["next"]).centre))
  }

  /// The buttons in the middle of an empty Excalidraw; in one with a drawing there are none, so nothing extra is pressed.
  @Test func theMenuIsClearedByAPressWhereNothingIs() {
    func snapshot(_ frames: [CGRect]) -> UISnapshot {
      let app = AppInfo(pid: 1, bundleID: nil, name: "Browser")
      let nodes = frames.enumerated().map {
        UINode(id: ElementID($0.offset), axRole: "AXButton", frame: $0.element)
      }
      return UISnapshot(
        app: app, display: DisplayInfo(number: 1, id: 1, frame: Self.area), scope: .window, nodes: nodes,
        seen: nodes.count)
    }
    let menu = CGRect(x: 300, y: 330, width: 200, height: 40)
    let sidebar = CGRect(x: 0, y: 0, width: 100, height: 600)
    #expect(Whiteboards.spotBesideMenu(in: snapshot([menu]), area: Self.area) == Self.spot)
    #expect(Whiteboards.spotBesideMenu(in: snapshot([menu, sidebar]), area: Self.area) == CGPoint(x: 736, y: 300))
    #expect(Whiteboards.spotBesideMenu(in: snapshot([sidebar]), area: Self.area) == nil)
    #expect(Whiteboards.spotBesideMenu(in: snapshot([menu]), area: Self.area) { _ in false } == nil)
  }

  @Test func aBlockedStrokeComesBeforeOneThatAsks() {
    let verdicts: [RiskVerdict] = [
      .confirm(summary: "", button: "", reason: ""), .block(reason: ""), .allow,
    ]
    #expect(verdicts.map(SosiaToolHost.rank) == [1, 2, 0])
  }

  @Test func wordsTakeTheirRoom() throws {
    let picture = try Self.request(["parts": [["text": "Hop", "at": [200, 380], "size": 40]], "because": "user"])
    // As wide as Excalidraw makes them (plan 122), about their middle.
    let frame = picture.items[0].frame
    #expect(abs(frame.width - 68.4) < 0.1 && frame.height == 50 && frame.midX == 200 && frame.midY == 380)
  }

  /// A drawn eye stays round, however small, and a huge straight line costs no time.
  @Test(.timeLimit(.minutes(1))) func smallCurvesStayRoundAndLongLinesAreCheap() throws {
    let eye = try Self.request(["parts": [["path": "M198 200a2 2 0 1 0 4 0a2 2 0 1 0 -4 0Z"]], "because": "user"])
    guard case .shape(let shape) = eye.placed(in: CGRect(x: 0, y: 0, width: 400, height: 400))[0] else { return }
    #expect(shape.lines[0].points.count > 10)
    let line = "M0 0" + String(repeating: "C1 1 2 2 3 3", count: 300)
    let parts = JSONValue.array(Array(repeating: ["path": .string(line)], count: 80))
    let long = try Self.request(["parts": parts, "because": "user"])
    #expect(long.placed(in: CGRect(x: 0, y: 0, width: 400, height: 400)).count == 80)
  }

  @Test func thePencilWalksEachLineAndLeavesOutWords() throws {
    let picture = try Self.request([
      "parts": [["path": "M0 0H200V200Z"], ["text": "Hop", "at": [1, 1]]], "because": "user",
    ])
    let runs = PictureDrivers.pencil(picture.placed(in: CGRect(x: 0, y: 0, width: 400, height: 400)))
    #expect(runs.count == 1)
    guard case .stroke(let places) = runs[0][0] else {
      Issue.record("not a stroke")
      return
    }
    // Past where it began, so no gap is left where the ends meet.
    #expect(places.last == CGPoint(x: 12, y: 0) && places.count > 25)
  }

  // MARK: On the screen

  @Test func onTheScreenItIsOnePictureAndDrawnAnewUnderItsName() async throws {
    let rig = HostRig(answer: .confirmed)
    let rabbit: JSONValue = [
      "name": "rabbit", "how": "screen", "because": "user",
      "parts": [
        ["path": "M0 0L10 0L10 10Z", "fill": "red"], ["path": "M0 0L10 0"], ["text": "Hop", "at": [200, 380]],
      ],
    ]
    let first = await rig.call("sketch", rabbit)
    #expect(first.isError == false && first.firstText?.contains("“rabbit” (m1, m2)") == true)
    let drawn = rig.shown.drawings.withLock { $0 }
    guard case .picture(let parts)? = drawn.first?.shape else {
      Issue.record("not a picture")
      return
    }
    #expect(drawn.count == 1 && parts.count == 2 && drawn[0].sticky)
    #expect(rig.shown.writings.withLock { $0.map(\.text) } == ["Hop"])

    rig.shown.report.withLock {
      $0 = MarkReport(marks: [MarkSummary(id: 1, name: "rabbit", made: "picture", text: nil, ink: nil, sticky: true)])
    }
    _ = await rig.call("sketch", rabbit)
    #expect(rig.shown.changes.withLock { $0.last } == [MarkChange(.name("rabbit"), remove: true)])
  }

  @Test func laterPiecesJoinThePictureWhereItIs() async throws {
    let rig = HostRig(answer: .confirmed)
    let first: JSONValue = [
      "name": "rabbit", "piece": "first", "how": "screen", "box": [100, 100], "at": [100, 100, 200, 200],
      "because": "user", "parts": [["path": "M0 0L100 0L100 100Z", "fill": "red"]],
    ]
    let last: JSONValue = ["piece": "last", "because": "user", "parts": [["path": "M50 50L60 50"]]]
    #expect(await rig.call("sketch", first).firstText == SosiaToolHost.pieceDrawn)
    // Any other call waits until it is there.
    _ = await rig.call("pace", ["pace": "normal"])
    rig.shown.report.withLock {
      $0 = MarkReport(marks: [MarkSummary(id: 1, name: "rabbit", made: "picture", text: nil, ink: nil, sticky: true)])
    }
    #expect(await rig.call("sketch", last).firstText?.contains("“rabbit”") == true)
    let drawn = rig.shown.drawings.withLock { $0 }
    guard drawn.count == 2, case .picture(let body) = drawn[0].shape, case .picture(let eye) = drawn[1].shape else {
      Issue.record("not two pieces")
      return
    }
    // The same name and place, and the first piece stays.
    #expect(drawn[1].tag?.name == "rabbit")
    let (corner, start) = (try #require(body[0].lines[0].first), try #require(eye[0].lines[0].first))
    #expect(
      Self.close(
        start, corner.x + (body[0].lines[0][1].x - corner.x) / 2, corner.y + (body[0].lines[0][1].x - corner.x) / 2))
    #expect(rig.shown.changes.withLock { $0.allSatisfy(\.isEmpty) })

    let stray: JSONValue = ["name": "cat", "piece": "more", "because": "user", "parts": [["path": "M0 0L9 9"]]]
    #expect(await rig.call("sketch", stray).firstText?.contains("not_begun") == true)

    // A beginning that failed, or marks cleared away, leaves nothing to add to.
    for wrong: (String, JSONValue) in [
      ("sketch", ["piece": "first", "because": "user", "parts": [["path": "nonsense"]]]), ("clear_marks", [:]),
    ] {
      _ = await rig.call("sketch", first)
      _ = await rig.call(wrong.0, wrong.1)
      #expect(await rig.call("sketch", last).firstText?.contains("not_begun") == true)
    }
  }

  @Test func aPathIsADragOfItsOwn() async {
    let rig = HostRig(answer: .confirmed)
    for more: [String: JSONValue] in [["drag_to": [5, 5]], ["button": "right"], ["count": 2], ["modifiers": ["cmd"]]] {
      let start: [String: JSONValue] = ["x": 1, "y": 1, "path": [[9, 9], [20, 5]], "because": "user"]
      #expect(await rig.call("click", .object(start.merging(more) { $1 })).isError)
    }
  }
}
