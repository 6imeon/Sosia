import Foundation
import Synchronization

// A program of a coding agent's as Sosia drives it: `codex app-server` (docs/research/openai-and-any-model.md §2) and
// `grok agent stdio` (docs/research/grok-build.md), `opencode acp` and `hermes acp` (docs/research/opencode-and-hermes.md).
// JSON-RPC, one object a line, each side asking the other.

/// The two-way line to one such process.
final class AppServer: Sendable {
  enum Incoming: Sendable, Equatable {
    /// The program asks Sosia something; `respond` or `refuse` answers it by its id.
    case request(id: JSONValue, method: String, params: JSONValue)
    case notice(method: String, params: JSONValue)
    /// The answer to what `begin` asked, in its place among the rest.
    case answer(id: String, Result<JSONValue, Failure>)
  }

  /// An error answer, or none in time.
  struct Failure: Error, Equatable {
    var message: String
    var code: Int?
    /// What more it said, in whatever shape.
    var detail: JSONValue?
    static let ended = Failure(message: "the program ended")
    static let late = Failure(message: "no answer in time")
  }

  private struct Asked {
    var count = 0
    var waiting: [String: CheckedContinuation<JSONValue, any Error>] = [:]
    /// Those whose answers go to `incoming`.
    var begun: Set<String> = []
    var ended = false
    var skipsNotices = false
  }

  /// What the program sends unasked, in order. Ends when the program does.
  let incoming: AsyncStream<Incoming>
  private let output: AsyncStream<Incoming>.Continuation
  private let transport: any LineTransport
  private let asked = Mutex(Asked())
  /// How long an answer may take, unless the request says otherwise.
  private let patience: Duration
  /// Whether each message says which JSON-RPC it is. One program wants it, the other leaves it out.
  private let saysVersion: Bool

  init(_ transport: any LineTransport, patience: Duration = .seconds(20), saysVersion: Bool = false) {
    self.transport = transport
    self.patience = patience
    self.saysVersion = saysVersion
    (incoming, output) = AsyncStream<Incoming>.makeStream()
    let lines = transport.lines
    Task { [weak self] in
      for await line in lines { self?.receive(line) }
      self?.end()
    }
  }

  deinit {
    transport.kill()
    output.finish()
  }

  /// Asks and waits for the answer.
  @discardableResult
  func request(_ method: String, _ params: JSONValue = [:], timeout: Duration? = nil) async throws -> JSONValue {
    let id = nextID()
    let timeout = timeout ?? patience
    let timer = Task { [weak self] in
      try await Task.sleep(for: timeout)
      self?.settle(id, .failure(Failure.late))
    }
    defer { timer.cancel() }
    return try await withCheckedThrowingContinuation { continuation in
      let open = asked.withLock { asked in
        guard !asked.ended else { return false }
        asked.waiting[id] = continuation
        return true
      }
      guard open else { return continuation.resume(throwing: Failure.ended) }
      if !write(["id": .string(id), "method": .string(method), "params": params]) {
        settle(id, .failure(Failure.ended))
      }
    }
  }

  /// Asks something that may take hours. The answer comes in `incoming`, after all that was sent before it.
  func begin(_ method: String, _ params: JSONValue) -> String {
    let id = nextID()
    asked.withLock { _ = $0.begun.insert(id) }
    write(["id": .string(id), "method": .string(method), "params": params])
    return id
  }

  private func nextID() -> String {
    asked.withLock { asked in
      asked.count += 1
      return "sosia-\(asked.count)"
    }
  }

  func notify(_ method: String, _ params: JSONValue? = nil) {
    write(["method": .string(method)].merging(params.map { ["params": $0] } ?? [:]) { $1 })
  }

  func respond(_ id: JSONValue, _ result: JSONValue) { write(["id": id, "result": result]) }

  func refuse(_ id: JSONValue, _ message: String) {
    write(["id": id, "error": ["code": -32_601, "message": .string(message)]])
  }

  /// Whether notices are left out of `incoming`: a program may tell a whole conversation again as it opens it.
  func skipNotices(_ skips: Bool) { asked.withLock { $0.skipsNotices = skips } }

  func kill() { transport.kill() }

  @discardableResult
  private func write(_ message: [String: JSONValue]) -> Bool {
    let version: [String: JSONValue] = saysVersion ? ["jsonrpc": "2.0"] : [:]
    return transport.writeLine(JSONValue.object(message.merging(version) { $1 }).line)
  }

  private func settle(_ id: String, _ result: Result<JSONValue, Failure>) {
    let (waiting, isBegun) = asked.withLock { asked in
      (asked.waiting.removeValue(forKey: id), asked.begun.remove(id) != nil)
    }
    if isBegun { output.yield(.answer(id: id, result)) }
    waiting?.resume(with: result.mapError { $0 as any Error })
  }

  private func receive(_ line: String) {
    guard let message = JSONValue.parse(line) else { return }
    if let method = message["method"]?.string {
      let params = message["params"] ?? [:]
      if let id = message["id"] {
        output.yield(.request(id: id, method: method, params: params))
      } else if !asked.withLock({ $0.skipsNotices }) {
        output.yield(.notice(method: method, params: params))
      }
    } else if let id = message["id"]?.string {
      if let error = message["error"] {
        settle(
          id,
          .failure(
            Failure(message: error["message"]?.string ?? "refused", code: error["code"]?.whole, detail: error["data"])))
      } else {
        settle(id, .success(message["result"] ?? [:]))
      }
    }
  }

  private func end() {
    let waiting = asked.withLock { asked in
      asked.ended = true
      defer { asked.waiting = [:] }
      return asked.waiting
    }
    for (_, continuation) in waiting { continuation.resume(throwing: Failure.ended) }
    output.finish()
  }
}
