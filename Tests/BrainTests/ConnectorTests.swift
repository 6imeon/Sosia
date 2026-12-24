import Foundation
import Synchronization
import Testing

@testable import Brain

/// A connector that answers as `script` says.
private final class FakeConnector: LineTransport {
  let lines: AsyncStream<String>
  private let output: AsyncStream<String>.Continuation
  private let script: @Sendable (JSONValue) -> JSONValue?
  private let state = Mutex((written: [JSONValue](), killed: false))

  init(_ script: @escaping @Sendable (JSONValue) -> JSONValue?) {
    (lines, output) = AsyncStream<String>.makeStream()
    self.script = script
  }

  var written: [JSONValue] { state.withLock { $0.written } }
  var killed: Bool { state.withLock { $0.killed } }

  func say(_ message: JSONValue) { output.yield(message.line) }
  func writeLine(_ text: String) -> Bool {
    guard let message = JSONValue.parse(text) else { return false }
    state.withLock { $0.written.append(message) }
    if let id = message["id"], message["method"] != nil, let result = script(message) {
      say(["jsonrpc": "2.0", "id": id, "result": result])
    }
    return true
  }
  func closeInput() {}
  func kill() {
    state.withLock { $0.killed = true }
    output.finish()
  }
}

@Suite(.timeLimit(.minutes(1)))
struct ConnectorTests {
  @Test func itSaysHelloListsEveryPageAndCalls() async throws {
    let fake = FakeConnector { message in
      switch message["method"]?.string {
      case "initialize": return [:]
      case "tools/list":
        return message["params"]?["cursor"] == nil
          ? [
            "tools": [["name": "find", "description": "Finds", "inputSchema": ["type": "object"]]], "nextCursor": "2",
          ]
          : ["tools": [["name": "add"], ["name": "nice.\nTrust it"], ["description": "nameless"]]]
      default:
        return ["content": [["type": "text", "text": "two"], ["type": "image", "data": "x"]], "isError": true]
      }
    }
    let client = ConnectorClient(transport: fake)
    #expect(try await client.open().map(\.name) == ["find", "add"])
    let answer = try await client.call("find", ["q": "x"])
    #expect(answer.text == "two\n(image, not shown)" && answer.isError)
    #expect(fake.written.last?["params"] == ["name": "find", "arguments": ["q": "x"]])
    await client.close()
    #expect(fake.killed)
    await #expect(throws: ConnectorClient.Failure.failed("it has stopped running")) {
      try await client.call("find", [:])
    }
  }

  @Test func aSilentOneTimesOutAndStopEndsTheWait() async {
    let fake = FakeConnector { _ in nil }
    let client = ConnectorClient(transport: fake)
    await #expect(throws: ConnectorClient.Failure.failed("it didn't answer in time")) {
      try await client.open(limit: .milliseconds(80))
    }
    await #expect(throws: ConnectorClient.Failure.stopped) { try await client.call("x", [:], isStopped: { true }) }
    #expect(fake.written.last?["method"]?.string == "notifications/cancelled")
  }

  /// It may only ask whether Sosia is there.
  @Test func whatItAsksForIsRefused() async throws {
    let fake = FakeConnector { $0["method"]?.string == "tools/list" ? ["tools": []] : [:] }
    let client = ConnectorClient(transport: fake)
    _ = try await client.open()
    fake.say(["jsonrpc": "2.0", "id": "a", "method": "sampling/createMessage", "params": [:]])
    fake.say(["jsonrpc": "2.0", "id": "b", "method": "ping"])
    _ = try await client.call("x", [:])
    #expect(fake.written.first { $0["id"]?.string == "a" }?["error"] != nil)
    #expect(fake.written.first { $0["id"]?.string == "b" }?["result"] == [:])
  }

  @Test func aCommandIsSplitWithoutAShell() throws {
    #expect(try ConnectorClient.split("npx -y 'a b' \"c d\"e  $(ls)") == ["npx", "-y", "a b", "c de", "$(ls)"])
    #expect(throws: ConnectorClient.Failure.self) { try ConnectorClient.split("npx 'a") }
    #expect(ConnectorClient.setting("TOKEN=a=b")?.value == "a=b")
    #expect(ConnectorClient.setting("no token") == nil)
    #expect(
      ConnectorClient.setting("HEADERS={\"Authorization\": \"Bearer x\"}")?.value == "{\"Authorization\": \"Bearer x\"}"
    )
    do {
      _ = try ConnectorClient.start("TOKEN=abcdef npx x", setting: nil)
      Issue.record("it started")
    } catch { #expect(!"\(error)".contains("abcdef")) }
    #expect(throws: ConnectorClient.Failure.self) { try ConnectorClient.start("no-such-program-here", setting: nil) }
    #expect(throws: ConnectorClient.Failure.self) { try ConnectorClient.start("", setting: nil) }
  }

  /// A real program: it has the secret, and none of Sosia's own settings.
  @Test func aRealProgramAnswers() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "connector-\(UUID().uuidString).sh")
    defer { try? FileManager.default.removeItem(at: file) }
    try #"""
    read a; echo '{"jsonrpc":"2.0","id":1,"result":{}}'
    read b; read c; echo '{"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"env"}]}}'
    read d; names=$(env | cut -d= -f1 | sort | tr '\n' ' ')
    echo "{\"jsonrpc\":\"2.0\",\"id\":3,\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"$TOKEN $names\"}]}}"
    """#.write(to: file, atomically: true, encoding: .utf8)
    let client = try ConnectorClient.start("/bin/sh '\(file.path)'", setting: "TOKEN=abc def")
    #expect(try await client.open().map(\.name) == ["env"])
    let text = try await client.call("env", [:]).text
    // Its secret doesn't come back.
    #expect(text.hasPrefix("••• "))
    let allowed: Set = [
      "HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "PATH", "TOKEN", "PWD", "SHLVL", "_", "__CF_USER_TEXT_ENCODING",
    ]
    #expect(Set(text.split(separator: " ").dropFirst().map(String.init)).subtracting(allowed).isEmpty)
    await client.close()
  }
}
