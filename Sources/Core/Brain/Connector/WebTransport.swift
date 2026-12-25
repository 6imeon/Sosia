import Foundation
import Synchronization

/// The line to a connector on the web (plan 85): each message is a POST, and the answer comes back as JSON or as a stream of
/// events. It speaks the protocol's older editions, with a greeting, and the one of 2026-07-28, without.
public final class WebTransport: LineTransport {
  /// The key to send, or nil for a server open to all. `refused` is one the server has just turned down.
  public typealias Key = @Sendable (_ refused: String?) async throws(KeyProblem) -> String?

  public enum KeyProblem: Error, Equatable {
    /// The service no longer lets Sosia in: only the owner can sign in again.
    case signedOut
    /// In words.
    case failed(String)
  }

  /// The field Sosia's own words about the line are in. Nothing a server sends is read from it.
  static let own = "sosia"
  static let signedOut = "signed_out"
  /// Beside those words, when the request certainly wasn't done.
  static let undone = "undone"
  /// The most of one answer that is read.
  static let limit = 4_000_000
  private static let modern = "2026-07-28"
  /// What an older server that isn't sure of the greeting says; a newer one says one of them to it.
  private static let notThatEdition: Set<Int> = [400, 404, 405, 406, 415, 422]

  public let lines: AsyncStream<String>
  private let output: AsyncStream<String>.Continuation
  private let queue: AsyncStream<JSONValue>.Continuation
  private let url: URL
  private let key: Key
  /// Told when the server turns Sosia away for good, so that whoever keeps the key knows.
  private let turnedAway: @Sendable () async -> Void
  private let session: URLSession

  private struct State {
    /// The older editions' mark for one conversation.
    var session: String?
    var version: String?
    var isModern = false
    /// Which of a tool's arguments the server also wants as headers.
    var headers: [String: [(path: [String], name: String)]] = [:]
    var tasks: [Int: Task<Void, Never>] = [:]
    var reader: Task<Void, Never>?
    var isOver = false
  }
  private let state = Mutex(State())

  public init(
    url: URL, configuration: URLSessionConfiguration = .ephemeral,
    turnedAway: @escaping @Sendable () async -> Void = {},
    key: @escaping Key
  ) {
    (self.url, self.key, self.turnedAway) = (url, key, turnedAway)
    configuration.httpShouldSetCookies = false
    configuration.timeoutIntervalForRequest = 65
    session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    (lines, output) = AsyncStream<String>.makeStream()
    let (messages, queue) = AsyncStream<JSONValue>.makeStream()
    self.queue = queue
    let reader = Task { [weak self] in
      for await message in messages { await self?.take(message) }
    }
    state.withLock { $0.reader = reader }
  }

  public func writeLine(_ text: String) -> Bool {
    guard let message = JSONValue.parse(text), !state.withLock({ $0.isOver }) else { return false }
    queue.yield(message)
    return true
  }

  public func closeInput() { queue.finish() }

  public func kill() {
    let (tasks, reader) = state.withLock { state in
      state.isOver = true
      defer { state.tasks = [:] }
      return (Array(state.tasks.values), state.reader)
    }
    reader?.cancel()
    for task in tasks { task.cancel() }
    queue.finish()
    output.finish()
    session.invalidateAndCancel()
  }

  /// In order: what tells the server something is with it before the next is sent. Requests don't wait for each other.
  private func take(_ message: JSONValue) async {
    if message["method"]?.string == "notifications/cancelled", let id = message["params"]?["requestId"]?.whole {
      // Closing the answer's stream is how the newer edition is told.
      state.withLock { $0.tasks.removeValue(forKey: id) }?.cancel()
    }
    guard let id = message["id"]?.whole, message["method"] != nil else {
      if !state.withLock({ $0.isModern }) { _ = try? await post(message, id: nil) }
      return
    }
    let task = Task { [weak self] in
      await self?.ask(message, id)
      _ = self?.state.withLock { $0.tasks.removeValue(forKey: id) }
    }
    state.withLock { state in
      if state.isOver { task.cancel() } else { state.tasks[id] = task }
    }
  }

  private func ask(_ message: JSONValue, _ id: Int) async {
    do {
      if let why = try await post(message, id: id) { say(why, id) }
    } catch KeyProblem.signedOut {
      say(Self.signedOut, id)
    } catch KeyProblem.failed(let why) {
      say(why, id, undone: true)
    } catch is CancellationError {
    } catch let error as URLError {
      guard error.code != .cancelled else { return }
      say(
        error.code == .notConnectedToInternet
          ? "this Mac is offline" : error.code == .timedOut ? "it didn't answer in time" : "it can't be reached now",
        id,
        undone: [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost].contains(error.code))
    } catch {
      say("it can't be reached now", id)
    }
  }

  private func say(_ why: String, _ id: Int, undone: Bool = false) {
    output.yield(
      (["jsonrpc": "2.0", "id": .number(Double(id)), Self.own: .string(why), Self.undone: .bool(undone)] as JSONValue)
        .line)
  }

  /// Sends one message and passes on what comes back. Gives why there was no answer, in words.
  private func post(_ message: JSONValue, id: Int?) async throws -> String? {
    var token = try await key(nil)
    var (bytes, response) = try await session.bytes(for: request(message, token))
    if response.status == 401, let refused = token {
      token = try await key(refused)
      (bytes, response) = try await session.bytes(for: request(message, token))
    }
    if response.status == 401 {
      await turnedAway()
      throw KeyProblem.signedOut
    }
    guard let id else { return nil }
    let isGreeting = message["method"]?.string == "initialize"
    if isGreeting, Self.notThatEdition.contains(response.status) {
      // It has no greeting: the newer edition. The client hears a plain yes, and the next message shows whether it's so.
      state.withLock { $0.isModern = true }
      output.yield((["jsonrpc": "2.0", "id": .number(Double(id)), "result": [:]] as JSONValue).line)
      return nil
    }
    guard (200..<300).contains(response.status) else {
      return try await problem(response, bytes, id)
    }
    if isGreeting {
      state.withLock { $0.session = response.value(forHTTPHeaderField: "Mcp-Session-Id") }
    }
    let isStream = response.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("event-stream") == true
    return try await isStream
      ? readEvents(bytes, id, message) : readWhole(bytes, id, message)
  }

  private func readWhole(_ bytes: URLSession.AsyncBytes, _ id: Int, _ message: JSONValue) async throws -> String? {
    guard let text = try await Self.text(bytes) else { return "its answer was too long" }
    guard let answer = JSONValue.parse(text) else { return "its answer made no sense" }
    pass(answer, message)
    return answer["id"]?.whole == id ? nil : "it gave no answer"
  }

  /// Read by the byte: `lines` also parts text at characters that JSON may hold as they are, such as U+2028.
  private func readEvents(_ bytes: URLSession.AsyncBytes, _ id: Int, _ message: JSONValue) async throws -> String? {
    var (line, data, size, wasReturn) = ([UInt8](), "", 0, false)
    /// An event is over at an empty line. Gives whether it was the answer.
    func take() -> Bool {
      defer { line = [] }
      guard line.isEmpty else {
        let text = String(decoding: line, as: UTF8.self)
        if text.hasPrefix("data:") {
          data += (data.isEmpty ? "" : "\n") + text.dropFirst(text.hasPrefix("data: ") ? 6 : 5)
        }
        return false
      }
      defer { data = "" }
      guard let said = JSONValue.parse(data) else { return false }
      pass(said, message)
      return said["id"]?.whole == id && said["method"] == nil
    }
    for try await byte in bytes {
      size += 1
      guard size <= Self.limit else { return "its answer was too long" }
      let isEnd = byte == 0x0A || byte == 0x0D
      let isSecondHalf = byte == 0x0A && wasReturn
      wasReturn = byte == 0x0D
      if isSecondHalf { continue }
      if !isEnd { line.append(byte) } else if take() { return nil }
    }
    // The last event may end with the stream.
    if !line.isEmpty { _ = take() }
    return take() ? nil : "it stopped before it had answered"
  }

  private func pass(_ said: JSONValue, _ asked: JSONValue) {
    if said["method"] == nil {
      state.withLock { state in
        switch asked["method"]?.string {
        case "initialize": state.version = said["result"]?["protocolVersion"]?.string
        case "tools/list" where state.isModern:
          for tool in said["result"]?["tools"]?.array ?? [] {
            guard let name = tool["name"]?.string else { continue }
            state.headers[name] = Self.wanted(in: tool["inputSchema"] ?? [:])
          }
        default: break
        }
      }
    }
    // Sosia's own field isn't a server's to use.
    var said = said.object ?? [:]
    said[Self.own] = nil
    output.yield(JSONValue.object(said).line)
  }

  private func problem(_ response: HTTPURLResponse, _ bytes: URLSession.AsyncBytes, _ id: Int) async throws -> String? {
    let answer = try await Self.text(bytes, limit: 100_000).flatMap(JSONValue.parse)
    switch response.status {
    case 404 where state.withLock({ $0.session != nil }):
      // The older editions: the conversation has ended there. The next call begins another.
      say("the connection had run out, and nothing was done; try once more", id, undone: true)
      kill()
      return nil
    case 429:
      let wait = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
      say(
        "it has had too many requests" + (wait.map { "; try again in \($0) seconds" } ?? " for now"), id, undone: true)
      return nil
    case 403:
      say("it doesn't let Sosia do that", id, undone: true)
      return nil
    case 500...: return "it has a fault of its own now (\(response.status))"
    default: break
    }
    if let error = answer?["error"], error.object != nil {
      output.yield((["jsonrpc": "2.0", "id": .number(Double(id)), "error": error] as JSONValue).line)
      return nil
    }
    return "it answered \(response.status)"
  }

  private static func text(_ bytes: URLSession.AsyncBytes, limit: Int = limit) async throws -> String? {
    var data = Data()
    for try await byte in bytes {
      data.append(byte)
      if data.count > limit { return nil }
    }
    return String(decoding: data, as: UTF8.self)
  }

  // MARK: What is sent

  private func request(_ message: JSONValue, _ token: String?) -> URLRequest {
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    let (isModern, version, mark, wanted) = state.withLock { state in
      (
        state.isModern, state.version, state.session,
        message["params"]?["name"]?.string.flatMap { state.headers[$0] } ?? []
      )
    }
    guard isModern else {
      if let version { request.setValue(version, forHTTPHeaderField: "MCP-Protocol-Version") }
      if let mark { request.setValue(mark, forHTTPHeaderField: "Mcp-Session-Id") }
      request.httpBody = Data(message.line.utf8)
      return request
    }
    request.setValue(Self.modern, forHTTPHeaderField: "MCP-Protocol-Version")
    request.setValue(message["method"]?.string, forHTTPHeaderField: "Mcp-Method")
    if let name = message["params"]?["name"]?.string {
      request.setValue(Self.header(name), forHTTPHeaderField: "Mcp-Name")
    }
    for (path, name) in wanted {
      let value = path.reduce(message["params"]?["arguments"]) { $0?[$1] }
      let text = value?.string ?? value?.whole.map(String.init) ?? value?.bool.map { $0 ? "true" : "false" }
      if let text { request.setValue(Self.header(text), forHTTPHeaderField: "Mcp-Param-\(name)") }
    }
    var (whole, params) = (message.object ?? [:], message["params"]?.object ?? [:])
    params["_meta"] = [
      "io.modelcontextprotocol/protocolVersion": .string(Self.modern),
      "io.modelcontextprotocol/clientInfo": ["name": "Sosia", "version": "1"],
      "io.modelcontextprotocol/clientCapabilities": [:],
    ]
    whole["params"] = .object(params)
    request.httpBody = Data(JSONValue.object(whole).line.utf8)
    return request
  }

  /// A header holds plain characters only; anything else goes as the protocol says.
  static func header(_ value: String) -> String {
    let isPlain = value.utf8.allSatisfy { (0x20...0x7E).contains($0) }
    let isTrimmed = value.first != " " && value.last != " "
    let looksEncoded = value.lowercased().hasPrefix("=?base64?")
    return isPlain && isTrimmed && !looksEncoded ? value : "=?base64?\(Data(value.utf8).base64EncodedString())?="
  }

  /// The arguments a tool's schema marks with `x-mcp-header`, and where they are.
  static func wanted(in schema: JSONValue, _ path: [String] = []) -> [(path: [String], name: String)] {
    (schema["properties"]?.object ?? [:]).sorted { $0.key < $1.key }.flatMap { key, one in
      let here = path + [key]
      let name = one["x-mcp-header"]?.string.flatMap {
        $0.wholeMatch(of: /[A-Za-z0-9!#$%&'*+.^_`|~-]+/) == nil ? nil : $0
      }
      return (name.map { [(here, $0)] } ?? []) + wanted(in: one, here)
    }
  }
}

extension URLSession {
  fileprivate func bytes(for request: URLRequest) async throws -> (AsyncBytes, HTTPURLResponse) {
    let (bytes, response) = try await self.bytes(for: request, delegate: nil)
    guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    return (bytes, response)
  }
}

extension HTTPURLResponse {
  fileprivate var status: Int { statusCode }
}
