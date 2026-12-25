import Foundation
import Synchronization

// `codex app-server` as Sosia drives it (docs/research/openai-and-any-model.md §2): JSON-RPC, one object a line, each
// side asking the other.

/// The two-way line to one `codex app-server` process.
final class AppServer: Sendable {
  enum Incoming: Sendable, Equatable {
    /// Codex asks Sosia something; `respond` or `refuse` answers it by its id.
    case request(id: JSONValue, method: String, params: JSONValue)
    case notice(method: String, params: JSONValue)
  }

  /// An error answer, or none in time.
  struct Failure: Error, Equatable {
    var message: String
    static let ended = Failure(message: "the program ended")
    static let late = Failure(message: "no answer in time")
  }

  private struct Asked {
    var count = 0
    var waiting: [String: CheckedContinuation<JSONValue, any Error>] = [:]
    var ended = false
  }

  /// What Codex sends unasked, in order. Ends when the program does.
  let incoming: AsyncStream<Incoming>
  private let output: AsyncStream<Incoming>.Continuation
  private let transport: any LineTransport
  private let asked = Mutex(Asked())
  /// How long an answer may take, unless the request says otherwise.
  private let patience: Duration

  init(_ transport: any LineTransport, patience: Duration = .seconds(20)) {
    self.transport = transport
    self.patience = patience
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

  /// Asks Codex and waits for its answer.
  @discardableResult
  func request(_ method: String, _ params: JSONValue = [:], timeout: Duration? = nil) async throws -> JSONValue {
    let id = asked.withLock { asked in
      asked.count += 1
      return "sosia-\(asked.count)"
    }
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

  func notify(_ method: String) { write(["method": .string(method)]) }

  func respond(_ id: JSONValue, _ result: JSONValue) { write(["id": id, "result": result]) }

  func refuse(_ id: JSONValue, _ message: String) {
    write(["id": id, "error": ["code": -32_601, "message": .string(message)]])
  }

  func kill() { transport.kill() }

  @discardableResult
  private func write(_ message: JSONValue) -> Bool { transport.writeLine(message.line) }

  private func settle(_ id: String, _ result: Result<JSONValue, any Error>) {
    asked.withLock { $0.waiting.removeValue(forKey: id) }?.resume(with: result)
  }

  private func receive(_ line: String) {
    guard let message = JSONValue.parse(line) else { return }
    if let method = message["method"]?.string {
      let params = message["params"] ?? [:]
      if let id = message["id"] {
        output.yield(.request(id: id, method: method, params: params))
      } else {
        output.yield(.notice(method: method, params: params))
      }
    } else if let id = message["id"]?.string {
      if let error = message["error"] {
        settle(id, .failure(Failure(message: error["message"]?.string ?? "refused")))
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
