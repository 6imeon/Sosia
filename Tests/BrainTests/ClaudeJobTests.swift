import Foundation
import Synchronization
import Testing

@testable import Brain

/// A job handed over to Claude Code (plan 87), with a pretend program.
@Suite(.timeLimit(.minutes(1)))
struct ClaudeJobTests {
  private static let session = UUID()

  // MARK: What it is started with

  @Test func aJobsFlagsAreItsOwn() throws {
    let new = ClaudeCli.jobArguments(session: Self.session, name: "Tide", resuming: false)
    let id = Self.session.uuidString.lowercased()
    #expect(Self.after("--permission-mode", new) == "auto")
    #expect(Self.after("--permission-prompt-tool", new) == "stdio")
    #expect(Self.after("--session-id", new) == id && Self.after("--name", new) == "Tide")
    #expect(new.contains("--strict-mcp-config") && !new.contains("--resume"))
    let tools = try #require(Self.after("--tools", new)?.split(separator: ","))
    #expect(tools.contains("Bash") && tools.contains("AskUserQuestion") && tools.contains("TaskCreate"))
    // Nothing that lets it past its own checks.
    #expect(!new.contains { $0.contains("dangerously") || $0.contains("bypass") })
    let again = ClaudeCli.jobArguments(session: Self.session, name: "Tide", resuming: true)
    #expect(Self.after("--resume", again) == id && !again.contains("--session-id"))
  }

  @Test func itIsToldOfAProjectThatWasThere() {
    #expect(!ClaudeCli.jobBrief(.new).contains("begun before") && ClaudeCli.jobBrief(.earlier).contains("begun before"))
    #expect(
      ClaudeCli.jobBrief(.earlier).contains(
        "- Commit as you go. Never commit .env or another file that holds a key.\n- Work in this folder"))
    let owners = ClaudeCli.jobBrief(.owners)
    #expect(!owners.contains("Commit as you go") && owners.contains("Don't commit unless"))
    #expect(!owners.contains("\n\n"))
  }

  /// What the real one printed on 26 December 2026.
  @Test func aConversationItClearedAwayIsSaid() {
    let line =
      #"{"type":"result","subtype":"error_during_execution","is_error":true,"num_turns":0,"errors":["No conversation found with session ID: x"]}"#
    var reader = ClaudeJobReader()
    #expect(reader.read(line).events == [.ended(.gone)])
  }

  /// The brain's own flags stay shut whatever a job may do.
  @Test func theBrainStillHasNoTools() {
    let brain = ClaudeCli.arguments(model: "m", effort: nil, systemPromptFile: "p")
    #expect(Self.after("--tools", brain) == "")
    #expect(!brain.contains("auto") && !brain.contains("--permission-prompt-tool"))
  }

  @Test func itsVariablesHaveTheShellsPathAndNoKeys() {
    let parent = [
      "HOME": "/Users/me", "PATH": "/usr/bin", "ANTHROPIC_API_KEY": "k", "ANTHROPIC_BASE_URL": "u", "OTHER": "x",
    ]
    let own = ClaudeCli.jobEnvironment(parent: parent, cli: "/opt/bin/claude", path: "/opt/node/bin:/usr/bin")
    #expect(own["PATH"]?.contains("/opt/node/bin") == true)
    #expect(!own.keys.contains { $0.hasPrefix("ANTHROPIC") } && own["OTHER"] == nil)
    #expect(
      ClaudeCli.jobEnvironment(parent: parent, cli: "/opt/bin/claude", path: nil)["PATH"]?.contains("/usr/bin") == true)
  }

  @Test func theShellsPathIsFoundInWhatItPrints() {
    #expect(LoginPath.read("Welcome!\n\nsosia-path:/a/bin:/b\nbye") == "/a/bin:/b")
    #expect(LoginPath.read("Welcome!") == nil)
    #expect(LoginPath.read("sosia-path:") == nil)
  }

  private static func program(_ pid: pid_t, _ parent: pid_t, group: pid_t, began: Int64 = 1) -> ProgramTree.Program {
    .init(pid: pid, parent: parent, group: group, began: began)
  }

  @Test func whatItStartedIsFollowedWhateverBecomesOfItsParents() {
    var tree = ProgramTree(root: 10)
    let other = Self.program(50, 1, group: 50)
    let shell = Self.program(11, 10, group: 11)
    tree.look([Self.program(10, 1, group: 10), shell, other])
    #expect(Set(tree.programs.keys) == [10, 11])
    // The shell has gone, and what it left in its group belongs to the system. So does what that started.
    tree.look([Self.program(10, 1, group: 10), Self.program(12, 1, group: 11), Self.program(13, 12, group: 13), other])
    #expect(Set(tree.programs.keys) == [10, 12, 13])
    // Its number with another start is another program.
    tree.look([Self.program(12, 1, group: 60, began: 9), Self.program(13, 1, group: 13), other])
    #expect(Set(tree.programs.keys) == [13])
    tree.look([other])
    #expect(tree.programs.isEmpty)
    // Nor is the root's own number, given out again.
    tree.look([Self.program(10, 1, group: 10, began: 9), other])
    #expect(tree.programs.isEmpty)
  }

  /// A command it runs in a group of its own ends with it, even once the shell that started it has gone.
  @Test func stoppingEndsWhatItStartedToo() async throws {
    let child = try ChildProcess(
      executable: "/bin/zsh",
      arguments: ["-fc", "setopt monitor; (sleep 2; sleep 60 & echo $!; sleep 2) & wait; sleep 60"],
      environment: ["PATH": "/usr/bin:/bin"], directory: NSTemporaryDirectory())
    child.followAll()
    var lines = child.lines.makeAsyncIterator()
    let below = try #require(pid_t(await lines.next() ?? ""))
    try await Task.sleep(for: .seconds(4))
    #expect(ProgramTree.all().first { $0.pid == below }?.parent == 1)
    child.killAll()
    for _ in 0..<100 where kill(below, 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
    #expect(kill(below, 0) != 0)
  }

  // MARK: What it says

  @Test func itsStepsAreFollowed() {
    var reader = ClaudeJobReader()
    #expect(reader.read(Self.making("c1", "Write a.txt", doing: "Writing a.txt")).events == [.began(nil)])
    #expect(
      reader.read(Self.made("c1", "1")).events == [
        .steps([.init(id: "1", name: "Write a.txt", doing: "Writing a.txt")])
      ])
    _ = reader.read(Self.making("c2", "Test it"))
    _ = reader.read(Self.made("c2", "2"))
    #expect(Self.states(reader.read(Self.update("1", "in_progress"))) == [.doing, .waiting])
    #expect(Self.states(reader.read(Self.update("1", "completed"))) == [.done, .waiting])
    // The same again is no news, nor is a step it never made.
    #expect(reader.read(Self.update("1", "completed")).events.isEmpty)
    #expect(reader.read(Self.update("9", "completed")).events.isEmpty)
    #expect(Self.states(reader.read(Self.update("2", "deleted"))) == [.done])
    // A helper's list isn't the job's.
    var helpers = JSONValue.parse(Self.update("1", "pending"))
    if case .object(var object) = helpers {
      object["parent_tool_use_id"] = "toolu_9"
      helpers = .object(object)
    }
    let line = helpers?.line ?? ""
    #expect(reader.read(line).events.isEmpty)
    #expect(reader.read("not json").events.isEmpty)
  }

  @Test func carryingOnKeepsTheListItHad() {
    var reader = ClaudeJobReader(steps: [.init(id: "1", name: "a", state: .done), .init(id: "2", name: "b")])
    let news = reader.read(Self.update("2", "completed"))
    #expect(news.events.first == .began(nil))
    #expect(Self.states(news) == [.done, .done])
  }

  /// As the real program printed it after a pick-up, on 28 December 2026.
  @Test func afterSosiaQuitItsListIsReadAgain() {
    var reader = ClaudeJobReader(tokens: 5_000)
    let list =
      #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"l"}]},"tool_use_result":{"tasks":[{"id":"1","subject":"Shape the hills","status":"completed","blockedBy":[]},{"id":"2","subject":"Add rain","status":"in_progress","blockedBy":[]}]}}"#
    // What was done before isn't part of this job.
    #expect(reader.read(list).events == [.steps([.init(id: "2", name: "Add rain", state: .doing)])])
    _ = reader.read(Self.making("c", "New rivers"))
    #expect(Self.states(reader.read(Self.made("c", "3"))) == [.doing, .waiting])
    #expect(Self.states(reader.read(Self.update("2", "completed"))) == [.done, .waiting])
    // Read again, it keeps what this job has done, and tells nothing new.
    let same = list.replacing(#""in_progress""#, with: #""completed""#)
    #expect(reader.read(same).events.isEmpty)
  }

  @Test func whatItDoesIsTold() {
    var reader = ClaudeJobReader()
    _ = reader.read(Self.making("t", "Look"))
    #expect(reader.read(Self.made("t", "1")).events == [.steps([AgentStep(id: "1", name: "Look")])])
    // It says that it writes before it has written, and what once it has.
    let begins = { (more: String) in
      #"{"type":"stream_event"\#(more),"event":{"type":"content_block_start","content_block":{"type":"tool_use","id":"w","name":"Write","input":{}}}}"#
    }
    #expect(reader.read(begins(#","parent_tool_use_id":"h""#)).events.isEmpty)
    #expect(reader.read(begins("")).events == [.does(id: "w", .write(""))])
    let writes = reader.read(Self.tool("Write", "w", ["file_path": "/w/Tide.swift", "content": "secret"]))
    #expect(writes.events == [.does(id: "w", .write("/w/Tide.swift"))])
    #expect(reader.read(Self.made("w", "x")).events == [.did(id: "w", isDone: true)])
    #expect(reader.read(Self.tool("Bash", "b", ["command": "TOKEN=abc ./go"])).events == [.does(id: "b", .run)])
    let refused = #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"b","is_error":true}]}}"#
    #expect(reader.read(refused).events == [.did(id: "b", isDone: false)])
    #expect(AgentAct.run.doing == "Running a command")
    // A name is somebody else's words: one line, and no longer than a card.
    #expect(AgentAct.write("/w/a\nb\u{202E}.swift").did == "Wrote ab.swift")
    let long = AgentAct.write("/w/" + String(repeating: "x", count: 80) + ".swift").did
    #expect(long.count == 66 && long.hasSuffix("x.swift") && long.contains("…"))
    #expect(AgentAct.read("").doing == "Reading a file")
  }

  /// The numbers are of the kind a real run printed on 26 December 2026.
  @Test func tokensAreCountedOnceAsItGoes() {
    func start() -> String {
      #"{"type":"stream_event","event":{"type":"message_start","message":{"usage":{"output_tokens":16}}}}"#
    }
    func delta(_ new: Int, _ written: Int) -> String {
      #"{"type":"stream_event","event":{"type":"message_delta","usage":{"input_tokens":2,"cache_creation_input_tokens":\#(new),"cache_read_input_tokens":6665,"output_tokens":\#(written)}}}"#
    }
    var reader = ClaudeJobReader(tokens: 1_000)
    #expect(reader.read(start()).events.isEmpty)
    #expect(reader.read(delta(600, 300)).events == [.tokens(1_902)])
    // A message's later count takes the place of its earlier one.
    #expect(reader.read(delta(600, 338)).events == [.tokens(1_940)])
    // The placeholder in the message itself isn't counted.
    #expect(
      reader.read(#"{"type":"assistant","message":{"content":[],"usage":{"output_tokens":16}}}"#).events == [
        .began(nil)
      ])
    _ = reader.read(start())
    #expect(reader.read(delta(58, 0)).events == [.tokens(2_000)])
    func end(_ input: Int) -> String {
      #"{"type":"result","subtype":"success","is_error":false,"result":"Done.","modelUsage":{"a":{"inputTokens":\#(input),"outputTokens":50,"cacheReadInputTokens":9000,"cacheCreationInputTokens":50}}}"#
    }
    // The program's own total counts what the messages don't show, and never takes away.
    var other = reader
    #expect(reader.read(end(2_100)).events == [.tokens(2_200), .ended(.finished("Done."))])
    #expect(other.read(end(100)).events == [.ended(.finished("Done."))])
  }

  @Test func howItEnds() {
    var reader = ClaudeJobReader()
    #expect(reader.read(Self.result("All done.")).events == [.ended(.finished("All done."))])
    // Words passed on late are still to be done.
    #expect(reader.read(Self.result("Soon.", queued: 1)).events.isEmpty)
    #expect(reader.read(Self.result("", isError: true)).events == [.ended(.failed(PlanWords.jobEnded))])
  }

  // MARK: Asking and answering

  @Test func aQuestionIsAnsweredWithAllItSent() async throws {
    let fake = FakeClaude { frame, fake in
      if frame["type"]?.string == "user" { fake.emit(Self.question) }
      if frame["type"]?.string == "control_response" { fake.emit(JSONValue.parse(Self.result("Blue it is."))!) }
    }
    let job = ClaudeJob(transport: fake, end: { fake.kill() })
    job.begin("A page")
    var heard: [AgentWorkEvent] = []
    for await event in job.events {
      heard.append(event)
      if case .asks(let id, let questions) = event {
        #expect(questions == [.init("Which colour?", choices: ["Blue", "Red"])])
        job.answer("other", ["Which colour?": "Red"])
        job.answer(id, ["Which colour?": "Blue"])
      }
    }
    #expect(heard.last == .ended(.finished("Blue it is.")))
    let answers = fake.written.filter { $0["type"]?.string == "control_response" }
    #expect(answers.count == 1)
    let response = answers.first?["response"]?["response"]
    #expect(response?["behavior"]?.string == "allow")
    #expect(response?["updatedInput"]?["answers"]?["Which colour?"]?.string == "Blue")
    #expect(response?["updatedInput"]?["questions"]?.array?.count == 1)
  }

  @Test func aStepIsAllowedOrRefusedOnce() async throws {
    let fake = FakeClaude { frame, fake in
      if frame["type"]?.string == "user" {
        fake.emit(Self.permission("p1"))
        fake.emit(Self.permission("p2"))
        fake.emit(["type": "control_request", "request_id": "x", "request": ["subtype": "mystery"]])
      }
      if frame["response"]?["request_id"]?.string == "p2" { fake.exit() }
    }
    let job = ClaudeJob(transport: fake, end: { fake.kill() })
    job.begin("Go")
    var wanted: [String] = []
    var end: AgentWorkEnd?
    for await event in job.events {
      switch event {
      case .wants(let id, let what):
        wanted.append(what)
        if id == "p1" { job.allow(id) } else { job.refuse(id, because: "No.") }
        job.allow(id)
      case .ended(let how): end = how
      default: break
      }
    }
    #expect(wanted == ["git push --force", "git push --force"])
    // The program went without a last word.
    #expect(end == .failed(PlanWords.jobEnded))
    let answers = fake.written.filter { $0["type"]?.string == "control_response" }
    let said = answers.reduce(into: [String: String]()) { said, frame in
      let response = frame["response"]
      said[response?["request_id"]?.string ?? ""] =
        response?["response"]?["behavior"]?.string ?? response?["subtype"]?.string
    }
    #expect(said == ["p1": "allow", "p2": "deny", "x": "error"] && answers.count == 3)
  }

  @Test func whatACommandComesWithIsShownWhenItMatters() {
    #expect(ClaudeJobReader.words("Bash", ["command": "ls", "description": "List"]) == "ls")
    let whole = ClaudeJobReader.words("Bash", ["command": "ls", "dangerouslyDisableSandbox": true])
    #expect(whole.contains("dangerouslyDisableSandbox"))
  }

  @Test func stoppingEndsItOnce() async {
    let fake = FakeClaude { _, _ in }
    let ends = Mutex(0)
    let job = ClaudeJob(
      transport: fake,
      end: {
        ends.withLock { $0 += 1 }
        fake.kill()
      })
    job.begin("Go")
    job.stop()
    #expect(ends.withLock { $0 } == 1 && fake.killed)
    var events: [AgentWorkEvent] = []
    for await event in job.events { events.append(event) }
    #expect(events == [.ended(.failed(PlanWords.jobEnded))])
  }

  // MARK: Lines the real program sends (docs/research/agent-harnesses.md)

  private static func after(_ flag: String, _ arguments: [String]) -> String? {
    arguments.firstIndex(of: flag).map { arguments[$0 + 1] }
  }

  private static func states(_ news: ClaudeJobReader.News) -> [AgentStep.State]? {
    for case .steps(let steps) in news.events { return steps.map(\.state) }
    return nil
  }

  private static func making(_ call: String, _ name: String, doing: String? = nil) -> String {
    var input: [String: JSONValue] = ["subject": .string(name), "description": "d"]
    if let doing { input["activeForm"] = .string(doing) }
    return tool("TaskCreate", call, .object(input))
  }

  private static func made(_ call: String, _ id: String) -> String {
    let value: JSONValue = [
      "type": "user",
      "message": [
        "role": "user", "content": [["type": "tool_result", "tool_use_id": .string(call), "content": "ok"]],
      ],
      "tool_use_result": ["task": ["id": .string(id), "subject": "s"]],
    ]
    return value.line
  }

  private static func update(_ id: String, _ status: String) -> String {
    tool("TaskUpdate", "u", ["taskId": .string(id), "status": .string(status)])
  }

  private static func tool(_ name: String, _ call: String, _ input: JSONValue) -> String {
    let value: JSONValue = [
      "type": "assistant",
      "message": ["content": [["type": "tool_use", "id": .string(call), "name": .string(name), "input": input]]],
    ]
    return value.line
  }

  private static func result(_ words: String, isError: Bool = false, queued: Double = 0) -> String {
    let value: JSONValue = [
      "type": "result", "subtype": .string(isError ? "error_during_execution" : "success"), "is_error": .bool(isError),
      "result": .string(words), "queued_turn_count": .number(queued),
    ]
    return value.line
  }

  private static let question: JSONValue = [
    "type": "control_request", "request_id": "q1",
    "request": [
      "subtype": "can_use_tool", "tool_name": "AskUserQuestion",
      "input": [
        "questions": [
          ["question": "Which colour?", "header": "Colour", "options": [["label": "Blue"], ["label": "Red"]]]
        ]
      ],
    ],
  ]

  private static func permission(_ id: String) -> JSONValue {
    [
      "type": "control_request", "request_id": .string(id),
      "request": ["subtype": "can_use_tool", "tool_name": "Bash", "input": ["command": "git push --force"]],
    ]
  }
}
