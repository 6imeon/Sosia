import AXKit
import Brain
import CoreGraphics
import Eyes
import Foundation
import Hands
import Overlay
import Safety
import Testing

@testable import SosiaApp

private let area = CGRect(x: 0, y: 0, width: 1400, height: 900)

private func box(_ name: String, _ label: String? = nil, at centre: CGPoint, color: BoxColor = .none) -> DiagramBox {
  let size = DiagramLayout.size
  return DiagramBox(
    name: name, label: label ?? name.capitalized, color: color, shape: .box,
    frame: CGRect(
      x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height))
}

private func board(_ boxes: [DiagramBox], links: [DiagramLink] = []) -> DiagramBoard {
  var board = DiagramBoard(pid: 1)
  for box in boxes { board.add(box) }
  for link in links { board.add(link) }
  return board
}

private func request(_ arguments: JSONValue) throws -> DiagramRequest {
  try DiagramRequest(ToolArgs(arguments, known: ToolSchemas.argumentNames["diagram"] ?? []))
}

@Suite struct DiagramLayoutTests {
  @Test func theFirstBoxGoesNearTheTopMiddle() throws {
    let frames = try DiagramLayout.place([.init(name: "a", place: .anywhere)], existing: [], area: area)
    #expect(frames["a"]?.midX == area.midX)
    #expect(frames["a"]?.minY == 180)
  }

  @Test func childrenAddedTogetherAreSpreadUnderTheirParent() throws {
    let parent = box("top", at: CGPoint(x: 700, y: 200))
    let frames = try DiagramLayout.place(
      ["a", "b", "c"].map { .init(name: $0, place: .beside(.below, of: "top")) },
      existing: [("top", parent.frame)], area: area)
    let a = try #require(frames["a"])
    let b = try #require(frames["b"])
    let c = try #require(frames["c"])
    #expect(b.midX == 700)
    #expect(abs(a.midX - 460) < 0.001)
    #expect(abs(c.midX - 940) < 0.001)
    #expect(a.minY == parent.frame.maxY + DiagramLayout.gap)
  }

  @Test func eachSideIsAcrossFromTheParent() {
    let parent = CGRect(x: 600, y: 400, width: 200, height: 70)
    #expect(DiagramLayout.frame(beside: parent, .below, offset: 0).minY == 530)
    #expect(DiagramLayout.frame(beside: parent, .above, offset: 0).maxY == 340)
    #expect(DiagramLayout.frame(beside: parent, .rightOf, offset: 0).minX == 860)
    #expect(DiagramLayout.frame(beside: parent, .leftOf, offset: 0).maxX == 540)
    #expect(DiagramLayout.frame(beside: parent, .rightOf, offset: 0).midY == parent.midY)
  }

  @Test func aTakenSlotIsSkippedForTheNearestFreeOne() throws {
    let parent = box("top", at: CGPoint(x: 700, y: 200))
    let first = DiagramLayout.frame(beside: parent.frame, .below, offset: 0)
    let frames = try DiagramLayout.place(
      [.init(name: "b", place: .beside(.below, of: "top"))], existing: [("top", parent.frame), ("a", first)],
      area: area)
    let placed = try #require(frames["b"])
    #expect(!placed.intersects(first))
    #expect(DiagramLayout.isFree(placed, among: [("a", first)]))
    #expect(abs(placed.midX - 700) <= DiagramLayout.size.width + DiagramLayout.spacing)
  }

  @Test func childrenAddedOneAtATimeGoAlongTheRowInTurn() throws {
    let parent = box("top", at: CGPoint(x: 700, y: 200))
    var existing: [(name: String, frame: CGRect)] = [("top", parent.frame)]
    for name in ["a", "b", "c"] {
      let frames = try DiagramLayout.place(
        [.init(name: name, place: .beside(.below, of: "top"))], existing: existing, area: area)
      existing.append((name, try #require(frames[name])))
    }
    let step = DiagramLayout.size.width + DiagramLayout.spacing
    #expect(existing.dropFirst().map(\.frame.midX) == [700, 700 + step, 700 + 2 * step])
  }

  @Test func aTakenPointMovesToTheNearestFreePlaceInItsRow() throws {
    let there = box("there", at: CGPoint(x: 700, y: 400))
    let frames = try DiagramLayout.place(
      [.init(name: "new", place: .at(CGPoint(x: 710, y: 400)))], existing: [("there", there.frame)], area: area)
    let placed = try #require(frames["new"])
    #expect(DiagramLayout.isFree(placed, among: [("there", there.frame)]))
    #expect(placed.midY == 400)
    #expect(placed.midX == 710 + DiagramLayout.size.width + DiagramLayout.spacing)
  }

  @Test func laterBoxesWithNoPlaceGoRightOfTheLast() throws {
    let first = box("first", at: CGPoint(x: 400, y: 300))
    let frames = try DiagramLayout.place(
      [.init(name: "next", place: .anywhere)], existing: [("first", first.frame)], area: area)
    #expect(frames["next"]?.minX == first.frame.maxX + DiagramLayout.gap)
    #expect(frames["next"]?.midY == 300)
  }

  @Test func aBoxOffTheCanvasHasNoRoom() {
    let parent = box("top", at: CGPoint(x: 700, y: 830))
    #expect(throws: DiagramLayout.NoRoom(name: "a")) {
      try DiagramLayout.place(
        [.init(name: "a", place: .beside(.below, of: "top"))], existing: [("top", parent.frame)], area: area)
    }
  }
}

@Suite struct LabelSpotterTests {
  @Test func aLabelIsFoundOnOneLineOrWrapped() {
    let seen = [
      SeenText("Speed", CGRect(x: 100, y: 100, width: 50, height: 20)),
      SeenText("Audio", CGRect(x: 400, y: 100, width: 50, height: 20)),
      SeenText("understanding", CGRect(x: 370, y: 124, width: 110, height: 20)),
    ]
    #expect(LabelSpotter.find("Speed", in: seen, near: .zero)?.midX == 125)
    let wrapped = LabelSpotter.find("Audio understanding", in: seen, near: .zero)
    #expect(wrapped == CGRect(x: 370, y: 100, width: 110, height: 44))
  }

  @Test func aSmallMisreadingStillMatchesButAnotherWordDoesnt() {
    let seen = [SeenText("Vide0 understandlng", CGRect(x: 0, y: 0, width: 150, height: 20))]
    #expect(LabelSpotter.find("Video understanding", in: seen, near: .zero) != nil)
    #expect(LabelSpotter.find("Network", in: seen, near: .zero) == nil)
    #expect(LabelSpotter.find("Speed", in: [SeenText("Speed test", .zero)], near: .zero) == nil)
  }

  @Test func ofTwoMatchesTheNearerWins() {
    let seen = [
      SeenText("Client", CGRect(x: 0, y: 0, width: 50, height: 20)),
      SeenText("Client", CGRect(x: 800, y: 500, width: 50, height: 20)),
    ]
    #expect(LabelSpotter.find("client", in: seen, near: CGPoint(x: 790, y: 480))?.minX == 800)
  }

  @Test func aShortLabelMustBeReadExactly() {
    let seen = [SeenText("Apl", CGRect(x: 0, y: 0, width: 30, height: 20))]
    #expect(LabelSpotter.find("API", in: seen, near: .zero) == nil)
    #expect(LabelSpotter.find("Apl", in: seen, near: .zero) != nil)
  }

  @Test func aLabelFarFromWhereItWasIsAnotherBox() {
    let seen = [SeenText("Database", CGRect(x: 1200, y: 800, width: 80, height: 20))]
    #expect(LabelSpotter.find("Database", in: seen, near: .zero) == nil)
    #expect(LabelSpotter.find("Database", in: seen, near: CGPoint(x: 1000, y: 700)) != nil)
  }

  @Test func anExactReadingBeatsACloseOneNearer() {
    let seen = [
      SeenText("Servers", CGRect(x: 0, y: 0, width: 60, height: 20)),
      SeenText("Server", CGRect(x: 400, y: 0, width: 60, height: 20)),
    ]
    #expect(LabelSpotter.find("Server", in: seen, near: .zero)?.minX == 400)
  }
}

@Suite struct DiagramBoardTests {
  @Test func boxesFoundOnScreenMoveAndTheRestFollow() {
    let start = board([box("a", at: CGPoint(x: 200, y: 200)), box("b", at: CGPoint(x: 600, y: 200))])
    // The user panned 100 points right and 50 down; only A was looked for.
    let seen = [SeenText("A", CGRect(x: 290, y: 240, width: 20, height: 20))]
    let found = start.refound(["a"], in: seen)
    #expect(found["a"]?.centre == CGPoint(x: 300, y: 250))
    #expect(found["b"]?.centre == CGPoint(x: 700, y: 250))
  }

  @Test func nothingReadLeavesTheBoardAsItWas() {
    let start = board([box("a", at: CGPoint(x: 200, y: 200))])
    #expect(start.refound(["a"], in: []) == start)
  }

  let pair = board(
    [box("a", "Congress", at: CGPoint(x: 200, y: 200)), box("b", "President", at: CGPoint(x: 600, y: 200))],
    links: [DiagramLink(from: "a", to: "b")])
  let congress = SeenText("Congress", CGRect(x: 160, y: 190, width: 80, height: 20))
  let other = SeenText("Something else", CGRect(x: 160, y: 190, width: 80, height: 20))

  @Test func boxesReadNearWhereTheyWereAreShown() {
    #expect(pair.presence(in: [congress, other], afterClearKeys: false) == .shown(["a"]))
    // A label read wins over ⌘A then Delete: whatever was cleared, the drawing is still there.
    #expect(pair.presence(in: [congress], afterClearKeys: true) == .shown(["a"]))
  }

  @Test func textButNoLabelAnywhereMeansTheDrawingWasTakenAway() {
    #expect(pair.presence(in: [other], afterClearKeys: false) == .gone)
    let empty = pair.emptied()
    #expect(empty.boxes.isEmpty && empty.isFor(pid: 1, surface: ""))
  }

  @Test func readingNothingProvesNothingUnlessSosiaClearedTheApp() {
    // Labels too small to read give an empty reading as well (zoomed right out).
    #expect(pair.presence(in: [], afterClearKeys: false) == .unknown)
    #expect(pair.presence(in: nil, afterClearKeys: false) == .unknown)
    #expect(pair.presence(in: [], afterClearKeys: true) == .gone)
    #expect(pair.presence(in: nil, afterClearKeys: true) == .gone)
    #expect(DiagramBoard(pid: 1).presence(in: [], afterClearKeys: true) == .unknown)
  }

  @Test func aLabelFarAwayMeansThePageMovedNotThatItWasCleared() {
    let far = SeenText("Congress", CGRect(x: 1960, y: 1190, width: 80, height: 20))
    #expect(pair.presence(in: [far, other], afterClearKeys: false) == .unknown)
  }

  @Test func keepingForgetsTheRestWithTheirLinks() {
    let kept = pair.keeping(["a"])
    #expect(kept.boxes.map(\.name) == ["a"])
    #expect(kept.links.isEmpty)
    #expect(pair.labels == ["Congress", "President"])
  }

  @Test func selectAllThenDeleteClearsEverything() {
    let delete = KeyChord("delete")
    #expect(Whiteboards.clearsAll(Whiteboards.selectAll, then: delete))
    #expect(Whiteboards.clearsAll(Whiteboards.selectAll, then: KeyChord("forwarddelete")))
    #expect(!Whiteboards.clearsAll(nil, then: delete))
    #expect(!Whiteboards.clearsAll(KeyChord("a"), then: delete))
    #expect(!Whiteboards.clearsAll(Whiteboards.selectAll, then: KeyChord("c", [.cmd])))
    #expect(!Whiteboards.clearsAll(Whiteboards.selectAll, then: KeyChord("delete", [.cmd])))
  }

  @Test func aLinkJoinsTwoBoxesEitherWayRound() {
    let diagram = board(
      [box("a", at: .zero), box("b", at: CGPoint(x: 0, y: 200))], links: [DiagramLink(from: "a", to: "b")])
    #expect(diagram.joined("b", "a"))
    #expect(!diagram.joined("a", "c"))
  }

  @Test func removingABoxTakesItsLinks() {
    var diagram = board(
      [box("a", at: .zero), box("b", at: CGPoint(x: 0, y: 200)), box("c", at: CGPoint(x: 300, y: 200))],
      links: [DiagramLink(from: "a", to: "b"), DiagramLink(from: "a", to: "c")])
    diagram.remove("b")
    #expect(diagram.links == [DiagramLink(from: "a", to: "c")])
    #expect(diagram.render(in: "Excalidraw") == "Diagram in Excalidraw: a “A”; c “C”. Links: a → c.")
  }
}

@Suite struct DiagramRequestTests {
  @Test func namesAreHandlesAndLabelsOneLine() throws {
    let parsed = try request([
      "add": [["name": "Audio Understanding", "label": "Audio\nunderstanding", "below": "Skydive", "color": "blue"]],
      "because": "user",
    ])
    #expect(
      parsed.adds == [
        .init(
          name: "audio_understanding", label: "Audio understanding", color: .blue, shape: .box,
          place: .beside(.below, of: "skydive"))
      ])
  }

  /// A drawing stopped part-way says what landed, so the model finishes it rather than undoing it all.
  @Test func aStoppedDrawingSaysWhatLandedAndHowToFinish() {
    let words = SosiaToolHost.drawingStopped(
      "moved: a place Sosia was about to press is no longer on the whiteboard, so it stopped there",
      drawn: "Diagram in Excalidraw: congress “Congress”.")
    #expect(words.hasPrefix("moved: "))
    #expect(words.contains("Diagram in Excalidraw: congress “Congress”."))
    #expect(words.contains("call diagram again with only the boxes and links not listed"))
  }

  @Test func theLabelsAreThoseTheCallWrites() throws {
    let parsed = try request([
      "add": [["name": "new", "label": "New", "below": "top"]],
      "link": [["from": "new", "to": "old"]],
      "change": [["name": "top", "color": "red"]],
      "because": "user",
    ])
    #expect(parsed.labels() == "New")
  }

  @Test func labelsSosiaWroteBeforeAreNotFromTheScreen() throws {
    let parsed = try request([
      "clear": true, "add": [["name": "a", "label": "Congress"], ["name": "b", "label": "Courts"]],
      "because": "user",
    ])
    #expect(parsed.labels(besides: ["Congress"]) == "Courts")
  }

  @Test func aPointIsMovedOntoItsDisplay() throws {
    let right = DisplayInfo(number: 2, id: 2, frame: CGRect(x: 1512, y: 0, width: 1512, height: 982))
    let parsed = try request(["add": [["name": "a", "label": "A", "at": [100, 50]]], "because": "user"])
    #expect(parsed.onScreen(right).adds.first?.place == .at(CGPoint(x: 1612, y: 50)))
  }

  @Test func aBoxHasOnePlaceAndACallDoesSomething() {
    #expect(throws: ToolArgs.Bad.self) {
      try request(["add": [["name": "a", "label": "A", "below": "b", "right_of": "c"]], "because": "user"])
    }
    #expect(throws: ToolArgs.Bad.self) { try request(["because": "user"]) }
    #expect(throws: ToolArgs.Bad.self) { try request(["change": [["name": "a"]], "because": "user"]) }
    #expect(throws: ToolArgs.Bad.self) { try request(["remove": ["no good!"], "because": "user"]) }
  }

  @Test func clearGoesAloneOrWithNewBoxesOnly() throws {
    #expect(try request(["clear": true, "because": "user"]).clear)
    #expect(throws: ToolArgs.Bad.self) {
      try request(["clear": true, "change": [["name": "a", "color": "red"]], "because": "user"])
    }
    #expect(throws: ToolArgs.Bad.self) { try request(["clear": true, "remove": ["a"], "because": "user"]) }
  }

  @Test func aWholeDiagramFitsInOneCall() throws {
    let boxes: [JSONValue] = (0..<DiagramRequest.addLimit).map { ["name": .string("b\($0)"), "label": "B"] }
    #expect(try request(["add": .array(boxes), "because": "user"]).adds.count == DiagramRequest.addLimit)
    let links: [JSONValue] = (0..<DiagramRequest.linkLimit).map {
      ["from": .string("a\($0)"), "to": .string("b\($0)")]
    }
    #expect(try request(["link": .array(links), "because": "user"]).links.count == DiagramRequest.linkLimit)
    let names: [JSONValue] = (0...DiagramRequest.changeLimit).map { .string("b\($0)") }
    #expect(throws: ToolArgs.Bad.self) { try request(["remove": .array(names), "because": "user"]) }
    #expect(
      try request(["remove": .array(Array(names.dropLast())), "because": "user"]).removes.count
        == DiagramRequest.changeLimit)
  }
}

@Suite struct DiagramPlannerTests {
  let driver = ExcalidrawDriver()
  let top = box("skydive", "Skydive", at: CGPoint(x: 700, y: 200), color: .yellow)

  let children =
    [
      "add": [
        ["name": "speed", "label": "Speed", "below": "skydive"],
        ["name": "audio", "label": "Audio understanding", "below": "skydive"],
      ],
      "link": [["from": "speed", "to": "audio"], ["from": "skydive", "to": "speed"]],
      "because": "user",
    ] as JSONValue

  @Test func inExcalidrawEachBoxGoesOnThenItsArrows() throws {
    let plan = try DiagramPlanner.plan(try request(children), on: board([top]), area: area, driver: driver)
    // Box, its arrow from the box above, the next box, its arrow from the first: as a person draws it (plan 39).
    let order: [String] = plan.gestures.compactMap { gesture in
      switch gesture {
      case .paste: "box"
      case .drag: "arrow"
      default: nil
      }
    }
    #expect(order == ["box", "arrow", "box", "arrow"])
    #expect(plan.board.links.count == 2)
    #expect(plan.board["speed"]?.frame.minY == top.frame.maxY + DiagramLayout.gap)
    let aim = try #require(plan.aim)
    #expect(aim.y == plan.board["speed"]?.centre.y)
    // Each box is done before the next goes on, so a run stopped part-way knows what it drew.
    let firstArrow = try #require(plan.gestures.firstIndex { if case .drag = $0 { true } else { false } })
    #expect(plan.board(after: firstArrow)?["speed"] != nil)
    #expect(plan.board(after: firstArrow)?["audio"] == nil)
  }

  @Test func inDrawioChildrenAndTheirArrowsArePastedInOneGo() throws {
    let plan = try DiagramPlanner.plan(try request(children), on: board([top]), area: area, driver: DrawioDriver())
    let pastes = plan.gestures.compactMap { if case .paste(let text) = $0 { text } else { nil } }
    #expect(pastes.count == 1)
    // The arrow to the box already drawn is dragged from its connection arrow.
    #expect(plan.gestures.contains { if case .drag = $0 { true } else { false } })
    #expect(plan.board.links.count == 2)
  }

  @Test func clearTakesAwayOnlyWhatSosiaDrewThenDrawsAfresh() throws {
    let child = box("speed", at: CGPoint(x: 700, y: 400))
    let start = board([top, child], links: [DiagramLink(from: "skydive", to: "speed")])
    let again = try request([
      "clear": true,
      "add": [
        ["name": "skydive", "label": "Skydive"],
        [
          "name": "speed", "label": "Speed",
          "below": "skydive",
        ],
      ], "link": [["from": "skydive", "to": "speed"]], "because": "user",
    ])
    let plan = try DiagramPlanner.plan(again, on: start, area: area, driver: driver)
    // The arrow is clicked away, then each box, before anything new goes on; never select all.
    #expect(
      Array(plan.gestures.prefix(6)) == [
        .click(CGPoint(x: 700, y: 300)), .keys([Whiteboards.delete]), .click(top.centre),
        .keys([Whiteboards.delete]), .click(child.centre), .keys([Whiteboards.delete]),
      ])
    #expect(!plan.gestures.contains(.keys([Whiteboards.selectAll])))
    #expect(plan.board.boxes.map(\.name) == ["skydive", "speed"])
    #expect(plan.board.links == [DiagramLink(from: "skydive", to: "speed")])
  }

  @Test func aChangeToAMissingNameChangesNothing() throws {
    let start = board([top])
    let change = try request(["change": [["name": "speed", "color": "red"]], "because": "user"])
    #expect(throws: DiagramPlanner.Refused.self) {
      try DiagramPlanner.plan(change, on: start, area: area, driver: driver)
    }
    let link = try request(["link": [["from": "skydive", "to": "nowhere"]], "because": "user"])
    #expect(throws: DiagramPlanner.Refused.self) {
      try DiagramPlanner.plan(link, on: start, area: area, driver: driver)
    }
    let again = try request(["add": [["name": "skydive", "label": "Again"]], "because": "user"])
    #expect(throws: DiagramPlanner.Refused.self) {
      try DiagramPlanner.plan(again, on: start, area: area, driver: driver)
    }
  }

  @Test func aRecolourAndARelabelEditTheBoxInPlace() throws {
    let change = try request(["change": [["name": "skydive", "color": "green", "label": "Sky"]], "because": "user"])
    let plan = try DiagramPlanner.plan(change, on: board([top]), area: area, driver: driver)
    #expect(plan.board["skydive"]?.color == .green)
    #expect(plan.board["skydive"]?.label == "Sky")
    #expect(plan.gestures.contains(.keys([KeyChord("z")])))
    #expect(plan.gestures.contains(.type("Sky")))
    #expect(!plan.gestures.contains { if case .paste = $0 { true } else { false } })
  }

  @Test func aChildListedBeforeItsParentIsPlacedAfterIt() throws {
    let added = try request([
      "add": [
        ["name": "leaf", "label": "Leaf", "below": "branch"],
        ["name": "branch", "label": "Branch", "below": "skydive"],
      ],
      "because": "user",
    ])
    let plan = try DiagramPlanner.plan(added, on: board([top]), area: area, driver: driver)
    let branch = try #require(plan.board["branch"])
    #expect(plan.board["leaf"]?.frame.minY == branch.frame.maxY + DiagramLayout.gap)
    let loop = try request([
      "add": [["name": "a", "label": "A", "below": "b"], ["name": "b", "label": "B", "below": "a"]],
      "because": "user",
    ])
    #expect(throws: DiagramPlanner.Refused.self) {
      try DiagramPlanner.plan(loop, on: board([top]), area: area, driver: driver)
    }
  }

  @Test func aLinkIsDrawnOnce() throws {
    let child = box("speed", at: CGPoint(x: 700, y: 400))
    let start = board([top, child], links: [DiagramLink(from: "skydive", to: "speed")])
    let again = try request(["link": [["from": "speed", "to": "skydive"]], "because": "user"])
    #expect(throws: DiagramPlanner.Refused.self) {
      try DiagramPlanner.plan(again, on: start, area: area, driver: driver)
    }
    let twice = try request([
      "add": [["name": "a", "label": "A", "below": "skydive"]],
      "link": [["from": "skydive", "to": "a"], ["from": "a", "to": "skydive"]],
      "because": "user",
    ])
    #expect(throws: DiagramPlanner.Refused.self) {
      try DiagramPlanner.plan(twice, on: board([top]), area: area, driver: driver)
    }
  }

  @Test func aRunStoppedPartWayKeepsWhatItDrew() throws {
    let child = box("speed", at: CGPoint(x: 700, y: 400))
    let start = board([top, child], links: [DiagramLink(from: "skydive", to: "speed")])
    let edit = try request([
      "remove": ["speed"], "change": [["name": "skydive", "color": "red"]], "because": "user",
    ])
    let plan = try DiagramPlanner.plan(edit, on: start, area: area, driver: driver)
    #expect(plan.board(after: 0) == start)
    // The arrow's two gestures, then the box's two: after three, only the arrow is gone.
    #expect(plan.board(after: 3)?.links.isEmpty == true)
    #expect(plan.board(after: 3)?["speed"] != nil)
    #expect(plan.board(after: 4)?["speed"] == nil)
    #expect(plan.board(after: 4)?["skydive"]?.color == .yellow)
    #expect(plan.board(after: plan.gestures.count) == plan.board)
  }

  @Test func removingABoxClicksItsArrowsAwayFirst() throws {
    let child = box("speed", at: CGPoint(x: 700, y: 400))
    let start = board([top, child], links: [DiagramLink(from: "skydive", to: "speed")])
    let plan = try DiagramPlanner.plan(
      try request(["remove": ["speed"], "because": "user"]), on: start, area: area, driver: driver)
    #expect(
      plan.gestures == [
        .click(CGPoint(x: 700, y: 300)), .keys([Whiteboards.delete]), .click(child.centre), .keys([Whiteboards.delete]),
      ])
    #expect(plan.board.links.isEmpty)
    #expect(plan.board["speed"] == nil)
  }
}

@Suite struct ExcalidrawDriverTests {
  @Test func arrowsRunFromEdgeToEdge() {
    var driver = ExcalidrawDriver()
    let (left, right) = (box("a", at: CGPoint(x: 400, y: 300)), box("b", at: CGPoint(x: 800, y: 300)))
    let link = DiagramLink(from: "a", to: "b")
    func drag() -> Gesture? {
      driver.link(link, from: left, to: right, spot: left.halfway(to: right)).first { !$0.points.isEmpty }
    }
    // The boxes may be any size when the zoom isn't known, so only the middles are sure.
    #expect(drag() == .drag(from: left.centre, to: right.centre))
    driver.zoom = 1
    #expect(drag() == .drag(from: CGPoint(x: 507, y: 300), to: CGPoint(x: 693, y: 300)))
    driver.zoom = 0.5
    // What is drawn is sized for the zoom, so only the gap is smaller.
    #expect(drag() == .drag(from: CGPoint(x: 504, y: 300), to: CGPoint(x: 696, y: 300)))
  }

  /// The owner's diagram went on at 270% squashed together, and at 10% as specks (plan 100).
  @Test func aDiagramLooksTheSameAtAnyZoom() {
    let boxes = [box("a", at: CGPoint(x: 400, y: 300)), box("b", at: CGPoint(x: 800, y: 300))]
    let links = [DiagramLink(from: "a", to: "b", label: "then")]
    let words = ExcalidrawDriver.skeleton(boxes, links: links, zoom: 0.1)
    for part in [
      #""width":2000"#, #""height":700"#, #""x":4000"#, #""fontSize":200"#, #""strokeWidth":20"#, "[4000,0]",
    ] {
      #expect(words.contains(part), "\(part)")
    }
    let xml = DrawioDriver.model(boxes, links: links, zoom: 2)
    for part in [#"width="100""#, #"height="35""#, #"x="200""#, "fontSize=6;strokeWidth=0.5;"] {
      #expect(xml.contains(part), "\(part)")
    }
    // Far in or out, one paste with its arrows in it: a hand-drawn arrow can't be sized.
    var driver = ExcalidrawDriver()
    #expect(driver.drawsOneAtATime)
    driver.zoom = 0.1
    #expect(!driver.drawsOneAtATime)
  }

  @Test func boxesAreFoundAgainAfterAZoom() {
    var board = DiagramBoard(pid: 1, surface: "Excalidraw")
    board.add(box("speed", "Speed", at: CGPoint(x: 1000, y: 500)))
    let half = board.zoomed(to: 0.5, around: CGPoint(x: 800, y: 500))
    #expect(half["speed"]?.frame == CGRect(x: 850, y: 482.5, width: 100, height: 35))
    #expect(half.zoomed(to: 1, around: CGPoint(x: 800, y: 500)) == board)
    // Zoomed at the pointer, it is further off than a pan is looked for.
    let seen = [SeenText("Speed", CGRect(x: 1780, y: 480, width: 40, height: 20))]
    #expect(half.presence(in: seen, afterClearKeys: false, afterZoom: true) == .shown(["speed"]))
    #expect(half.refound(["speed"], in: seen, afterZoom: true)["speed"]?.centre == CGPoint(x: 1800, y: 490))
    // Too small to read is not gone.
    let other = [SeenText("Library", CGRect(x: 10, y: 10, width: 40, height: 20))]
    #expect(half.presence(in: other, afterClearKeys: false, afterZoom: true) == .unknown)
  }

  @Test func anEdgeFollowsTheShape() {
    var shape = box("a", at: CGPoint(x: 400, y: 300))
    let corner = CGPoint(x: 400 + 107, y: 300 + 42)
    #expect(shape.edge(towards: CGPoint(x: 400 + 214, y: 384), zoom: 1) == corner)
    #expect(shape.edge(towards: CGPoint(x: 400, y: 900), zoom: 1) == CGPoint(x: 400, y: 342))
    // Three lines: its box is 85 tall, not 70.
    let tall = box("t", "Attention: which words matter to me?", at: CGPoint(x: 400, y: 300))
    #expect(tall.edge(towards: CGPoint(x: 400, y: 900), zoom: 1) == CGPoint(x: 400, y: 345.75))
    shape.shape = .diamond
    #expect(shape.edge(towards: CGPoint(x: 400 + 214, y: 384), zoom: 1) == CGPoint(x: 453.5, y: 321))
    shape.shape = .ellipse
    #expect(shape.edge(towards: CGPoint(x: 0, y: 300), zoom: 1) == CGPoint(x: 293, y: 300))
    #expect(shape.edge(towards: shape.centre, zoom: 1) == shape.centre)
  }

  @Test func boxesKeepClearOfTheSidePanel() {
    let driver = ExcalidrawDriver()
    #expect(driver.roomForBoxes(in: CGRect(x: 100, y: 0, width: 1700, height: 1000)).minX == 330)
    #expect(driver.roomForBoxes(in: CGRect(x: 100, y: 0, width: 900, height: 1000)).minX == 170)
  }

  @Test func theSkeletonIsWhatExcalidrawReadsFromAPaste() throws {
    let boxes = [
      box("speed", "Speed", at: CGPoint(x: 300, y: 300), color: .yellow),
      box("net", "Network", at: CGPoint(x: 300, y: 430)),
    ]
    let text = ExcalidrawDriver.skeleton(boxes, links: [DiagramLink(from: "speed", to: "net", label: "uses")])
    let scene = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    #expect(scene["type"] as? String == "excalidraw-api/clipboard")
    let elements = try #require(scene["elements"] as? [[String: Any]])
    #expect(elements.count == 3)
    #expect(elements[0]["type"] as? String == "rectangle")
    #expect(elements[0]["backgroundColor"] as? String == "#ffec99")
    #expect((elements[0]["label"] as? [String: Any])?["text"] as? String == "Speed")
    #expect(elements[0]["x"] as? Double == 0)
    #expect(elements[1]["y"] as? Double == 130)
    #expect(elements[2]["type"] as? String == "arrow")
    #expect((elements[2]["start"] as? [String: Any])?["id"] as? String == "sosia-speed")
    #expect((elements[2]["end"] as? [String: Any])?["id"] as? String == "sosia-net")
  }

  @Test func everyColourHasItsOwnPickerKey() {
    let keys = BoxColor.allCases.map(ExcalidrawDriver.pickerKey)
    #expect(Set(keys).count == keys.count)
    #expect(ExcalidrawDriver.pickerKey(.yellow) == "c")
  }

}

@Suite struct WhiteboardsTests {
  let display = DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))

  private func snapshot(_ bundleID: String, _ nodes: [UINode]) -> UISnapshot {
    UISnapshot(
      app: AppInfo(pid: 1, bundleID: bundleID, name: "App"), display: display, scope: .window, nodes: nodes, seen: 9)
  }

  @Test func onlyAnAddressCountsAsAHost() {
    #expect(Whiteboards.host(of: "excalidraw.com") == "excalidraw.com")
    #expect(Whiteboards.host(of: "https://App.Diagrams.net/#new") == "app.diagrams.net")
    #expect(Whiteboards.host(of: "excalidraw whiteboard") == nil)
    #expect(Whiteboards.host(of: "excalidraw") == nil)
    #expect(Whiteboards.host(of: "file:///tmp/excalidraw.com") == nil)
    #expect(Whiteboards.host(of: nil) == nil)
  }

  @Test func eachWhiteboardHasItsDriverAndAnythingElseNone() {
    let excalidraw = WhiteboardWindow(bundleID: "com.apple.Safari", hosts: ["excalidraw.com"])
    #expect(Whiteboards.driver(for: excalidraw)?.name == "Excalidraw")
    let web = WhiteboardWindow(bundleID: "com.google.Chrome", hosts: ["app.diagrams.net"])
    #expect(Whiteboards.driver(for: web)?.name == "draw.io")
    let desktop = WhiteboardWindow(bundleID: Whiteboards.drawioApp, hosts: [])
    #expect(Whiteboards.driver(for: desktop)?.name == "draw.io")
    #expect(Whiteboards.driver(for: WhiteboardWindow(bundleID: "com.apple.Notes", hosts: [])) == nil)
    let lookalike = WhiteboardWindow(bundleID: "com.apple.Safari", hosts: ["excalidraw.com.example.net"])
    #expect(Whiteboards.driver(for: lookalike) == nil)
  }

  @Test func pageTextNamingAWhiteboardIsNotOne() {
    let page = snapshot(
      "com.apple.Safari",
      [
        UINode(id: ElementID(1), axRole: "AXTextField", value: "https://example.com/notes"),
        UINode(id: ElementID(2), axRole: "AXTextField", value: "open excalidraw.com and draw"),
        UINode(id: ElementID(3), axRole: "AXStaticText", value: "https://excalidraw.com"),
      ])
    #expect(Whiteboards.window(in: page).hosts == ["example.com"])
    #expect(Whiteboards.driver(for: Whiteboards.window(in: page)) == nil)
    let board = snapshot(
      "com.apple.Safari", [UINode(id: ElementID(1), axRole: "AXTextField", value: "excalidraw.com/#room")])
    #expect(Whiteboards.driver(for: Whiteboards.window(in: board))?.name == "Excalidraw")
  }

  /// A field on the page holding a whiteboard's address is page text; only the address bar above it counts.
  @Test func aFieldOnThePageIsNotTheAddressBar() {
    let page = UINode(id: ElementID(1), axRole: "AXWebArea", frame: CGRect(x: 0, y: 100, width: 1200, height: 800))
    let onPage = UINode(
      id: ElementID(2), axRole: "AXTextField", value: "excalidraw.com",
      frame: CGRect(x: 40, y: 300, width: 300, height: 30))
    let noFrame = UINode(id: ElementID(3), axRole: "AXTextField", value: "excalidraw.com")
    #expect(
      Whiteboards.driver(for: Whiteboards.window(in: snapshot("com.google.Chrome", [page, onPage, noFrame]))) == nil)
    let bar = UINode(
      id: ElementID(4), axRole: "AXTextField", value: "excalidraw.com",
      frame: CGRect(x: 100, y: 50, width: 800, height: 30))
    #expect(
      Whiteboards.driver(for: Whiteboards.window(in: snapshot("com.google.Chrome", [page, bar])))?.name == "Excalidraw")
  }

  @Test func theCanvasIsThePageElseTheWindowLessTheAppsPanels() {
    let window = CGRect(x: 0, y: 30, width: 1512, height: 952)
    let page = CGRect(x: 0, y: 110, width: 1512, height: 872)
    let both = snapshot(
      "com.apple.Safari",
      [
        UINode(id: ElementID(1), axRole: "AXWindow", frame: window),
        UINode(id: ElementID(2), axRole: "AXWebArea", frame: page),
      ])
    #expect(Whiteboards.canvas(in: both) == page)
    let app = snapshot(Whiteboards.drawioApp, [UINode(id: ElementID(1), axRole: "AXWindow", frame: window)])
    #expect(Whiteboards.canvas(in: app) == window)
    let area = Whiteboards.drawable(page, DrawioDriver().insets)
    #expect(area == CGRect(x: 230, y: 220, width: 1022, height: 702))
  }

  @Test func aGestureNamesEveryPlaceItPresses() {
    #expect(Gesture.click(CGPoint(x: 1, y: 2)).points == [CGPoint(x: 1, y: 2)])
    let drag = Gesture.drag(from: CGPoint(x: 1, y: 2), to: CGPoint(x: 3, y: 4))
    #expect(drag.points == [CGPoint(x: 1, y: 2), CGPoint(x: 3, y: 4)])
    #expect(Gesture.keys([Whiteboards.escape]).points.isEmpty)
  }
}

@Suite struct DrawioDriverTests {
  let driver = DrawioDriver()

  @Test func theModelIsWhatDrawioReadsFromAPaste() {
    let boxes = [
      box("speed", "Speed & <size>", at: CGPoint(x: 300, y: 300), color: .yellow),
      DiagramBox(
        name: "net", label: "Network", color: .none, shape: .diamond,
        frame: CGRect(x: 200, y: 395, width: 200, height: 70)),
    ]
    let xml = DrawioDriver.model(boxes, links: [DiagramLink(from: "speed", to: "net", label: "uses")])
    #expect(xml.hasPrefix(#"<mxGraphModel><root><mxCell id="0"/><mxCell id="1" parent="0"/>"#))
    // Labels are HTML (html=1), so the HTML escape is itself escaped as XML.
    #expect(xml.contains(#"value="Speed &amp;amp; &amp;lt;size&amp;gt;""#))
    #expect(xml.contains(#"style="rounded=1;whiteSpace=wrap;html=1;fillColor=#fff2cc;""#))
    #expect(xml.contains(#"style="rhombus;whiteSpace=wrap;html=1;fillColor=none;""#))
    #expect(xml.contains(#"<mxGeometry x="0" y="0" width="200" height="70" as="geometry"/>"#))
    #expect(xml.contains(#"<mxGeometry x="0" y="130" width="200" height="70" as="geometry"/>"#))
    #expect(xml.contains(#"edge="1" parent="1" source="sosia-speed" target="sosia-net""#))
    #expect(xml.hasSuffix("</root></mxGraphModel>"))
  }

  @Test func aPasteGoesAtTheGroupsTopLeft() {
    let boxes = [box("a", at: CGPoint(x: 300, y: 300)), box("b", at: CGPoint(x: 600, y: 430))]
    let gestures = driver.add(boxes, links: [])
    #expect(gestures.first == .click(CGPoint(x: 200, y: 265)))
    #expect(gestures.contains { if case .paste = $0 { true } else { false } })
  }

  @Test func aLinkToABoxAlreadyThereIsDraggedFromItsArrow() {
    let from = box("a", at: CGPoint(x: 300, y: 300))
    let right = box("b", at: CGPoint(x: 700, y: 320))
    let below = box("c", at: CGPoint(x: 320, y: 600))
    #expect(DrawioDriver.handle(of: from, towards: right) == CGPoint(x: 400 + DrawioDriver.arrowReach, y: 300))
    #expect(DrawioDriver.handle(of: from, towards: below) == CGPoint(x: 300, y: 335 + DrawioDriver.arrowReach))
    let gestures = driver.link(
      DiagramLink(from: "a", to: "b", label: "uses"), from: from, to: right, spot: from.halfway(to: right))
    #expect(gestures.contains(.drag(from: DrawioDriver.handle(of: from, towards: right), to: right.centre)))
    #expect(gestures.contains(.type("uses")))
  }

  @Test func aBoxGoesWithItsLinks() throws {
    let top = box("top", at: CGPoint(x: 700, y: 200))
    let child = box("child", at: CGPoint(x: 700, y: 400))
    let start = board([top, child], links: [DiagramLink(from: "top", to: "child")])
    let plan = try DiagramPlanner.plan(
      try request(["remove": ["child"], "because": "user"]), on: start, area: area, driver: driver)
    #expect(plan.gestures == [.click(child.centre), .keys([KeyChord("delete", [.cmd])])])
    #expect(plan.board.links.isEmpty)
  }

  @Test func aRecolourTypesTheWholeStyle() {
    let gestures = driver.recolour(box("a", at: CGPoint(x: 300, y: 300)), to: .green)
    #expect(gestures.contains(.type("rounded=1;whiteSpace=wrap;html=1;fillColor=#d5e8d4;")))
    #expect(gestures.contains(.keys([KeyChord("return", [.ctrl])])))
  }
}

@Suite struct DiagramSketchTests {
  let top = box("top", at: CGPoint(x: 700, y: 200))
  let child = box("child", at: CGPoint(x: 700, y: 400))
  let link = DiagramLink(from: "top", to: "child")

  @Test func aNewDiagramIsEveryBoxAndArrow() {
    let redraw = DiagramSketch.redraw(from: DiagramBoard(pid: 0), to: board([top, child], links: [link]))
    #expect(redraw.remove.isEmpty)
    // An outline and a label for each box, and one arrow.
    #expect(redraw.draw.count == 5)
    let names = redraw.draw.compactMap { mark -> String? in
      switch mark {
      case .drawing(let drawing): drawing.tag?.name
      case .writing(let writing): writing.tag?.name
      }
    }
    #expect(Set(names) == ["diagram:top", "diagram:child", "diagram:top→child"])
    #expect(
      redraw.draw.allSatisfy { mark in
        switch mark {
        case .drawing(let drawing): drawing.sticky
        case .writing(let writing): writing.sticky
        }
      })
  }

  @Test func aChangeRedrawsOnlyThatBox() throws {
    let before = board([top, child], links: [link])
    let change = try request(["change": [["name": "child", "color": "red"]], "because": "user"])
    let after = try #require(
      try DiagramPlanner.apply(change, on: before, area: area, in: DiagramSketch.whereDrawn).last?.board)
    let redraw = DiagramSketch.redraw(from: before, to: after)
    #expect(redraw.remove == ["diagram:child"])
    #expect(redraw.draw.count == 2)
    #expect(redraw.draw.contains { if case .drawing(let drawing) = $0 { drawing.ink == .red } else { false } })
  }

  @Test func removingABoxTakesItsArrowsMarks() throws {
    let before = board([top, child], links: [link])
    let remove = try request(["remove": ["child"], "because": "user"])
    let after = try #require(
      try DiagramPlanner.apply(remove, on: before, area: area, in: DiagramSketch.whereDrawn).last?.board)
    let redraw = DiagramSketch.redraw(from: before, to: after)
    #expect(redraw.remove == ["diagram:top→child", "diagram:child"])
    #expect(redraw.draw.isEmpty)
  }

  @Test func boxesAndArrowsTheUserClearedAreForgotten() {
    let before = board([top, child], links: [link])
    let kept = DiagramSketch.stillShown(before, ["diagram:top", "diagram:child"])
    #expect(kept.links.isEmpty)
    #expect(kept.boxes.count == 2)
    #expect(DiagramSketch.stillShown(before, ["diagram:top"]).boxes.map(\.name) == ["top"])
  }

  @Test func shapesAreClosedOutlinesInsideTheirFrame() {
    let frame = CGRect(x: 100, y: 100, width: 200, height: 70)
    for shape in BoxShape.allCases {
      let points = DiagramSketch.outline(shape, frame)
      #expect(points.first == points.last || shape == .ellipse)
      #expect(points.allSatisfy { frame.insetBy(dx: -0.01, dy: -0.01).contains($0) })
    }
  }

  @Test func anArrowStartsJustOutsideItsBox() {
    let tail = DiagramSketch.edge(of: top.frame, towards: child.centre)
    #expect(tail == CGPoint(x: 700, y: top.frame.maxY + DiagramSketch.arrowGap))
    let side = DiagramSketch.edge(of: top.frame, towards: CGPoint(x: 1200, y: 200))
    #expect(side == CGPoint(x: top.frame.maxX + DiagramSketch.arrowGap, y: 200))
  }
}
