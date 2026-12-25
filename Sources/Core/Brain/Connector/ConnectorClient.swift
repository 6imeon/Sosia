import Foundation

/// Talks to one connector over the Model Context Protocol: a program the owner added, by its standard input and output (plan
/// 74), or a service on the web (plan 85). Everything it says is data from outside.
public actor ConnectorClient {
  public struct Tool: Sendable, Equatable {
    public var name: String
    public var about: String
    public var input: JSONValue
  }

  public enum Failure: Error, Equatable {
    case stopped
    /// The service no longer lets Sosia in.
    case signedOut
    /// In words for the model or for the owner. What was asked may have been done all the same.
    case failed(String)
    /// The same, when it certainly wasn't done: turned down, or never sent.
    case refused(String)
  }

  public static let toolLimit = 200

  private let transport: any LineTransport
  /// Its secret, taken out of whatever it says.
  private let secret: String?
  private var next = 0
  private var waiting: [Int: CheckedContinuation<JSONValue, any Error>] = [:]
  private var reader: Task<Void, Never>?
  private var ended = false

  public init(transport: any LineTransport, secret: String? = nil) {
    self.transport = transport
    self.secret = secret.flatMap { $0.count >= 6 ? $0 : nil }
  }

  /// Starts the owner's command. It is split as a shell would split plain words and quotes, and no shell runs it. It gets
  /// only the few settings a program needs, and the one the owner gave with it.
  public static func start(_ command: String, setting: String?) throws(Failure) -> ConnectorClient {
    let words = try split(command)
    // Not said back: it may be the secret itself.
    if let first = words.first, Self.setting(first) != nil {
      throw .failed("the command starts with a setting, NAME=value; put that in Secret, and the rest in Command")
    }
    guard let first = words.first, let program = find(first) else {
      throw .failed("there is no program called \(words.first ?? "that")")
    }
    let own = ProcessInfo.processInfo.environment
    var environment = own.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG"].contains($0.key) }
    environment["PATH"] = folders.joined(separator: ":")
    if let setting {
      guard let pair = Self.setting(setting) else { throw .failed("the secret is given as NAME=value") }
      environment[pair.name] = pair.value
    }
    do {
      return ConnectorClient(
        transport: try ChildProcess(
          executable: program, arguments: Array(words.dropFirst()), environment: environment,
          directory: own["HOME"] ?? "/"), secret: setting.flatMap(Self.setting)?.value)
    } catch { throw .failed("\(first) couldn't be started") }
  }

  /// Where the owner's tools are; an app started from the Dock isn't told.
  static let folders: [String] = {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return ["/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
  }()

  private static func find(_ name: String) -> String? {
    let path = (name as NSString).expandingTildeInPath
    let places = path.contains("/") ? [path] : folders.map { $0 + "/" + path }
    return places.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  /// "NAME=value".
  public static func setting(_ text: String) -> (name: String, value: String)? {
    guard
      let match = text.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: /([A-Za-z_][A-Za-z0-9_]*)=(.+)/)
    else { return nil }
    return (String(match.1), String(match.2))
  }

  /// A command's words: spaces part them, but for those in quotes.
  public static func split(_ command: String) throws(Failure) -> [String] {
    var words: [String] = []
    var (word, quote): (String?, Character?) = (nil, nil)
    for letter in command {
      if let open = quote {
        if letter == open { quote = nil } else { word = (word ?? "") + String(letter) }
      } else if letter == "\"" || letter == "'" {
        (quote, word) = (letter, word ?? "")
      } else if letter.isWhitespace {
        if let done = word { words.append(done) }
        word = nil
      } else {
        word = (word ?? "") + String(letter)
      }
    }
    guard quote == nil else { throw .failed("a quote in the command isn't closed") }
    if let done = word { words.append(done) }
    return words
  }

  // MARK: What it can do

  /// Says hello and asks for its tools. `limit` covers all of it: a program fetched on first use takes a while.
  public func open(limit: Duration = .seconds(40), isStopped: @escaping @Sendable () -> Bool = { false }) async throws
    -> [Tool]
  {
    listen()
    let end = ContinuousClock.now + limit
    _ = try await ask(
      "initialize",
      [
        "protocolVersion": .string(McpServer.protocolVersion), "capabilities": [:],
        "clientInfo": ["name": "Sosia", "version": "1"],
      ], until: end, isStopped)
    send(["jsonrpc": "2.0", "method": "notifications/initialized"])
    var (tools, page): ([Tool], JSONValue?) = ([], nil)
    repeat {
      let answer = try await ask("tools/list", page.map { ["cursor": $0] } ?? [:], until: end, isStopped)
      for tool in answer["tools"]?.array ?? [] {
        // Its name is shown in a question: only a plain one.
        guard let name = tool["name"]?.string, name.wholeMatch(of: /[A-Za-z0-9_.\/-]{1,128}/) != nil else { continue }
        tools.append(
          Tool(name: name, about: cleaned(tool["description"]?.string ?? ""), input: tool["inputSchema"] ?? [:]))
      }
      page = answer["nextCursor"].flatMap { $0.string == nil ? nil : $0 }
    } while page != nil && tools.count < Self.toolLimit
    return Array(tools.prefix(Self.toolLimit))
  }

  /// Runs a tool, and gives what it said.
  public func call(
    _ tool: String, _ arguments: JSONValue, limit: Duration = .seconds(60),
    isStopped: @escaping @Sendable () -> Bool = { false }
  ) async throws -> (text: String, isError: Bool) {
    let answer = try await ask(
      "tools/call", ["name": .string(tool), "arguments": arguments], until: .now + limit, isStopped)
    if answer["inputRequests"]?.object?.isEmpty == false {
      return ("It asks for something more, which Sosia can't give here. It wasn't done.", true)
    }
    if answer["content"]?.array?.isEmpty != false, let data = answer["structuredContent"] {
      return (cleaned(data.line), answer["isError"]?.bool == true)
    }
    let parts = (answer["content"]?.array ?? []).map { part in
      part["text"]?.string ?? part["resource"]?["text"]?.string ?? "(\(part["type"]?.string ?? "something"), not shown)"
    }
    return (cleaned(parts.joined(separator: "\n")), answer["isError"]?.bool == true)
  }

  private func cleaned(_ text: String) -> String { secret.map { text.replacing($0, with: "•••") } ?? text }

  /// At once, from anywhere, as when Sosia quits.
  public nonisolated func kill() { transport.kill() }

  public func close() {
    reader?.cancel()
    transport.kill()
    end()
  }

  public var isOpen: Bool { !ended }

  // MARK: The wire

  private func listen() {
    guard reader == nil else { return }
    let lines = transport.lines
    reader = Task { [weak self] in
      for await line in lines { await self?.heard(line) }
      await self?.end()
    }
  }

  private func send(_ message: JSONValue) { transport.writeLine(message.line) }

  private func heard(_ line: String) {
    guard let message = JSONValue.parse(line) else { return }
    if message["method"]?.string != nil {
      // It may ask whether Sosia is there. Anything else it asks for, Sosia doesn't do.
      guard let id = message["id"] else { return }
      send(
        message["method"]?.string == "ping"
          ? ["jsonrpc": "2.0", "id": id, "result": [:]]
          : ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "not supported"]])
      return
    }
    guard let id = message["id"]?.whole, let waiter = waiting.removeValue(forKey: id) else { return }
    // The line's own words, from a line that is Sosia's: a program can't give them.
    if transport is WebTransport, let why = message[WebTransport.own]?.string {
      let isUndone = message[WebTransport.undone]?.bool == true
      waiter.resume(
        throwing: why == WebTransport.signedOut ? Failure.signedOut : isUndone ? .refused(why) : .failed(why))
    } else if let error = message["error"] {
      waiter.resume(
        throwing: Failure.refused("it said: \(cleaned(String((error["message"]?.string ?? "an error").prefix(400))))"))
    } else {
      waiter.resume(returning: message["result"] ?? [:])
    }
  }

  private func end() {
    ended = true
    for waiter in waiting.values { waiter.resume(throwing: Failure.failed("it has stopped running")) }
    waiting = [:]
  }

  private func ask(
    _ method: String, _ params: JSONValue, until end: ContinuousClock.Instant,
    _ isStopped: @escaping @Sendable () -> Bool
  ) async throws -> JSONValue {
    guard !ended else { throw Failure.failed("it has stopped running") }
    next += 1
    let id = next
    let watch = Task { [weak self] in
      while !Task.isCancelled {
        if isStopped() { return await self?.giveUp(id, .stopped) ?? () }
        if ContinuousClock.now > end { return await self?.giveUp(id, .failed("it didn't answer in time")) ?? () }
        try? await Task.sleep(for: .milliseconds(50))
      }
    }
    defer { watch.cancel() }
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        waiting[id] = continuation
        send(["jsonrpc": "2.0", "id": .number(Double(id)), "method": .string(method), "params": params])
        if Task.isCancelled { giveUp(id, .stopped) }
      }
    } onCancel: {
      Task { await self.giveUp(id, .stopped) }
    }
  }

  private func giveUp(_ id: Int, _ why: Failure) {
    guard let waiter = waiting.removeValue(forKey: id) else { return }
    send(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": .number(Double(id))]])
    waiter.resume(throwing: why)
  }
}
