import AXKit
import AppKit
import Brain
import Foundation
import SwiftUI
import Synchronization
import Testing

@testable import Overlay
@testable import SosiaApp

/// A diagram for a question while Sosia presents (plan 113).
@Suite(.timeLimit(.minutes(1)))
struct RoomDiagramTests {
  static let calls: [JSONValue] = [
    [
      "because": "user", "say": "A manager plans the week in Rowan.",
      "add": [
        ["name": "manager", "label": "Shop manager", "shape": "ellipse"],
        ["name": "rowan", "label": "Rowan: the rota", "color": "violet", "right_of": "manager"],
      ], "link": [["from": "manager", "to": "rowan", "label": "plans"]],
    ],
    [
      "because": "user", "say": "The hours go to Tally in one press.",
      "add": [["name": "tally", "label": "Tally: the wages", "color": "teal", "right_of": "rowan"]],
      "link": [["from": "rowan", "to": "tally", "label": "hours and pay rates"]],
    ],
    [
      "because": "user", "say": "Tally makes a payslip for each person, and the owner sees the cost.",
      "add": [
        ["name": "payslips", "label": "Payslips", "color": "teal", "below": "tally"],
        ["name": "costs", "label": "Costs against the budget", "color": "violet", "below": "rowan"],
        ["name": "right", "label": "All right?", "shape": "diamond", "color": "yellow", "right_of": "tally"],
      ],
      "link": [
        ["from": "tally", "to": "payslips"], ["from": "rowan", "to": "costs"],
        ["from": "tally", "to": "right", "label": "checks"],
        ["from": "right", "to": "manager", "label": "asks about what changed"],
      ],
    ],
  ]

  final class Room: Sendable {
    let boards = Mutex<[PresentBoard]>([])
    let isShown = Mutex(true)
    let said = Mutex<[String]>([])
  }

  static func rig(_ room: Room, _ desk: ShowDesk) -> HostRig {
    HostRig(
      answer: .confirmed, present: desk,
      showWays: ShowWays(
        draw: { board in
          room.boards.withLock { $0.append(board) }
          return true
        }, isDrawn: { room.isShown.withLock { $0 && true } && !room.boards.withLock(\.isEmpty) }),
      tell: { words in
        room.said.withLock { $0.append(words) }
        return .begun
      })
  }

  static func text(_ result: ToolResult) -> String {
    if case .text(let words)? = result.content.first { words } else { "" }
  }

  @Test func itIsDrawnOnTheRoomsBoardAsItIsSaid() async throws {
    let (room, desk) = (Room(), PresentToolTests.desk())
    let host = Self.rig(room, desk).host
    PresentToolTests.on(desk)
    for call in Self.calls {
      let result = await host.call(ToolCall(id: "1", name: "diagram", arguments: call))
      #expect(Self.text(result).hasPrefix("ok: Diagram in the presentation's board"), "\(Self.text(result))")
    }
    #expect(room.said.withLock { $0.count } == 3)
    let boards = room.boards.withLock { $0 }
    #expect(boards.map(\.boxes.count) == [2, 3, 6] && boards.last?.links.count == 6)
    // What was there keeps its place beside the rest.
    let rowan = { (board: PresentBoard) in board.boxes.first { $0.id == "rowan" }?.frame }
    #expect(rowan(boards[0]) == rowan(boards[2]))
    // Something else was on since: the next question's drawing begins anew.
    room.isShown.withLock { $0 = false }
    _ = await host.call(ToolCall(id: "1", name: "diagram", arguments: Self.calls[0]))
    #expect(room.boards.withLock { $0.last?.boxes.count } == 2)
    // Pictures with a pencil aren't for the room.
    let sketch = await host.call(ToolCall(id: "1", name: "sketch", arguments: ["because": "user"]))
    #expect(Self.text(sketch).contains("use diagram"))
  }

  @Test func whatIsAskedIsToldToDraw() {
    let desk = PresentToolTests.desk()
    PresentToolTests.on(desk)
    let line = desk.line() ?? ""
    #expect(line.contains("three to five calls of diagram") && line.contains("comes back with go_on"))
  }

  @Test func itFitsAndArrowsGoRoundWhatIsInTheWay() throws {
    let box = { (id: String, x: CGFloat) in
      PresentBoard.Box(id: id, label: id, frame: CGRect(x: x, y: 0, width: 200, height: 70))
    }
    let board = PresentBoard(
      boxes: [box("a", 0), box("b", 300), box("c", 600)],
      links: [.init(from: "a", to: "b"), .init(from: "a", to: "c"), .init(from: "c", to: "gone")])
    let next = try #require(board.route(board.links[0]))
    #expect(next.bend == nil && next.start.x > 200 && next.end.x < 300)
    let over = try #require(board.route(board.links[1]))
    #expect(over.bend != nil && over.middle.y < 0)
    #expect(board.route(board.links[2]) == nil)
    let screen = CGSize(width: 1_440, height: 900)
    for count in [1, 3, 14] {
      let wide = PresentBoard(boxes: (0..<count).map { box("\($0)", CGFloat($0) * 340) }, links: [])
      let fitted = wide.fitted(in: screen).board.boxes.map(\.frame)
      #expect(fitted.allSatisfy(CGRect(origin: .zero, size: screen).contains))
      #expect((fitted.first?.width ?? 0) <= 200 * PresentBoard.mostGrown + 0.1)
    }
  }

  /// To look at: SOSIA_WIDGET_PICTURES=<folder>.
  @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"] != nil))
  func pictures() async throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"]))
    let (room, desk) = (Room(), PresentToolTests.desk())
    let host = Self.rig(room, desk).host
    PresentToolTests.on(desk)
    for call in Self.calls { _ = await host.call(ToolCall(id: "1", name: "diagram", arguments: call)) }
    for (index, board) in room.boards.withLock({ $0 }).enumerated() {
      let model = PresentModel(.board(board), size: CGSize(width: 1_440, height: 900), motion: false)
      let renderer = ImageRenderer(content: PresentView(model: model))
      let image = try #require(renderer.cgImage)
      try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        .write(to: folder.appending(path: "board-\(index + 1).png"))
    }
  }
}
