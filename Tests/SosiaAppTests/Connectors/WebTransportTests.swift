import Foundation
import Synchronization
import Testing

@testable import Brain
@testable import SosiaApp

/// The line to a connector on the web (plan 85), against a pretend one on this Mac.
@Suite(.timeLimit(.minutes(1))) struct WebTransportTests {
  private nonisolated static func client(_ url: URL, _ key: @escaping WebTransport.Key = { _ in nil })
    -> ConnectorClient
  {
    ConnectorClient(transport: WebTransport(url: url, key: key))
  }

  private nonisolated static func result(_ request: PretendSite.Request, _ value: JSONValue) -> JSONValue {
    ["jsonrpc": "2.0", "id": request.json["id"] ?? 0, "result": value]
  }

  private nonisolated static let tools: JSONValue = [
    "tools": [
      [
        "name": "look", "description": "Looks",
        "inputSchema": [
          "type": "object", "properties": ["place": ["type": "string", "x-mcp-header": "Place"]],
        ],
      ]
    ]
  ]

  @Test func anOlderServerIsGreetedAndItsMarkIsSentBack() async throws {
    let site = try await PretendSite { request, _ in
      switch request.json["method"]?.string {
      case "initialize":
        .json(Self.result(request, ["protocolVersion": "2025-06-18"]), 200, ["Mcp-Session-Id": "s1"])
      case "tools/list": .json(Self.result(request, Self.tools))
      case "tools/call":
        // Something else first, an event in two lines, and Sosia's own field, which a server can't use.
        .events(
          ": hello\n\nevent: message\ndata: {\"jsonrpc\":\"2.0\",\"method\":\"notifications/progress\"}\n\n"
            + "event: message\nid: 4\ndata: {\"jsonrpc\":\"2.0\",\"id\":\(request.json["id"]?.whole ?? 0),\"sosia\":\"x\",\n"
            + "data: \"result\":{\"content\":[{\"type\":\"text\",\"text\":\"Sun\u{2028}ny\"}]}}\n\n")
      default: .init(status: 202)
      }
    }
    let client = Self.client(site.url)
    #expect(try await client.open(isStopped: { false }).map(\.name) == ["look"])
    let answer = try await client.call("look", ["place": "Sofia"], isStopped: { false })
    #expect(answer.text == "Sun\u{2028}ny" && !answer.isError)
    let last = try #require(site.requests.last { $0.json["method"]?.string == "tools/call" })
    #expect(last.headers["mcp-session-id"] == "s1" && last.headers["mcp-protocol-version"] == "2025-06-18")
    #expect(last.headers["mcp-method"] == nil && last.headers["authorization"] == nil)
    await client.close()
  }

  @Test func aNewerServerNeedsNoGreeting() async throws {
    let site = try await PretendSite { request, _ in
      switch request.json["method"]?.string {
      case "tools/list": .json(Self.result(request, Self.tools))
      case "tools/call": .json(Self.result(request, ["content": [["type": "text", "text": "Sunny"]]]))
      default: .json(["jsonrpc": "2.0", "error": ["code": -32601, "message": "no"]], 404)
      }
    }
    let client = Self.client(site.url)
    _ = try await client.open(isStopped: { false })
    #expect(try await client.call("look", ["place": "София"], isStopped: { false }).text == "Sunny")
    let last = try #require(site.requests.last)
    #expect(last.headers["mcp-protocol-version"] == "2026-07-28" && last.headers["mcp-method"] == "tools/call")
    #expect(last.headers["mcp-name"] == "look")
    #expect(last.headers["mcp-param-place"] == "=?base64?\(Data("София".utf8).base64EncodedString())?=")
    #expect(last.json["params"]?["_meta"]?["io.modelcontextprotocol/protocolVersion"]?.string == "2026-07-28")
    await client.close()
  }

  @Test func aRefusedKeyIsRenewedOnceAndThenItIsSignedOut() async throws {
    let good = Mutex("new")
    let site = try await PretendSite { request, _ in
      guard request.headers["authorization"] == "Bearer " + good.withLock({ $0 }) else { return .init(status: 401) }
      return .json(Self.result(request, request.json["method"]?.string == "tools/list" ? Self.tools : [:]))
    }
    let asked = Mutex<[String?]>([])
    let client = Self.client(site.url) { refused in
      asked.withLock { $0.append(refused) }
      return refused == nil && asked.withLock({ $0.count }) == 1 ? "old" : "new"
    }
    #expect(try await client.open(isStopped: { false }).count == 1)
    #expect(asked.withLock { $0.prefix(2) } == [nil, "old"])
    good.withLock { $0 = "another" }
    await #expect(throws: ConnectorClient.Failure.signedOut) {
      try await client.call("look", [:], isStopped: { false })
    }
    await client.close()
  }

  @Test(arguments: [
    (429, "too many requests; try again in 9 seconds"), (403, "doesn't let Sosia"), (500, "fault of its own"),
  ])
  func whatWentWrongIsSaid(_ status: Int, _ words: String) async throws {
    let site = try await PretendSite { request, _ in
      switch request.json["method"]?.string {
      case "tools/list": .json(Self.result(request, Self.tools))
      case "tools/call": .init(status: status, headers: ["Retry-After": "9"])
      default: .json(Self.result(request, [:]))
      }
    }
    let client = Self.client(site.url)
    _ = try await client.open(isStopped: { false })
    await #expect {
      try await client.call("look", [:], isStopped: { false })
    } throws: {
      switch $0 {
      case ConnectorClient.Failure.refused(let why): why.contains(words) && status != 500
      case ConnectorClient.Failure.failed(let why): why.contains(words) && status == 500
      default: false
      }
    }
    await client.close()
  }

  /// Nor may a key go where the server points.
  @Test func aRedirectIsNotFollowed() async throws {
    let site = try await PretendSite { request, url in
      request.path == "/other" ? .json([:]) : .init(status: 307, headers: ["Location": url.absoluteString + "/other"])
    }
    let client = Self.client(site.url) { _ in "key" }
    await #expect(throws: ConnectorClient.Failure.self) { try await client.open(isStopped: { false }) }
    #expect(!site.requests.contains { $0.path == "/other" })
    await client.close()
  }

  @Test func aConversationThatRanOutThereEndsTheLine() async throws {
    let site = try await PretendSite { request, _ in
      switch request.json["method"]?.string {
      case "initialize": .json(Self.result(request, ["protocolVersion": "2025-06-18"]), 200, ["Mcp-Session-Id": "s"])
      case "tools/list": .json(Self.result(request, Self.tools))
      case "tools/call": .init(status: 404)
      default: .init(status: 202)
      }
    }
    let client = Self.client(site.url)
    _ = try await client.open(isStopped: { false })
    await #expect {
      try await client.call("look", [:], isStopped: { false })
    } throws: { "\($0)".contains("once more") }
    #expect(await !client.isOpen)
  }

  @Test func stopEndsAnAnswerThatNeverComes() async throws {
    let site = try await PretendSite { request, _ in
      switch request.json["method"]?.string {
      case "tools/list": .json(Self.result(request, Self.tools))
      case "tools/call": .init(headers: ["Content-Type": "text/event-stream"], body: ": wait\n\n", hangs: true)
      default: .json(Self.result(request, [:]))
      }
    }
    let client = Self.client(site.url)
    _ = try await client.open(isStopped: { false })
    let began = ContinuousClock.now
    await #expect(throws: ConnectorClient.Failure.stopped) {
      try await client.call("look", [:], isStopped: { ContinuousClock.now - began > .milliseconds(200) })
    }
    #expect(ContinuousClock.now - began < .seconds(5))
    await client.close()
  }

  @Test func headersHoldPlainCharactersOnly() {
    #expect(WebTransport.header("plain words") == "plain words")
    #expect(WebTransport.header(" x").hasPrefix("=?base64?") && WebTransport.header("a\nb").hasPrefix("=?base64?"))
    #expect(WebTransport.header("=?base64?eA==?=") != "=?base64?eA==?=")
    let schema: JSONValue = [
      "properties": [
        "a": ["x-mcp-header": "A b"], "c": ["properties": ["d": ["x-mcp-header": "D"]]], "e": ["type": "string"],
      ]
    ]
    #expect(WebTransport.wanted(in: schema).map(\.name) == ["D"])
    #expect(WebTransport.wanted(in: schema).first?.path == ["c", "d"])
  }

  /// Open servers on the web, both editions. Only by hand: SOSIA_LIVE_CONNECTORS=1.
  @Test(
    .enabled(if: ProcessInfo.processInfo.environment["SOSIA_LIVE_CONNECTORS"] == "1"),
    arguments: [
      "https://mcp.deepwiki.com/mcp", "https://docs.mcp.cloudflare.com/mcp", "https://learn.microsoft.com/api/mcp",
      "https://huggingface.co/mcp",
    ])
  func openServersAnswer(_ address: String) async throws {
    let url = try #require(URL(string: address))
    #expect(try await ServiceSignIn.signIn(to: url, named: "it", open: { _ in }) == nil)
    let client = Self.client(url)
    let tools = try await client.open(isStopped: { false })
    #expect(!tools.isEmpty)
    if let search = tools.first(where: { $0.name == "microsoft_docs_search" }) {
      let answer = try await client.call(search.name, ["query": "swift"], isStopped: { false })
      #expect(!answer.isError && answer.text.count > 200)
    }
    await client.close()
  }
}
