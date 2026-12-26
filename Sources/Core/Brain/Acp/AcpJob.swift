import Foundation
import Synchronization

/// A job handed over to the owner's own OpenCode or Hermes (plan 94): one process that speaks ACP, with one conversation, in
/// the job's folder. Each lists its steps with its own tool, so it needs none of Sosia's.
final class AcpJob: AgentWork {
  private struct State {
    var reader: AcpJobReader
    /// What it waits to be told, by the request's id.
    var asked: [String: AcpJobReader.Asked] = [:]
    var isOver = false
  }

  let events: AsyncStream<AgentWorkEvent>
  private let feed: AsyncStream<AgentWorkEvent>.Continuation
  private let server: AppServer
  private let program: AcpProgram
  private let session: String
  private let state: Mutex<State>
  private let end: @Sendable () -> Void

  private init(
    server: AppServer, program: AcpProgram, session: String, isResumed: Bool, tokens: Int?,
    end: @escaping @Sendable () -> Void
  ) {
    (self.server, self.program, self.session, self.end) = (server, program, session, end)
    state = Mutex(State(reader: AcpJobReader(program, session: session, isResumed: isResumed, tokens: tokens)))
    (events, feed) = AsyncStream.makeStream()
  }

  /// Opens the conversation on a program that has started, and gives it the words. A program that can't do it is ended.
  static func open(
    _ transport: any LineTransport, _ program: AcpProgram, session: ConversationNumber?, name: String, words: String,
    folder: URL, origin: ProjectOrigin = .new, tokens: Int? = 0, end: @escaping @Sendable () -> Void
  ) async throws -> AcpJob {
    let server = AppServer(transport, saysVersion: true)
    do {
      try await program.hello(server)
      server.skipNotices(true)
      var parameters: [String: JSONValue] = ["cwd": .string(folder.path), "mcpServers": []]
      if let session { parameters["sessionId"] = .string(session.text) }
      let answer = try await server.request(
        session == nil ? "session/new" : "session/resume", .object(parameters), timeout: .seconds(90))
      // Resuming answers with no number: it is the one asked for.
      guard let id = session?.text ?? answer["sessionId"]?.string, let number = ConversationNumber(id) else {
        throw AppServer.Failure(message: "no conversation")
      }
      if let mode = program.mode {
        // One that is carried on has it from before, and may refuse it while its last turn winds down.
        do { try await server.request("session/set_mode", ["sessionId": .string(id), "modeId": .string(mode)]) } catch {
          if session == nil { throw error }
        }
      }
      if session == nil, let naming = program.naming {
        let line = "\(naming) \(name.replacing(/\s+/, with: " "))"
        _ = try? await server.request(
          "session/prompt", ["sessionId": .string(id), "prompt": [["type": "text", "text": .string(line)]]])
      }
      server.skipNotices(false)
      try Task.checkCancellation()
      let job = AcpJob(
        server: server, program: program, session: id, isResumed: session != nil, tokens: tokens, end: end)
      job.prompt(program.prompt(words, brief: session == nil ? program.brief(origin) : nil))
      job.listen()
      job.feed.yield(.began(number))
      return job
    } catch {
      end()
      let failure = error as? AppServer.Failure
      if session != nil, let failure, program.isGone(failure) { throw ConversationGone() }
      let known = failure?.code == AcpJobReader.signedOut ? program.words.signedOut : nil
      throw BrainFailure((error as? JobTrouble)?.words ?? known ?? program.words.notStarting)
    }
  }

  // MARK: AgentWork

  func say(_ words: String) {
    state.withLock { state in
      guard !state.isOver, !state.reader.holds(words) else { return }
      let id =
        switch program.steering {
        case .request(let method):
          server.begin(method, ["sessionId": .string(session), "prompt": program.prompt(words)])
        case .command(let command, _):
          server.begin(
            "session/prompt",
            ["sessionId": .string(session), "prompt": [["type": "text", "text": .string("\(command) \(words)")]]])
        }
      state.reader.said(words, by: id)
    }
  }

  func answer(_ id: String, _ answers: [String: String]) {
    state.withLock { state in
      // A form given back empty ends its turn, as a no does.
      if program.stopsAtNo, let words = state.asked[id]?.unsaid(answers) { state.reader.onward = words }
    }
    _ = reply(id) { $0.answered(answers) }
  }
  func allow(_ id: String) { _ = reply(id) { $0.allowed() } }

  /// It is told why, so that it goes on without the step: by itself it would stop there.
  func refuse(_ id: String, because: String) {
    if program.stopsAtNo { state.withLock { $0.reader.onward = because } }
    guard reply(id, { $0.refused() }) else { return }
    if !program.stopsAtNo { say(because) }
  }

  private func reply(_ id: String, _ make: (AcpJobReader.Asked) -> JSONValue?) -> Bool {
    let found = state.withLock { state -> (request: JSONValue, answer: JSONValue)? in
      guard !state.isOver, let asked = state.asked[id], let answer = make(asked) else { return nil }
      state.asked[id] = nil
      return (asked.request, answer)
    }
    if let found { server.respond(found.request, found.answer) }
    return found != nil
  }

  func stop() {
    over(.failed(program.words.ended))
  }

  // MARK: The run

  private func prompt(_ prompt: JSONValue) {
    state.withLock { state in
      guard !state.isOver else { return }
      state.reader.turn = server.begin("session/prompt", ["sessionId": .string(session), "prompt": prompt])
    }
  }

  private func listen() {
    // Held until the program ends, so what it says is always read to the end.
    Task.detached { [self] in
      for await message in server.incoming { read(message) }
      over(.failed(program.words.lost))
    }
  }

  private func read(_ message: AppServer.Incoming) {
    let news = state.withLock { state -> AcpJobReader.News in
      guard !state.isOver else { return .init() }
      var news = state.reader.read(message)
      if let asked = news.asked { state.asked[asked.id] = asked }
      if let call = news.settled, let old = state.asked.values.first(where: { $0.call == call }) {
        state.asked[old.id] = nil
        news.events.append(.withdrew(id: old.id))
      }
      return news
    }
    if let (id, answer) = news.answer {
      if let answer { server.respond(id, answer) } else { server.refuse(id, "Not supported by Sosia.") }
    }
    for event in news.events { feed.yield(event) }
    if let words = news.prompt { prompt(program.prompt(words)) }
    for words in news.say { say(words) }
    if let end = news.end { over(end) }
  }

  /// The run is over, and its program is no longer needed.
  private func over(_ end: AgentWorkEnd) {
    let isFirst = state.withLock { state in
      defer { state.isOver = true }
      return !state.isOver
    }
    guard isFirst else { return }
    // Also when it failed: it may be at work where Sosia can't see it any more.
    if program.worksElsewhere, case .failed = end {
      server.notify("session/cancel", ["sessionId": .string(session)])
    }
    feed.yield(.ended(end))
    feed.finish()
    self.end()
  }
}
