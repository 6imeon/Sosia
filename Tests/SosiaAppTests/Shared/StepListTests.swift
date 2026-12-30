import AXKit
import Brain
import CoreGraphics
import Eyes
import Foundation
import Synchronization
import Testing

@testable import SosiaApp

/// Several steps in one go (plan 67): finding a control by its words, and stopping at the first surprise.
struct StepListTests {
  static func node(
    _ id: Int, _ role: String, _ label: String? = nil, value: String? = nil, depth: Int = 1, subrole: String? = nil,
    flags: UIFlags = []
  ) -> UINode {
    UINode(id: ElementID(id), axRole: role, axSubrole: subrole, label: label, value: value, flags: flags, depth: depth)
  }

  static func window(_ nodes: [UINode], cut: Bool = false) -> UISnapshot {
    UISnapshot(
      app: AppInfo(pid: 1, bundleID: "com.example.mail", name: "Mail"),
      display: DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 100, height: 100)), scope: .window,
      nodes: [node(1, "AXWindow", "Inbox", depth: 0)] + nodes, seen: nodes.count, cut: cut)
  }

  static func step(_ json: JSONValue) throws -> ListedStep { try ListedStep(ToolArgs(json, known: ListedStep.names)) }

  func find(_ json: JSONValue, _ nodes: [UINode]) throws -> ControlFinder.Found {
    ControlFinder(Self.window(nodes)).find(try Self.step(json))
  }

  func id(_ found: ControlFinder.Found) -> Int? { if case .one(let node) = found { node.id.index } else { nil } }

  // MARK: Finding

  @Test func aControlIsFoundByItsWholeLabelWhateverTheCapitalsAndDots() throws {
    let nodes = [Self.node(2, "AXButton", "Save As…"), Self.node(3, "AXButton", "Save")]
    #expect(id(try find(["do": "press", "on": "save as"], nodes)) == 2)
    #expect(id(try find(["do": "press", "on": "Save"], nodes)) == 3)
    // Never a near miss.
    #expect(try find(["do": "press", "on": "Sav"], nodes) == .none)
  }

  @Test func aSharedLabelNeedsARoleOrWhatIsNear() throws {
    let nodes = [
      Self.node(2, "AXRow", depth: 1), Self.node(3, "AXStaticText", value: "Invoice 1", depth: 2),
      Self.node(4, "AXButton", "Delete", depth: 2), Self.node(5, "AXRow", depth: 1),
      Self.node(6, "AXStaticText", value: "Invoice 2", depth: 2), Self.node(7, "AXButton", "Delete", depth: 2),
      Self.node(8, "AXCheckBox", "Delete", depth: 1),
    ]
    #expect(try find(["do": "press", "on": "Delete"], nodes) == .many(3))
    #expect(id(try find(["do": "press", "on": "Delete", "role": "checkbox"], nodes)) == 8)
    #expect(id(try find(["do": "press", "on": "Delete", "role": "button", "near": "Invoice 2"], nodes)) == 7)
    // Near nothing that is there: none of them.
    #expect(try find(["do": "press", "on": "Delete", "near": "Invoice 9"], nodes) == .notNear(3))
    #expect(try find(["do": "press", "on": "Delete", "near": "Invoice"], nodes) == .many(2))
  }

  /// The only Delete to be seen is in another row: it isn't pressed for want of a better one.
  @Test func theOnlyOneThereIsntTakenWhenItIsNearSomethingElse() throws {
    let rows = [
      Self.node(2, "AXTable", depth: 1), Self.node(3, "AXRow", depth: 2),
      Self.node(4, "AXStaticText", value: "Invoice 1", depth: 3), Self.node(5, "AXRow", depth: 2),
      Self.node(6, "AXStaticText", value: "Invoice 10", depth: 3), Self.node(7, "AXButton", "Delete", depth: 3),
    ]
    #expect(try find(["do": "press", "on": "Delete", "near": "Invoice 1"], rows) == .notNear(1))
    #expect(id(try find(["do": "press", "on": "Delete", "near": "invoice 10"], rows)) == 7)
    // The same in a group with a name, whose rows are plain groups.
    let groups = rows.map { row in
      var row = row
      if ["AXTable", "AXRow"].contains(row.axRole) { row.axRole = "AXGroup" }
      return row
    }
    #expect(try find(["do": "press", "on": "Delete", "near": "Invoice 1"], groups) == .notNear(1))
    #expect(id(try find(["do": "press", "on": "Delete", "near": "invoice 10"], groups)) == 7)
  }

  @Test func aRowAndTheCellInItAreOneThing() throws {
    let nodes = [
      Self.node(2, "AXRow", "plan.txt", depth: 1), Self.node(3, "AXCell", "plan.txt", depth: 2),
      Self.node(4, "AXTextField", value: "plan.txt", depth: 3),
    ]
    #expect(id(try find(["do": "select", "on": "plan.txt"], nodes)) == 2)
  }

  @Test func aGreyControlAndOneBehindADialogArentUsed() throws {
    #expect(
      try find(["do": "press", "on": "Send"], [Self.node(2, "AXButton", "Send", flags: .disabled)]) == .disabled)
    let sheet = [
      Self.node(2, "AXButton", "Send"), Self.node(3, "AXSheet", depth: 1), Self.node(4, "AXButton", "Cancel", depth: 2),
    ]
    #expect(try find(["do": "press", "on": "Send"], sheet) == .behindDialog)
    #expect(id(try find(["do": "press", "on": "Cancel"], sheet)) == 4)
  }

  // MARK: Reading the list

  @Test(
    arguments: [
      ["do": "press"], ["do": "type", "on": "Name"], ["do": "key"], ["do": "open"], ["do": "menu", "path": []],
      ["do": "delete", "on": "All"], ["on": "Save"], ["do": "press", "on": "  "],
      ["do": "key", "keys": "cmd+nonsense"],
      ["do": "type", "text": "a\tb"],
    ] as [JSONValue]) func aStepWithSomethingMissingIsRefused(json: JSONValue)
  {
    #expect(throws: (any Error).self) { try Self.step(json) }
  }

  @Test func eachStepBecomesAnOrdinaryCall() throws {
    let press = try #require(try Self.step(["do": "press", "on": "Reply"]).call(ElementID(7), because: "screen"))
    #expect(press.tool == "ui_act")
    #expect(press.arguments == ["id": "e7", "action": "press", "because": "screen"])
    let type = try #require(
      try Self.step(["do": "type", "text": "Hi", "owner_words": "say hi"]).call(nil, because: "user"))
    #expect(type.tool == "type")
    #expect(type.arguments == ["text": "Hi", "because": "user", "owner_words": "say hi"])
    #expect(try Self.step(["do": "wait", "on": "Done"]).call(ElementID(1), because: "user") == nil)
  }

  // MARK: Doing it

  /// An app made of windows: each press of the named label shows the next.
  final class World: Sendable {
    struct State {
      var window = 0
      var acted: [String] = []
      var ticked: [Int] = []
      var waited = Duration.zero
      var settles = 0
      var stopped = false
    }
    let state = Mutex(State())
    let windows: [UISnapshot]
    let answer: @Sendable (String, JSONValue) -> ToolResult
    /// Looks before the next window shows.
    let slow: Duration

    init(
      _ windows: [UISnapshot], slow: Duration = .zero,
      answer: @escaping @Sendable (String, JSONValue) -> ToolResult = { _, _ in .text("ok") }
    ) {
      (self.windows, self.slow, self.answer) = (windows, slow, answer)
    }

    func run(_ steps: [JSONValue]) async throws -> StepRunner.End {
      let runner = StepRunner(
        hooks: StepRunner.Hooks(
          look: {
            self.state.withLock { state in
              let shown = state.waited >= self.slow ? state.window : max(0, state.window - 1)
              return self.windows[min(shown, self.windows.count - 1)]
            }
          }, settle: { self.state.withLock { $0.settles += 1 } },
          act: { tool, arguments in
            let answer = self.answer(tool, arguments)
            self.state.withLock { state in
              state.acted.append(tool + " " + (arguments["id"]?.string ?? arguments["text"]?.string ?? ""))
              if !answer.endsBatch { (state.window, state.waited) = (state.window + 1, .zero) }
            }
            return answer
          }, goesOn: { self.state.withLock { !$0.stopped } },
          tick: { item in self.state.withLock { $0.ticked.append(item) } },
          sleep: { time in self.state.withLock { $0.waited += time } }))
      return await runner.run(try steps.map(StepListTests.step), because: "user")
    }
  }

  static let mail = [
    window([node(2, "AXButton", "Reply")]),
    window([node(3, "AXTextArea", "Message"), node(4, "AXButton", "Send")]),
    window([node(3, "AXTextArea", "Message", value: "Yes"), node(4, "AXButton", "Send")]),
    window([node(9, "AXStaticText", value: "Message sent")]),
  ]
  static let reply: [JSONValue] = [
    ["do": "press", "on": "Reply", "tick": 1], ["do": "type", "on": "Message", "text": "Yes"],
    ["do": "press", "on": "Send", "then": "sent", "tick": 2],
  ]

  @Test func aListRunsThroughWindowsNobodyHadSeen() async throws {
    let world = World(Self.mail, slow: .milliseconds(600))
    #expect(try await world.run(Self.reply) == .done)
    let state = world.state.withLock { $0 }
    #expect(state.acted == ["ui_act e2", "type Yes", "ui_act e4"])
    #expect(state.ticked == [1, 2])
    // Before each step but the first, and before looking for the last one's result.
    #expect(state.settles == 3)
  }

  @Test func itStopsAtTheFirstControlThatDoesntCome() async throws {
    let world = World([Self.mail[0], Self.window([Self.node(5, "AXButton", "Try again")])])
    let end = try await world.run(Self.reply)
    guard case .stopped(at: 1, let why, nil) = end else {
      Issue.record("\(end)")
      return
    }
    #expect(why.contains("“Message”"))
    #expect(world.state.withLock { $0.acted } == ["ui_act e2"])
    #expect(world.state.withLock { $0.waited } >= StepRunner.patience)
  }

  @Test func aStepTheOwnerTurnsDownEndsTheList() async throws {
    let world = World(Self.mail) { tool, arguments in
      arguments["id"] == "e4" ? .notDone("cancelled_by_user") : .text("ok")
    }
    let steps = Self.reply + [["do": "press", "on": "Reply"]]
    #expect(
      try await world.run(steps)
        == .stopped(at: 2, why: "it didn't go through", answer: .notDone("cancelled_by_user")))
    #expect(world.state.withLock { $0.acted }.count == 3)
    #expect(world.state.withLock { $0.ticked } == [1])
  }

  @Test func aResultThatDoesntShowStopsItWithoutATick() async throws {
    let world = World(Array(Self.mail.prefix(3)))
    #expect(try await world.run(Self.reply) == .unexpected(after: 2, missing: "sent", already: false))
    #expect(world.state.withLock { $0.ticked } == [1])
  }

  /// A Sent mailbox that was there all along doesn't show that anything was sent.
  @Test func wordsThatWereThereBeforeShowNothing() async throws {
    let sent = Self.node(8, "AXRow", "Sent")
    let world = World([
      Self.window([sent, Self.node(2, "AXButton", "Send")]),
      Self.window([sent, Self.node(5, "AXButton", "Try again")]),
    ])
    #expect(
      try await world.run([["do": "press", "on": "Send", "then": "sent", "tick": 1]])
        == .unexpected(after: 0, missing: "sent", already: true))
    #expect(world.state.withLock { $0.ticked }.isEmpty)
  }

  /// An Undo that was greyed out until there was something to undo does show it. One that goes grey doesn't.
  @Test func aButtonThatComesToLifeShowsIt() async throws {
    var grey = Self.node(8, "AXButton", "Undo")
    grey.flags = .disabled
    let live = Self.node(8, "AXButton", "Undo")
    let steps: [JSONValue] = [["do": "press", "on": "Assign", "then": "Undo"]]
    let before = Self.window([grey, Self.node(2, "AXButton", "Assign")])
    let after = Self.window([live, Self.node(2, "AXButton", "Assign")])
    #expect(try await World([before, after]).run(steps) == .done)
    #expect(try await World([after, before]).run(steps) == .unexpected(after: 0, missing: "Undo", already: true))
  }

  /// Another app that comes to the front gets none of the list's keys; one the list opened does.
  @Test func theListStaysInItsApp() async throws {
    var chat = Self.window([Self.node(2, "AXButton", "Reply")])
    chat.app = AppInfo(pid: 2, bundleID: "com.example.chat", name: "Chat")
    let world = World([Self.mail[0], chat])
    let end = try await world.run([["do": "press", "on": "Reply"], ["do": "type", "text": "Yes"]])
    guard case .stopped(at: 1, let why, nil) = end else {
      Issue.record("\(end)")
      return
    }
    #expect(why == "Chat came to the front in place of Mail")
    let opened = World([Self.mail[0], chat])
    #expect(try await opened.run([["do": "open", "app": "Chat"], ["do": "type", "text": "Yes"]]) == .done)
    // Another app in front isn't the one it opened.
    let other = World([Self.mail[0], chat])
    #expect(
      try await other.run([["do": "open", "app": "Notes"], ["do": "type", "text": "Yes"]])
        == .stopped(at: 0, why: "Notes hasn't come to the front", answer: nil))
  }

  @Test func stopEndsItBeforeTheNextStep() async throws {
    let world = World(Self.mail) { _, _ in .text("ok") }
    world.state.withLock { $0.stopped = true }
    #expect(try await world.run(Self.reply) == .halted(at: 0))
    #expect(world.state.withLock { $0.acted }.isEmpty)
  }

  @Test func theModelHearsHowFarItGot() throws {
    let steps = try Self.reply.map(Self.step)
    #expect(StepRunner.words(.done, steps) == "did all 3 steps")
    #expect(
      StepRunner.words(.stopped(at: 1, why: "nothing here", answer: nil), steps)
        == "stopped at step 2 of 3 (type “Message”): nothing here. Step 1 is done; the rest are not.")
    #expect(
      StepRunner.words(.unexpected(after: 2, missing: "sent", already: false), steps).hasSuffix("Every step was done."))
    #expect(StepRunner.words(.halted(at: 0), steps).hasSuffix("None of the steps is done."))
  }

  // MARK: The tool

  @Test func aListWithAMistakeDoesNothing() async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call(
      "do", ["because": "user", "steps": [["do": "key", "keys": "down"], ["do": "press"]]])
    #expect(result.isError)
    #expect(result.firstText?.contains("press needs on") == true)
    let many = Array(repeating: ["do": "key", "keys": "down"] as JSONValue, count: ListedStep.limit + 1)
    #expect(await rig.call("do", ["because": "user", "steps": .array(many)]).isError)
    #expect(await rig.call("do", ["because": "user", "steps": []]).isError)
  }

  @Test func aTasksStepsTakeTheOwnersWordsAndTheConductorsDont() throws {
    func words(_ specs: [ToolSpec]) throws -> JSONValue? {
      let spec = try #require(specs.first { $0.name == "do" })
      return spec.inputSchema["properties"]?["steps"]?["items"]?["properties"]?["owner_words"]
    }
    #expect(try words(ToolSchemas.forTask) != nil)
    #expect(try words(ToolSchemas.all) == nil)
  }
}
