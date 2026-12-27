import Foundation
import Synchronization
import Testing

@testable import Brain

/// What an agent says of its work, and asking it on the side (plan 102), with pretend programs.
@Suite(.timeLimit(.minutes(1)))
struct SideQuestionTests {
  private static let question = "What are you working on?"

  /// Runs `body` with a job whose program answers a side question with `answer`; nothing at all when it is nil.
  private func claude(
    _ answer: (@Sendable (_ id: String) -> String)?, _ body: (ClaudeJob, FakeClaude) async -> Void
  ) async {
    let fake = FakeClaude { frame, fake in
      guard frame["request"]?["subtype"]?.string == "side_question", let id = frame["request_id"]?.string,
        let answer = answer?(id), let line = JSONValue.parse(answer)
      else { return }
      fake.emit(line)
    }
    let job = ClaudeJob(transport: fake, end: { fake.kill() })
    job.begin("Go")
    await body(job, fake)
    job.stop()
  }

  @Test func claudeCodeAnswersWhileItWorks() async {
    await claude({ ControlChannel.success(id: $0, response: ["response": " Shaping the hills. ", "synthetic": false]) })
    {
      job, fake in
      #expect(await job.ask(Self.question) == "Shaping the hills.")
      // Another gets its own.
      #expect(await job.ask(Self.question) == "Shaping the hills.")
      let asked = fake.written.compactMap { $0["request"]?["question"]?.string }
      #expect(asked.count == 2 && asked[0].contains("“\(Self.question)”"))
      // It is no message to the job.
      #expect(fake.written.filter { $0["type"]?.string == "user" }.count == 1)
    }
  }

  /// One that doesn't know the call says so; nobody waits for it.
  @Test func anErrorOrNothingInItIsNoAnswer() async {
    await claude({ ControlChannel.error(id: $0, message: "Unknown subtype") }) { job, _ in
      #expect(await job.ask(Self.question) == nil)
    }
    await claude({ ControlChannel.success(id: $0, response: ["response": .null]) }) { job, _ in
      #expect(await job.ask(Self.question) == nil)
    }
  }

  @Test func stoppingEndsTheWait() async {
    await claude(nil) { job, fake in
      async let answer = job.ask(Self.question)
      while !fake.written.contains(where: { $0["request"]?["subtype"]?.string == "side_question" }) {
        await Task.yield()
      }
      job.stop()
      #expect(await answer == nil)
      #expect(await job.ask(Self.question) == nil)
    }
  }

  // MARK: Codex and Grok Build

  @Test func codexIsAskedInItsTurn() async throws {
    let fake = FakeCodex(.init(thread: UUID().uuidString.lowercased())) { message, fake in
      switch message["method"]?.string {
      case "turn/start": fake.reply(message, ["turn": ["id": "u1"]])
      case "thread/name/set": fake.reply(message, [:])
      case "thread/sample": fake.reply(message, ["text": "Shaping the hills."])
      default: break
      }
    }
    let job = try await CodexJob.open(fake, thread: nil, name: "Tide", words: "Go", folder: URL(filePath: "/tmp/Tide"))
    {
      fake.kill()
    }
    #expect(await job.ask(Self.question) == "Shaping the hills.")
    let sent = fake.sent("thread/sample").first
    #expect(sent?["allowInProgressTurn"]?.bool == true && sent?["expectedTurnId"]?.string != nil)
    job.stop()
    #expect(await job.ask(Self.question) == nil && fake.sent("thread/sample").count == 1)
  }

  @Test func grokIsAskedByTheWay() async throws {
    let fake = FakeGrok()
    let job = try await GrokJob.open(
      fake, session: nil, name: "Tide", words: "Go", folder: URL(filePath: "/tmp/Tide")
    ) { fake.kill() }
    async let answer = job.ask(Self.question)
    var id: JSONValue?
    while id == nil {
      id = fake.written.first { $0["method"]?.string == "_x.ai/btw" }?["id"]
      await Task.yield()
    }
    fake.emit(["id": id ?? .null, "result": ["result": ["answer": "Shaping the hills."]]])
    #expect(await answer == "Shaping the hills.")
    #expect(fake.sent("_x.ai/btw").first?["sessionId"]?.string == GrokJobTests.id)
    job.stop()
  }

  // MARK: Its own notes

  @Test func claudeCodesNotesAreItsWordsBetweenSteps() {
    let line = { (part: String, helper: Bool) in
      #"{"type":"assistant","parent_tool_use_id":\#(helper ? "\"h\"" : "null"),"message":{"content":[\#(part)]}}"#
    }
    var reader = ClaudeJobReader()
    #expect(
      reader.read(line(#"{"type":"thinking","thinking":"Shaping the hills."}"#, false)).events == [
        .began(nil), .says("Shaping the hills."),
      ])
    #expect(reader.read(line(#"{"type":"thinking","thinking":""}"#, false)).events.isEmpty)
    #expect(reader.read(line(#"{"type":"text","text":"Now the sea."}"#, false)).events == [.says("Now the sea.")])
    #expect(reader.read(line(#"{"type":"text","text":"A helper's."}"#, true)).events.isEmpty)
    // The command itself stays out of it.
    let run =
      #"{"type":"tool_use","id":"b1","name":"Bash","input":{"command":"KEY=abc npm test","description":"Run the tests"}}"#
    #expect(reader.read(line(run, false)).events == [.does(id: "b1", .runs("Run the tests"))])
    #expect(AgentAct.runs("Run the tests").doing == "Run the tests")
    #expect(AgentAct.runs(String(repeating: "a", count: 200)).doing.count == 80)
  }

  @Test func grokAndCodexTellTheirsToo() {
    var grok = GrokJobReader(session: "s")
    let update = { (kind: String, more: [String: JSONValue]) in
      AppServer.Incoming.notice(
        method: "session/update",
        params: ["sessionId": "s", "update": .object(more.merging(["sessionUpdate": .string(kind)]) { $1 })])
    }
    for part in ["Shaping ", "the hills."] {
      #expect(
        grok.read(update("agent_message_chunk", ["content": ["type": "text", "text": .string(part)]])).events.isEmpty)
    }
    #expect(grok.read(update("tool_call", ["toolCallId": "a"])).events == [.says("Shaping the hills.")])
    #expect(grok.read(update("tool_call", ["toolCallId": "b"])).events.isEmpty)

    var codex = CodexJobReader(folder: URL(filePath: "/tmp/Tide"))
    let said = AppServer.Incoming.notice(
      method: "item/completed",
      params: ["threadId": "x", "item": ["id": "m", "type": "agentMessage", "text": "Now the sea."]])
    #expect(codex.read(said, thread: "x").events == [.says("Now the sea.")])
  }
}
