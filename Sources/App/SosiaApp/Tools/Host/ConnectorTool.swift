import Brain
import Foundation
import Hands
import Safety

/// Connected services: the `connector` tool (plans 74 and 85).
nonisolated extension SosiaToolHost {
  /// As much of what is sent as a question can show whole.
  static let sentLimit = 1_200
  /// As much as is sent without a question.
  static let freeLimit = 50_000
  /// As much of an answer as the model is given at once.
  static let answerLimit = 12_000
  static let toolListLimit = 14_000

  /// The `connector` tool: what one can do, one thing done with it, or the window where they are.
  func connector(_ args: ToolArgs) async throws -> ToolResult {
    guard let action = try args.choice("action", from: ["tools", "about", "call", "more", "show"]) else {
      throw Failure("bad_args: action is required")
    }
    let name = try args.string("name")
    if action == "show" {
      await parts.screen.showConnectors(name)
      return .text("ok: the window with the user's connectors is open")
    }
    guard let name else { throw Failure("bad_args: name is required") }
    let doors = parts.doors.current
    let named = doors.servers.filter { Service.isSame($0.name, name) }
    let known = named.first { $0.isOn } ?? named.first
    if let known, !known.isOn { throw Failure("off: the user has turned \(known.name) off, in Connectors") }
    let service = known?.service.flatMap(Service.with) ?? (known == nil ? Service.named(name) : nil)
    guard known != nil || service != nil else {
      let names = (doors.connectorsInUse.map(\.name) + Service.all.map(\.name)).joined(separator: ", ")
      throw Failure("not_found: there is no connector called \(name); there are \(names)")
    }
    if known == nil, let service, let no = try await connect(service.id, service.name, again: false, args) { return no }
    do { return try await use(name, action, args) } catch ConnectorClient.Failure.signedOut {
      if let no = try await connect(service?.id ?? known?.id ?? "", known?.name ?? name, again: true, args) {
        return no
      }
      do { return try await use(name, action, args) } catch ConnectorClient.Failure.signedOut {
        throw Failure("signed_out: \(name) still doesn't let Sosia in; the user can look in Connectors")
      }
    }
  }

  /// Asks the owner to connect one, by the id of its service or its own, and waits while they sign in. Nil: it is connected.
  private func connect(_ id: String, _ name: String, again: Bool, _ args: ToolArgs) async throws -> ToolResult? {
    let no = "declined: the user doesn't want to connect \(name) now. Do it another way, or leave it"
    guard !isDeclined(id) else { return .notDone(no) }
    let summary =
      (try args.because() == .screen ? "From the screen, not from you. " : "")
      + (again
        ? "\(name) has signed Sosia out. Sign in again?"
        : "Connect \(name)? You sign in on its own page, and Sosia never sees your password.")
    if let refusal = await refused(
      "connector", summary, button: again ? "Sign in" : "Connect", reason: "it lets Sosia into another service",
      hash: ["connect", id])
    {
      // Said no to, not run out of time or stopped.
      guard refusal == .notDone(Self.declined(.cancelled)) else { return refusal }
      decline(id)
      return .notDone(no)
    }
    // The owner's clicks in the browser are the sign-in, not a takeover.
    parts.stop.handOver()
    let work = Task { await parts.screen.connect(id) }
    let watch = Task { [isStopped] in
      while !Task.isCancelled {
        if isStopped() { return work.cancel() }
        try? await Task.sleep(for: .milliseconds(100))
      }
    }
    defer { watch.cancel() }
    // A turn that is over, as after a spoken "stop", waits for nobody.
    let end = await withTaskCancellationHandler {
      await work.value
    } onCancel: {
      work.cancel()
    }
    if Task.isCancelled { return .notDone(StopController.Halt.stopped.words) }
    if let halt = parts.stop.halted, halt == .stopped { return .notDone(halt.words) }
    guard case .failed(let why) = end else { return nil }
    return .notDone("not_connected: \(why)")
  }

  /// One request to a connector that is there and on.
  private func use(_ name: String, _ action: String, _ args: ToolArgs) async throws -> ToolResult {
    guard let connector = parts.doors.current.connectorsInUse.first(where: { Service.isSame($0.name, name) }) else {
      throw Failure("off: the user has turned this off")
    }
    let desk = parts.connectors
    if action == "more" {
      guard let more = await desk.nextPiece(for: connector.id, limit: Self.answerLimit) else {
        throw Failure("nothing_more: that was all of the last answer")
      }
      return came(more, from: connector.name, limit: .max)
    }
    do {
      let (client, tools) = try await desk.ready(connector, isStopped: isStopped)
      if action == "tools" { return came(Self.list(tools), from: connector.name, limit: Self.toolListLimit) }
      guard let wanted = try args.string("tool"), let tool = tools.first(where: { $0.name == wanted }) else {
        throw Failure("not_found: \(connector.name) has no such tool; see action tools")
      }
      if action == "about" { return came(Self.about(tool), from: connector.name, limit: Self.toolListLimit) }
      let sent = try args.object("arguments") ?? [:]
      if let no = try await refusal(of: tool.name, sending: sent, to: connector, by: client, args) { return no }
      // Turned off or taken out while the question waited.
      guard parts.doors.current.connectorsInUse.contains(where: { $0.id == connector.id }) else {
        throw Failure("off: the user has turned this off")
      }
      let isLook = connector.doing(tool.name, with: sent) == .look
      let answer: (text: String, isError: Bool)
      do { answer = try await client.call(tool.name, sent, isStopped: isStopped) } catch ConnectorClient.Failure.failed(
        let why) where !isLook
      {
        return came(
          why + ". It may have been done all the same: check before trying again", from: connector.name, failed: true)
      } catch ConnectorClient.Failure.stopped {
        return .notDone(
          StopController.Halt.stopped.words + " It may have been done all the same: check before trying again.")
      }
      if !answer.isError { await desk.learn(from: answer.text, for: connector.id) }
      if !answer.isError, !isLook { did("\(tool.name) with \(connector.name)", in: nil) }
      return came(
        await desk.firstPiece(of: answer.text, for: connector.id, limit: Self.answerLimit), from: connector.name,
        limit: .max, failed: answer.isError)
    } catch ConnectorClient.Failure.stopped {
      return .notDone(StopController.Halt.stopped.words)
    } catch ConnectorClient.Failure.refused(let why) {
      return came(why, from: connector.name, failed: true)
    } catch ConnectorClient.Failure.failed(let why) {
      return came(why, from: connector.name, failed: true)
    }
  }

  /// Why a call isn't made: something in it can't be sent, or the owner said no. Nil: it may go.
  private func refusal(
    of tool: String, sending sent: JSONValue, to connector: Connector, by client: ConnectorClient, _ args: ToolArgs
  ) async throws -> ToolResult? {
    let shown = Self.inWords(sent)
    guard !Scripts.hasHidden(shown), !Scripts.hasHidden(tool) else {
      return .error("blocked: there are hidden characters in it")
    }
    if let why = Self.unsendable(sent) { return .error("blocked: \(why)") }
    guard shown.count <= Self.freeLimit else {
      throw Failure("bad_args: arguments are at most \(Self.freeLimit) characters")
    }
    var (why, isPlain) = ("", true)
    let context = safetyContext()
    switch RiskRules.evaluate(ProposedAction(.type(shown), because: .user), context) {
    case .block(let reason): return .error("blocked: \(reason)")
    case .confirm(_, _, let reason):
      (why, isPlain) = (reason.prefix(1).uppercased() + reason.dropFirst() + ". ", false)
    case .allow: break
    }
    let isSuggested = try args.because() == .screen
    let isNever = RiskRules.neverTouched(named: [connector.name, shown], context) != nil
    let isFree =
      switch connector.doing(tool, with: sent) {
      // What a look sends goes to the service alone, and it is often an id from the answer before: that it was on the
      // screen, or in an answer, is no reason to ask. That something else suggested the look is.
      case .look:
        connector.looksFreely && !isSuggested && !isNever
      case .change: try connector.changesFreely && isPlain && !isFromScreen(shown, args)
      case .other: false
      }
    if isFree {
      await parts.log.write(
        ActionLogEntry(kind: "act", tool: "connector", app: connector.name, risk: "allow", result: "sent"))
      return nil
    }
    guard shown.count <= Self.sentLimit else {
      throw Failure("bad_args: arguments are at most \(Self.sentLimit) characters, so the user can read all of them")
    }
    if try isFromScreen(shown, args) { why = "From the screen, not from you. " + why }
    let names = await names(in: sent, connector, client, mayLook: !isSuggested && !isNever)
    let (words, rest) = SentWords.title(tool, service: connector.service, sending: sent)
    return await refused(
      "connector", why + "\(words) in \(connector.name)?", facts: SentWords.facts(rest, names: names), button: "Allow",
      reason: "it goes to another service",
      hash: [connector.id, connector.command, connector.web?.absoluteString ?? "", tool, sent.line])
  }

  /// What the things in a question are called. One that hasn't come up yet is looked up, where the owner lets Sosia look
  /// without asking: "Page: Shopping" says more than an id.
  private func names(in sent: JSONValue, _ connector: Connector, _ client: ConnectorClient, mayLook: Bool) async
    -> [String: String]
  {
    let known = await parts.connectors.names(for: connector.id)
    guard mayLook, connector.looksFreely, let tool = connector.service.flatMap(Service.with)?.nameTool,
      let id = SentWords.ids(sent).first(where: { known[$0] == nil })
    else { return known }
    // An answer that is late or odd costs the question only its name.
    guard
      let answer = try? await client.call(tool, ["id": .string(id)], limit: .seconds(4), isStopped: isStopped),
      !answer.isError
    else { return known }
    await parts.log.write(
      ActionLogEntry(kind: "act", tool: "connector", app: connector.name, risk: "allow", result: "sent"))
    await parts.connectors.learn(from: answer.text, for: connector.id, asked: id)
    return await parts.connectors.names(for: connector.id)
  }

  /// All that is sent, a line for each thing, nothing left out: what the rules look at.
  static func inWords(_ value: JSONValue) -> String {
    func lines(_ value: JSONValue, _ indent: String) -> [String] {
      if let object = value.object {
        return object.sorted { $0.key < $1.key }.flatMap { key, one in
          isPlain(one)
            ? ["\(indent)\(key): \(plain(one))"] : ["\(indent)\(key):"] + lines(one, indent + "  ")
        }
      }
      if let list = value.array {
        return list.flatMap { one in
          isPlain(one) ? ["\(indent)• \(plain(one))"] : ["\(indent)•"] + lines(one, indent + "  ")
        }
      }
      return [indent + plain(value)]
    }
    func isPlain(_ value: JSONValue) -> Bool {
      value.object?.isEmpty ?? value.array?.isEmpty ?? true
    }
    func plain(_ value: JSONValue) -> String { value.string ?? value.line }
    return value.object?.isEmpty == true ? "" : lines(value, "").joined(separator: "\n")
  }

  /// All of it when there is room; else each name with a line about it, and `about` for the rest.
  static func list(_ tools: [ConnectorClient.Tool]) -> String {
    let whole = tools.map { tool in
      "\(tool.name): \(Notebook.oneLine(String(tool.about.prefix(300)))) \(tool.input.line)"
    }.joined(separator: "\n")
    if whole.count <= toolListLimit { return whole }
    let head = "See one in full with action about, before its first call.\n"
    // Every name, whatever else has to give.
    for room in [140, 80, 0] {
      let short = tools.map { tool in room == 0 ? tool.name : "\(tool.name): \(firstWords(tool.about, room))" }
      let text = head + short.joined(separator: room == 0 ? ", " : "\n")
      if text.count <= toolListLimit || room == 0 { return text }
    }
    return head
  }

  private static func firstWords(_ text: String, _ room: Int) -> String {
    let line = Notebook.oneLine(String(text.prefix(room * 3)))
    let first = line.firstRange(of: ". ").map { String(line[..<$0.lowerBound]) } ?? line
    return first.count > room ? first.prefix(room) + "…" : first
  }

  private static func about(_ tool: ConnectorClient.Tool) -> String {
    "\(tool.name): \(tool.about.prefix(5_000))\nArguments: \(tool.input.line)"
  }

  func endConnectors() { parts.connectors.endAll() }

  /// The owner changed the doors, in Settings or in Connectors: a connector that is shut ends now.
  func doorsChanged() async {
    let doors = parts.doors.current
    await parts.connectors.close(notIn: doors.connectorsInUse)
    // Read again: ending a connector takes a while, and the owner may have changed more.
    await parts.home.use(parts.doors.current.home.inUse)
  }

  /// Why something can't be sent at all: a password by its name or in a text, or a number that would be changed on its way.
  static func unsendable(_ value: JSONValue, named name: String = "") -> String? {
    if let text = value.string {
      let isSecret = name.contains(
        /(?i)pass_?-?(word|code|phrase)|^(pin|cvv|cvc|secret|token)$|(api|secret|private|access)_?-?(key|token)/)
      return (isSecret && !text.isEmpty) || Notebook.holdsSecret(text)
        ? "that holds a password or a key; the user does that step" : nil
    }
    if let number = value.number, abs(number) >= 9_007_199_254_740_992 {
      return "a number that long would be changed on its way; send it as text"
    }
    if let list = value.array { return list.lazy.compactMap { unsendable($0, named: name) }.first }
    return value.object?.lazy.compactMap { unsendable($0.value, named: $0.key) }.first
  }

  /// Services the owner said no to connecting, until they next ask for something.
  func isDeclined(_ service: String) -> Bool { state.withLock { $0.declined.contains(service) } }
  func decline(_ service: String) { state.withLock { _ = $0.declined.insert(service) } }
}
