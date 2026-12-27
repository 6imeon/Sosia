import Foundation
import Synchronization
import Testing

@testable import Brain

/// The real `codex` program against a pretend model on this Mac (plan 88), only when `SOSIA_CODEX_TRY` names a folder. It
/// has `home`, with a `config.toml` that names the pretend model's address on 127.0.0.1; `uh`, an empty home folder; and
/// `work`, a git repository. The pretend model calls `show_steps`, then `ask_owner`, then `commit`, and ends; asked
/// again, it says "Carried on." It uses no account: the sign-in is the one thing answered in its place.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_CODEX_TRY"] != nil), .timeLimit(.minutes(1)))
struct CodexTryTests {
  private final class SignedIn: LineTransport {
    let child: ChildProcess
    let lines: AsyncStream<String>
    private let feed: AsyncStream<String>.Continuation
    init(_ child: ChildProcess) {
      self.child = child
      (lines, feed) = AsyncStream.makeStream()
      Task { [feed] in
        for await line in child.lines { feed.yield(line) }
        feed.finish()
      }
    }
    func writeLine(_ text: String) -> Bool {
      if let message = JSONValue.parse(text), message["method"]?.string == "account/read" {
        feed.yield(JSONValue.object(["id": message["id"] ?? .null, "result": ["account": ["type": "chatgpt"]]]).line)
        return true
      }
      return child.writeLine(text)
    }
    func closeInput() { child.closeInput() }
    func kill() { child.kill() }
  }

  @Test func aJobFromStartToEndAndOn() async throws {
    let place = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_CODEX_TRY"]))
    let cli = try #require(CodexCli.candidates().first)
    let environment = [
      "HOME": place.appending(path: "uh").path, "CODEX_HOME": place.appending(path: "home").path,
      "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TMPDIR": NSTemporaryDirectory(),
    ]
    let folder = place.appending(path: "work")
    let listed = try await ChildProcess.output(
      of: cli, ["features", "list"], environment: environment, directory: folder.path, timeout: .seconds(15))
    let features = CodexCli.features(listed.text)
    let start = { (arguments: [String]) in
      try ChildProcess(executable: cli, arguments: arguments, environment: environment, directory: folder.path)
    }
    let arguments = try #require(CodexCli.jobArguments(features: features, mcpServers: []))
    let run = { (thread: UUID?, words: String) async throws -> CodexJob in
      let child = try start(arguments)
      child.followAll()
      return try await CodexJob.open(SignedIn(child), thread: thread, name: "Tide", words: words, folder: folder) {
        child.killAll()
      }
    }
    let list = {
      let server = AppServer(try start(["app-server"]))
      defer { server.kill() }
      return try await CodexCli.conversations(server, since: .now.addingTimeInterval(-600))
    }
    var number: UUID? = nil
    var said: [String] = []
    let job = try await run(nil, "Go")
    for await event in job.events {
      switch event {
      case .began(let id): number = id?.uuid
      case .asks(let id, let questions):
        said.append("asks \(questions.map(\.words))")
        let now = try await list()
        said.append("open \(now.first?.isOpen == true) \(now.first?.name ?? "-")")
        job.answer(id, [questions[0].words: "Blue"])
      case .steps(let steps): said.append("steps \(steps.map(\.state))")
      case .does(_, let act): said.append(act.doing)
      case .did: said.append("did")
      case .tokens(let count): said.append("tokens \(count)")
      case .wants(_, let what): said.append("wants \(what)")
      case .ended(let end): said.append("ended \(end)")
      case .commits(let id, let words):
        said.append("commits \(words)")
        job.committed(id, "Committed.")
      case .says(let words): said.append("says \(words)")
      case .usage, .withdrew: break
      }
    }
    said.append("open \(try await list().first?.isOpen == true)")
    #expect(number != nil)
    let again = try await run(number, "More")
    for await event in again.events {
      switch event {
      case .tokens(let count): said.append("tokens \(count)")
      case .ended(let end): said.append("ended \(end)")
      default: break
      }
    }
    print("TRY " + said.joined(separator: "\nTRY "))
    #expect(said.contains { $0.hasPrefix("steps") } && said.contains { $0.hasPrefix("tokens") })
    #expect(said.contains("commits Make it blue"))
    #expect(said.contains("open true Tide") && said.contains("open false"))
    #expect(said.last == #"ended finished("Carried on.")"#)
  }
}
