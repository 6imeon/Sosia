import AppKit
import Brain
import Eyes
import Hands
import Testing

@testable import Overlay
@testable import SosiaApp

/// A diagram's labels line up with its boxes and arrows (plan 122), measured as the distance from each label's middle to what
/// it belongs to.
@MainActor
@Suite(.serialized, .enabled(if: !NSScreen.screens.isEmpty)) struct LabelsLineUpTests {
  nonisolated static let labels = [
    "Mic", "Speech recognition API", "Works out what was said and who said it, then answers",
    "Donaudampfschifffahrtsgesellschaftskapitän",
  ]

  private static func request(_ arguments: JSONValue) throws -> DiagramRequest {
    try DiagramRequest(ToolArgs(arguments, known: ToolSchemas.argumentNames["diagram"] ?? []))
  }

  /// The marks a diagram becomes on a real overlay, behind everything, as the tool puts them there.
  private func drawn(_ arguments: JSONValue) throws -> (board: DiagramBoard, marks: [String: [Mark]], height: CGFloat) {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer { overlay.sleep() }
    let screen = try #require(NSScreen.screens.first).frame
    let board = try #require(
      try DiagramPlanner.apply(
        try Self.request(arguments), on: DiagramBoard(),
        area: Whiteboards.drawable(CGRect(origin: .zero, size: screen.size)), in: "it", words: DiagramSketch.arrowWords
      ).last?.board)
    for mark in DiagramSketch.redraw(from: DiagramBoard(), to: board).draw {
      switch mark {
      case .drawing(let drawing): overlay.draw(drawing)
      case .writing(let writing): overlay.write(writing)
      }
    }
    return (board, Dictionary(grouping: overlay.marks) { $0.tag?.name ?? "" }, screen.height)
  }

  private static func sketch(_ mark: Mark) -> Sketch? {
    if case .sketch(let sketch) = mark.kind { sketch } else { nil }
  }

  private static func distance(_ point: CGPoint, _ line: [CGPoint]) -> CGFloat {
    zip(line, line.dropFirst()).map { a, b -> CGFloat in
      let side = CGPoint(x: b.x - a.x, y: b.y - a.y)
      let along = (point.x - a.x) * side.x + (point.y - a.y) * side.y
      let t = min(1, max(0, along / max(1e-9, side.x * side.x + side.y * side.y)))
      return hypot(a.x + side.x * t - point.x, a.y + side.y * t - point.y)
    }.min() ?? .infinity
  }

  // MARK: Boxes

  @Test(arguments: labels, ["box", "diamond", "ellipse"]) func aBoxsLabelIsInsideItsShape(label: String, shape: String)
    throws
  {
    let (board, marks, height) = try drawn([
      "because": "user",
      "add": [["name": "a", "label": .string(label), "shape": .string(shape), "at": [600, 400]]],
    ])
    let box = MarkGeometry.cocoa(try #require(board["a"]).frame, primaryHeight: height)
    let words = try #require(marks["diagram:a"]?.last)
    #expect(abs(words.rect.midX - box.midX) < 1 && abs(words.rect.midY - box.midY) < 1)
    // Every corner of the words is inside the outline as it is drawn.
    let outline = try #require(marks["diagram:a"]?.first.flatMap(Self.sketch)?.strokes.first)
    let path = CGMutablePath()
    path.addLines(between: outline)
    path.closeSubpath()
    for x in [words.rect.minX, words.rect.maxX] {
      for y in [words.rect.minY, words.rect.maxY] { #expect(path.contains(CGPoint(x: x, y: y)), "\(words.rect)") }
    }
    if case .note(let note) = words.kind { #expect(note.points >= 6 && note.isCentred) }
  }

  /// Four corners made a curve that bent out by 10 points on one side and 4 on another.
  @Test func aBoxsSidesAreStraight() throws {
    let frame = CGRect(x: 300, y: 300, width: 200, height: 70)
    for (shape, corners) in [
      (
        BoxShape.box,
        [
          CGPoint(x: 300, y: 300), CGPoint(x: 500, y: 300), CGPoint(x: 500, y: 370), CGPoint(x: 300, y: 370),
          CGPoint(x: 300, y: 300),
        ]
      ),
      (
        .diamond,
        [
          CGPoint(x: 400, y: 300), CGPoint(x: 500, y: 335), CGPoint(x: 400, y: 370), CGPoint(x: 300, y: 335),
          CGPoint(x: 400, y: 300),
        ]
      ),
    ] {
      let line = try #require(SketchGeometry.line(through: DiagramSketch.outline(shape, frame)).first)
      let worst = line.map { Self.distance($0, corners) }.max() ?? 0
      // A box's corner is rounded by 12 points, so it is 5 from a square one.
      #expect(worst <= (shape == .box ? 5.1 : 1), "\(shape) \(worst)")
      let sides = line.reduce(CGRect(origin: line[0], size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
      #expect(abs(sides.midX - frame.midX) < 0.5 && abs(sides.midY - frame.midY) < 0.5)
    }
  }

  // MARK: Arrows

  @Test(
    arguments: ["below", "above", "right_of", "left_of"], ["on", "sends audio", "asks for the weather in every city"])
  func anArrowsLabelIsByItsMiddle(side: String, label: String) throws {
    let (board, marks, height) = try drawn([
      "because": "user",
      "add": [
        ["name": "a", "label": "Microphone", "at": [700, 430]], ["name": "b", "label": "Listener", .init(side): "a"],
      ],
      "link": [["from": "a", "to": "b", "label": .string(label)]],
    ])
    let link = try #require(marks["diagram:a→b"])
    try #require(link.count == 2)
    let shaft = try #require(Self.sketch(link[0])?.strokes.first)
    let words = link[1].rect
    let middle = shaft[shaft.count / 2]
    let off = CGPoint(x: abs(words.midX - middle.x), y: abs(words.midY - middle.y))
    // As near as half the words and a small gap.
    #expect(off.x <= words.width / 2 + 14 && off.y <= words.height / 2 + 14, "\(off) \(words)")
    for box in board.boxes {
      #expect(!MarkGeometry.cocoa(box.frame, primaryHeight: height).intersects(words), "\(box.name) \(words)")
    }
    #expect(!NoteLayout.crosses(shaft, words))
  }

  /// Two arrows from one box, and one that runs under a box: no words lie on a box, on other words or on another arrow.
  @Test func labelsKeepOffEverythingElse() throws {
    let (board, marks, height) = try drawn([
      "because": "user",
      "add": [
        ["name": "a", "label": "Phone", "at": [600, 160]], ["name": "b", "label": "Server", "below": "a"],
        ["name": "c", "label": "Store", "below": "b"], ["name": "d", "label": "Backup", "right_of": "b"],
      ],
      "link": [
        ["from": "a", "to": "b", "label": "asks"], ["from": "b", "to": "c", "label": "saves"],
        ["from": "a", "to": "c", "label": "goes straight there"], ["from": "a", "to": "d", "label": "copies"],
      ],
    ])
    let labels = marks.filter { $0.key.contains("→") }.compactMap(\.value.last?.rect)
    #expect(labels.count == 4)
    for (index, words) in labels.enumerated() {
      for box in board.boxes {
        #expect(!MarkGeometry.cocoa(box.frame, primaryHeight: height).intersects(words), "\(box.name) \(words)")
      }
      for other in labels.dropFirst(index + 1) { #expect(!words.intersects(other)) }
    }
  }

  /// The words an arrow has in a whiteboard, 20 points high, fit between its boxes: "sends audio" covered 23 points of each.
  @Test(arguments: ["right_of", "left_of"], ["audio", "sends audio", "asks for the weather"])
  func aSidewaysArrowIsLongEnoughForItsWords(side: String, label: String) throws {
    var driver = ExcalidrawDriver()
    driver.zoom = 1
    let request = try Self.request([
      "because": "user",
      "add": [
        ["name": "a", "label": "Mic", "at": [700, 400]], ["name": "b", "label": "Listener", .init(side): "a"],
      ],
      "link": [["from": "a", "to": "b", "label": .string(label)]],
    ])
    let plan = try DiagramPlanner.plan(
      request, on: DiagramBoard(), area: CGRect(x: 0, y: 0, width: 1400, height: 900), driver: driver)
    let (a, b) = (try #require(plan.board["a"]).frame, try #require(plan.board["b"]).frame)
    let gap = max(b.minX - a.maxX, a.minX - b.maxX)
    let words = NSAttributedString(string: label, attributes: [.font: NSFont.systemFont(ofSize: 20)]).size().width
    #expect(gap >= words + 30, "\(gap) for \(words)")
  }

  @Test func aRowTooWideForItsWordsGoesOnAsBefore() throws {
    var driver = ExcalidrawDriver()
    driver.zoom = 1
    func box(_ name: String, _ rightOf: String?) -> JSONValue {
      rightOf.map { ["name": .string(name), "label": "One", "right_of": .string($0)] }
        ?? ["name": .string(name), "label": "One", "at": [110, 100]]
    }
    let request = try Self.request([
      "because": "user", "add": [box("a", nil), box("b", "a"), box("c", "b"), box("d", "c")],
      "link": [
        ["from": "a", "to": "b", "label": "asks for the weather"],
        ["from": "b", "to": "c", "label": "asks for the weather"],
        ["from": "c", "to": "d", "label": "asks for the weather"],
      ],
    ])
    let plan = try DiagramPlanner.plan(
      request, on: DiagramBoard(), area: CGRect(x: 0, y: 0, width: 1000, height: 300), driver: driver)
    #expect(plan.board.boxes.count == 4)
  }

  // MARK: Whiteboards

  /// A box whose label wrapped was taken to be 12 points too high when only its last line was short.
  @Test(arguments: [
    ("Customer database (EU)", ["Customer database", "(EU)"]),
    ("Speech recognition API", ["Speech recognition", "API"]),
    ("Payment service provider X", ["Payment service", "provider X"]), ("Phone", ["Phone"]),
    ("Works out what was said and who said it", ["Works out what was", "said and who said", "it"]),
  ]) func aWrappedLabelIsFoundWhole(label: String, lines: [String]) throws {
    let middle = CGPoint(x: 700, y: 400)
    let seen = lines.enumerated().map { index, line in
      let width = CGFloat(line.count) * 10
      return SeenText(
        line,
        CGRect(
          x: middle.x - width / 2, y: middle.y + (CGFloat(index) - CGFloat(lines.count) / 2) * 25 + 2.5, width: width,
          height: 20))
    }
    let found = try #require(LabelSpotter.find(label, in: seen, near: middle))
    #expect(abs(found.midX - middle.x) < 0.01 && abs(found.midY - middle.y) < 0.01, "\(found)")
  }

  /// Excalidraw centres a paste on the pointer by the words' real width; Sosia took each letter for half its size.
  @Test(
    arguments: [
      // Widths at 1,000 points, measured from the font itself.
      ("Moon", CGFloat(2492)), ("High tide", 4278), ("Pull of the Moon", 8142), ("WIFI", 2537), ("illicit", 2239),
      ("The Moon pulls the sea nearest to it", 18258),
    ], [CGFloat(12), 24, 96]) func aPicturesWordsAreAsWideAsExcalidrawMakesThem(word: (String, CGFloat), size: CGFloat)
  {
    let item = PictureRequest.Item.words(.init(text: word.0, at: CGPoint(x: 500, y: 300), ink: .black, size: size))
    // Half of what is wrong is how far the group is put from its place.
    #expect(abs(item.frame.width - word.1 * size / 1000) / 2 <= 0.02 * size, "\(item.frame.width)")
    #expect(item.frame.midX == 500)
  }

  @Test func otherLettersHaveAWidthToo() {
    let width = { ExcalidrawLetters.width(of: $0, size: 1000) }
    #expect(width("é") == width("e") && width("月") == 1000 && width("Ж") == 610 && width("") == 0)
    // One for each of the 95 letters of ASCII: the last is where it belongs.
    #expect(width("~") == 669 && width("A") == 676)
  }

  /// Each piece of a picture was moved to draw.io's grid by itself: up to 13 points from its neighbour.
  @Test func aPicturesPiecesMoveTogetherInDrawio() throws {
    let whole = CGRect(x: 123, y: 217, width: 400, height: 400)
    func piece(_ path: String) throws -> [PictureRequest.Item] {
      try PictureRequest(
        ToolArgs(
          ["because": "user", "parts": [["path": .string(path), "fill": "red"]]],
          known: ToolSchemas.argumentNames["sketch"] ?? [])
      ).placed(in: whole)
    }
    for path in ["M13 27L99 20L55 88Z", "M201 144L303 151L260 377Z", "M0 0L400 0L400 400Z"] {
      let items = try piece(path)
      let run = try #require(
        PictureDrivers.runs(items, in: DrawioDriver(), opening: nil, zoom: 1, together: false, whole: whole)?.first)
      #expect(run.first == .click(whole.origin))
      let xml = try #require(run.compactMap { if case .paste(let text) = $0 { text } else { nil } }.first)
      let boxes = xml.matches(of: /<mxGeometry x="([-\d.]+)" y="([-\d.]+)" width="([\d.]+)" height="([\d.]+)"/)
      try #require(boxes.count == 2)
      #expect(boxes[0].3 == "400.0" && boxes[0].4 == "400.0")
      // Where its group is, and it in its group, is where it was asked for.
      #expect(abs(whole.minX + (Double(boxes[1].1) ?? 0) - items.frame.minX) < 0.06)
      #expect(abs(whole.minY + (Double(boxes[1].2) ?? 0) - items.frame.minY) < 0.06)
    }
  }

  // MARK: An arrow under another box

  private static let past: JSONValue = [
    "because": "user",
    "add": [
      ["name": "a", "label": "Phone"], ["name": "b", "label": "Server", "below": "a"],
      ["name": "c", "label": "Store", "below": "b"],
    ],
    "link": [
      ["from": "a", "to": "b", "label": "asks"], ["from": "b", "to": "c"], ["from": "a", "to": "c", "label": "backup"],
    ],
  ]

  private func plan(_ change: (inout ExcalidrawDriver) -> Void = { _ in }) throws -> DiagramPlanner.Plan {
    var driver = ExcalidrawDriver()
    driver.zoom = 1
    change(&driver)
    return try DiagramPlanner.plan(
      try Self.request(Self.past), on: DiagramBoard(), area: CGRect(x: 0, y: 0, width: 1400, height: 900),
      driver: driver)
  }

  @Test func anArrowsWordsAreNeverTypedIntoABoxItRunsUnder() throws {
    let plan = try plan()
    let presses = plan.gestures.compactMap { if case .click(let at, 2) = $0 { at } else { nil } }
    #expect(presses.count == 2)
    for press in presses { #expect(!plan.board.boxes.contains { $0.frame.insetBy(dx: -7, dy: -7).contains(press) }) }
    // Nor is the box taken away in place of its arrow.
    let middle = try #require(plan.board.middle(of: DiagramLink(from: "a", to: "c", label: "backup")))
    #expect(!plan.board.boxes.contains { $0.frame.contains(middle) })
    #expect(plan.board.middle(of: plan.board.links[0]) == plan.board.boxes[0].halfway(to: plan.board.boxes[1]))
    // In one paste Excalidraw is told where along the arrow they go.
    let paste = ExcalidrawDriver.skeleton(plan.board.boxes, links: plan.board.links)
    #expect(paste.components(separatedBy: "labelPosition").count == 2)
  }

  // MARK: Growing quicker

  @Test func theQuickerWaysAreOffUntilTried() throws {
    #expect(!ExcalidrawDriver.growsQuicker && !ExcalidrawDriver.slidesWords)
    let quick = try plan {
      $0.growsQuicker = true
      $0.slidesWords = true
    }
    let usual = try plan()
    #expect(quick.board == usual.board && quick.checkpoints.map(\.board) == usual.checkpoints.map(\.board))
    // The first box still has its press; each later one only the pointer, in the same place.
    func places(_ plan: DiagramPlanner.Plan) -> [CGPoint] {
      plan.gestures.enumerated().compactMap { index, gesture in
        guard case .paste = gesture else { return nil }
        return plan.gestures[..<index].last { !$0.points.isEmpty }?.points.last
      }
    }
    #expect(places(quick) == places(usual) && places(quick).count == 3)
    #expect(quick.gestures.count { if case .move = $0 { true } else { false } } == 2)
    #expect(quick.gestures.allSatisfy { if case .drag(_, _, let steps) = $0 { steps == 6 } else { true } })
    #expect(quick.gestures.count { if case .drag = $0 { true } else { false } } == 4)
  }

  @Test func aDrawingsGapIsABreathAtEveryPace() {
    #expect(Pace.allCases.map(\.drawingGap) == [.milliseconds(40), .milliseconds(40), .milliseconds(30)])
  }
}
