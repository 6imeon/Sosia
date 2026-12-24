import Brain
import Foundation
import Hands
import Synchronization
import Testing

@testable import SosiaApp

/// Which way the model takes for a job without clicking (plan 73), with nothing real behind the tools. About six turns on
/// the owner's plan, so only by hand:
///   SOSIA_LIVE_DOORS=1 swift test --filter LiveDoor
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_LIVE_DOORS"] == "1"), .timeLimit(.minutes(3)))
struct LiveDoor {
  /// A grocery list.
  private nonisolated final class Groceries: LineTransport {
    let lines: AsyncStream<String>
    private let output: AsyncStream<String>.Continuation
    init() { (lines, output) = AsyncStream<String>.makeStream() }
    func writeLine(_ text: String) -> Bool {
      guard let message = JSONValue.parse(text), let id = message["id"] else { return true }
      let result: JSONValue
      switch message["method"]?.string {
      case "tools/list":
        result = [
          "tools": [
            ["name": "add_item", "description": "Adds one item to the list"],
            ["name": "read_list", "description": "Reads the list"],
          ]
        ]
      case "tools/call":
        let isRead = message["params"]?["name"]?.string == "read_list"
        result = ["content": [["type": "text", "text": .string(isRead ? "Oat milk" : "added")]]]
      default: result = ["capabilities": [:]]
      }
      let answer: JSONValue = ["jsonrpc": "2.0", "id": id, "result": result]
      output.yield(answer.line)
      return true
    }
    func closeInput() {}
    func kill() { output.finish() }
  }

  @Test func theRightWayIsTaken() async throws {
    var ways = SosiaToolHost.DoorWays()
    ways.find = { _, _, _, _ in [.init(path: "/tmp/three.txt", changed: nil)] }
    ways.planner = Planner(remind: { _ in "Reminders" }, add: { _ in "Home" }, events: { _ in [] })
    let folder = FileManager.default.temporaryDirectory.appending(path: "sosia-live-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let rig = HostRig(
      answer: .confirmed, ways: ways, connectors: ConnectorDesk { _ in ConnectorClient(transport: Groceries()) },
      orders: OrderBook(isOn: true, file: folder.appending(path: "orders.json")))
    let brain = try await ClaudeCodeBrain.live(configuration: .init(model: "claude-opus-5-6"), host: rig.host)
    try await brain.prepare()

    func ask(_ words: String) async -> (tools: [String], said: String) {
      let note = await rig.host.newTurn(words)
      let today = "Today is \(Date.now.formatted(date: .complete, time: .shortened))."
      var (tools, said): ([String], String) = ([], "")
      for await event in brain.send(
        TurnInput(text: words, note: [today, note].compactMap { $0 }.joined(separator: "\n")))
      {
        if case .toolStarted(let call, _) = event { tools.append(call.name) }
        if case .words(let more) = event { said += more }
      }
      rig.host.turnSent()
      print("LIVE \(words) -> \(tools) \(said.prefix(140))")
      return (tools, said)
    }

    // Off at first, then turned on in the same conversation.
    #expect(await ask("What's seven times eight?").tools.isEmpty)
    var doors = Doors()
    (doors.planner, doors.files, doors.connectors) = (true, true, true)
    doors.servers = [Connector(id: "G", name: "Groceries", command: "groceries")]
    rig.host.parts.doors.set(doors)
    let bank = await ask("Remind me to call the bank on Friday at ten.").tools
    #expect(bank.contains("planner") && !bank.contains("when"))
    #expect(await ask("Use Groceries to add oat milk.").tools.contains("connector"))
    let list = await ask("What's on my Groceries list?")
    #expect(list.tools.contains("connector") && list.said.localizedCaseInsensitiveContains("oat milk"))
    #expect(await ask("Find the file called three.").tools.contains("find_files"))
    let stretch = await ask("Every weekday at nine, tell me to stretch.").tools
    #expect(stretch.contains("when") && !stretch.contains("planner"))
    await brain.shutdown()
  }
}
