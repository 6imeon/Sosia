import Foundation
import Synchronization
import Testing

@testable import Brain

/// Jobs handed over to Codex (plan 88), with a pretend one that sends what the real one did on 26 December 2026.
@Suite(.timeLimit(.minutes(1)))
struct CodexJobTests {
  private static let number = UUID(uuidString: "01A2B2BB-B4A2-7960-B309-A41872813B5C") ?? UUID()
  private static let folder = URL(filePath: "/tmp/Tide")

  private final class Lab: Sendable {
    let fake: FakeCodex
    let ends = Mutex(0)
    let events = Mutex<[AgentWorkEvent]>([])

    init(
      account: JSONValue = ["type": "chatgpt"],
      sandbox: JSONValue = ["type": "workspaceWrite", "networkAccess": false], isGone: Bool = false,
      script: @escaping FakeCodex.Script = { _, _ in }
    ) {
      let number = CodexJobTests.number.uuidString.lowercased()
      fake = FakeCodex(.init(account: account, thread: number, sandbox: sandbox)) { message, fake in
        switch message["method"]?.string {
        case "turn/start": fake.reply(message, ["turn": ["id": "u1"]])
        case "thread/name/set": fake.reply(message, [:])
        case "thread/resume" where isGone:
          fake.emit([
            "id": message["id"] ?? .null, "error": ["code": -32600, "message": "no rollout found for thread id x"],
          ])
        case "thread/resume":
          fake.reply(
            message,
            ["thread": ["id": message["params"]?["threadId"] ?? .null], "sandbox": ["type": "workspaceWrite"]])
        default: break
        }
        script(message, fake)
      }
    }

    func start(_ thread: UUID? = nil) async throws -> CodexJob {
      let job = try await CodexJob.open(
        fake, thread: thread, name: "Tide", words: "Show the tides", folder: CodexJobTests.folder
      ) { [self] in
        ends.withLock { $0 += 1 }
        fake.kill()
      }
      Task { for await event in job.events { events.withLock { $0.append(event) } } }
      return job
    }

    func ask(_ id: String, _ method: String, _ params: JSONValue) {
      fake.emit(["id": .string(id), "method": .string(method), "params": params])
    }

    func tool(_ id: String, _ name: String, _ arguments: JSONValue) {
      ask(id, "item/tool/call", ["threadId": "x", "tool": .string(name), "arguments": arguments])
    }

    func done(_ words: String = "It works.", turn: String = "u1", status: String = "completed", code: String? = nil) {
      fake.notice("item/completed", ["item": ["type": "agentMessage", "text": .string(words)]])
      fake.notice(
        "turn/completed",
        [
          "turn": [
            "id": .string(turn), "status": .string(status),
            "error": code.map { ["codexErrorInfo": .string($0)] } ?? .null,
          ]
        ])
    }

    func heard(_ event: AgentWorkEvent) async -> Bool { await until { events.withLock { $0.contains(event) } } }

    func until(_ isSo: () -> Bool) async -> Bool {
      for _ in 0..<400 where !isSo() { try? await Task.sleep(for: .milliseconds(5)) }
      return isSo()
    }
  }

  // MARK: Starting

  @Test func itStartsInItsFolderBehindTheFence() async throws {
    let lab = Lab()
    let job = try await lab.start()
    let start = try #require(lab.fake.sent("thread/start").first)
    #expect(start["cwd"]?.string == "/tmp/Tide" && start["sandbox"]?.string == "workspace-write")
    #expect(start["approvalPolicy"]?.string == "on-request" && start["approvalsReviewer"]?.string == "auto_review")
    // The model is the owner's own choice in Codex.
    #expect(start["model"] == nil)
    #expect(start["dynamicTools"]?.array?.compactMap { $0["name"]?.string } == ["show_steps", "ask_owner", "commit"])
    #expect(lab.fake.sent("thread/name/set").first?["name"]?.string == "Tide")
    #expect(lab.fake.sent("turn/start").first?["input"]?.array?.first?["text"]?.string == "Show the tides")
    #expect(await lab.heard(.began(ConversationNumber(Self.number))))
    job.stop()
  }

  @Test func carryingOnKeepsTheConversationAndItsTools() async throws {
    let lab = Lab()
    let job = try await lab.start(Self.number)
    let resume = try #require(lab.fake.sent("thread/resume").first)
    #expect(resume["threadId"]?.string == Self.number.uuidString.lowercased())
    #expect(resume["dynamicTools"] == nil && resume["sandbox"]?.string == "workspace-write")
    #expect(resume["approvalsReviewer"]?.string == "auto_review")
    #expect(lab.fake.sent("thread/start").isEmpty)
    job.stop()
  }

  @Test func aConversationThatWasDeletedIsSaid() async {
    let lab = Lab(isGone: true)
    await #expect(throws: ConversationGone()) { try await lab.start(Self.number) }
    #expect(lab.fake.sent("turn/start").isEmpty && lab.ends.withLock { $0 } == 1)
  }

  @Test func itIsToldOfAProjectThatWasThere() {
    #expect(!CodexJob.brief(.new).contains("begun before") && CodexJob.brief(.earlier).contains("begun before"))
    #expect(CodexJob.brief(.owners).contains("may be the owner's own"))
  }

  /// A key's sign-in would bill the key.
  @Test func onlyAPlansSignInWillDo() async {
    let lab = Lab(account: ["type": "apiKey"])
    await #expect(throws: BrainFailure(CodexWords.signedOut)) { try await lab.start() }
    #expect(lab.fake.sent("thread/start").isEmpty && lab.ends.withLock { $0 } == 1)
  }

  /// The card says it is behind its fence, so without one it gets no words.
  @Test(
    arguments: [
      ["type": "workspaceWrite", "networkAccess": true], ["type": "dangerFullAccess"], .null,
    ] as [JSONValue])
  func withoutItsFenceItDoesNotStart(_ sandbox: JSONValue) async {
    let lab = Lab(sandbox: sandbox)
    await #expect(throws: BrainFailure(CodexWords.jobNotStarting)) { try await lab.start() }
    #expect(lab.fake.sent("turn/start").isEmpty && lab.ends.withLock { $0 } == 1)
  }

  @Test func whatCouldReachPastItsFolderIsOff() throws {
    let features: Set = ["computer_use", "browser_use", "plugins", "apps", "shell_tool", "hooks"]
    let arguments = try #require(CodexCli.jobArguments(features: features, mcpServers: ["notes"]))
    let off = arguments.indices.filter { arguments[$0] == "--disable" }.map { arguments[$0 + 1] }
    #expect(Set(off) == ["computer_use", "browser_use", "plugins", "apps"])
    #expect(arguments.contains("mcp_servers.notes.enabled=false"))
    // The owner's own fence may be wider.
    #expect(arguments.contains("sandbox_workspace_write.network_access=false"))
    #expect(arguments.contains("sandbox_workspace_write.writable_roots=[]"))
    #expect(CodexCli.jobArguments(features: features, mcpServers: ["a.b=1"]) == nil)
    let environment = CodexCli.jobEnvironment(
      parent: ["HOME": "/h", "OPENAI_API_KEY": "x"], cli: "/a/codex", path: "/opt/bin")
    #expect(environment == ["HOME": "/h", "PATH": "/opt/bin"])
  }

  // MARK: At work

  @Test func whatItDoesIsTold() async throws {
    let lab = Lab()
    _ = try await lab.start()
    let item = { (method: String, item: JSONValue) in lab.fake.notice(method, ["item": item]) }
    let command = { (id: String, kinds: [JSONValue]) in
      item(
        "item/started",
        ["type": "commandExecution", "id": .string(id), "command": "x", "commandActions": .array(kinds)])
      item("item/completed", ["type": "commandExecution", "id": .string(id)])
    }
    command("1", [["type": "read", "name": "Tide.swift", "path": "/w/Tide.swift"]])
    command("2", [["type": "search"], ["type": "listFiles"]])
    command("3", [["type": "read", "name": "a"], ["type": "unknown"]])
    item("item/started", ["type": "reasoning", "id": "4"])
    item(
      "item/started", ["type": "fileChange", "id": "5", "changes": [["path": "/w/a.swift"], ["path": "/w/b.swift"]]])
    item("item/completed", ["type": "fileChange", "id": "5", "status": "declined"])
    item("item/started", ["type": "commandExecution", "id": "6"])
    item("item/completed", ["type": "commandExecution", "id": "6", "status": "failed", "exitCode": 1])
    // One left open is over when another turn begins.
    item("item/started", ["type": "webSearch", "id": "7"])
    lab.fake.notice("turn/started", ["turn": ["id": "next"]])
    let done = { (id: String, act: AgentAct, isDone: Bool) -> [AgentWorkEvent] in
      [.does(id: id, act), .did(id: id, isDone: isDone)]
    }
    let whole =
      done("1", .read("Tide.swift"), true) + done("2", .look, true) + done("3", .run, true)
      + done("5", .write("/w/a.swift"), false) + done("6", .run, true) + done("7", .searchWeb, true)
    #expect(await lab.until { lab.events.withLock { $0.filter(\.isAct) } == whole })
  }

  @Test func itsStepsAndTokensAreTold() async throws {
    let lab = Lab()
    let job = try await lab.start()
    lab.tool("1", "show_steps", ["steps": [["name": "Look", "state": "done"], ["name": "Build", "state": "doing"]]])
    #expect(
      await lab.heard(
        .steps([.init(id: "0", name: "Look", state: .done), .init(id: "1", name: "Build", state: .doing)])))
    #expect(await lab.until { lab.fake.answer(to: "1")?["result"]?["success"]?.bool == true })
    let total: JSONValue = ["inputTokens": 9_000, "cachedInputTokens": 5_400, "outputTokens": 450]
    lab.fake.notice("thread/tokenUsage/updated", ["tokenUsage": ["total": total]])
    // What was new and what was written, without what was read again.
    #expect(await lab.heard(.tokens(4_050)))
    // Another conversation's, such as a helper's, isn't the job's.
    lab.fake.emit([
      "method": "turn/completed", "params": ["threadId": "other", "turn": ["id": "z", "status": "completed"]],
    ])
    lab.done()
    #expect(await lab.heard(.ended(.finished("It works."))))
    #expect(lab.events.withLock { $0.count { if case .ended = $0 { true } else { false } } } == 1)
    #expect(await lab.until { lab.ends.withLock { $0 } > 0 })
    _ = job
  }

  @Test func aQuestionWaitsForTheOwner() async throws {
    let lab = Lab()
    let job = try await lab.start()
    lab.tool("7", "ask_owner", ["question": "Blue or red?", "answers": ["Blue", "Red"]])
    let id = JSONValue.string("7").line
    #expect(await lab.heard(.asks(id: id, [AgentQuestion("Blue or red?", choices: ["Blue", "Red"])])))
    #expect(lab.fake.answer(to: "7") == nil)
    // A question isn't a step to let through.
    job.answer(id, ["Blue or red?": "Blue"])
    let said = await lab.until { lab.fake.answer(to: "7") != nil }
    #expect(said)
    #expect(lab.fake.answer(to: "7")?["result"]?["contentItems"]?.array?.first?["text"]?.string == "Blue")
    // One with nothing in it would wait where nobody sees it.
    lab.tool("9", "ask_owner", ["question": " \n"])
    #expect(await lab.until { lab.fake.answer(to: "9") != nil })
    // Codex's own way of asking. A secret is never asked for.
    lab.ask(
      "8", "item/tool/requestUserInput",
      [
        "questions": [
          ["id": "q", "question": "Which?", "options": [["label": "One"]]],
          ["id": "s", "question": "Password?", "isSecret": true],
        ]
      ])
    let own = JSONValue.string("8").line
    #expect(await lab.heard(.asks(id: own, [AgentQuestion("Which?", choices: ["One"])])))
    job.answer(own, ["Which?": "One"])
    #expect(await lab.until { lab.fake.answer(to: "8") != nil })
    #expect(lab.fake.answer(to: "8")?["result"]?["answers"] == ["q": ["answers": ["One"]]])
    job.stop()
  }

  /// Its fence keeps it from `.git`: it says what changed, and hears how that went.
  @Test func aCommitIsMadeForIt() async throws {
    let lab = Lab()
    let job = try await lab.start()
    lab.tool("7", "commit", ["message": "Make the water green\n\nIt was hard to see.\n"])
    let id = JSONValue.string("7").line
    #expect(await lab.heard(.commits(id: id, "Make the water green\n\nIt was hard to see.")))
    // Nothing of the owner's answers it.
    job.allow(id)
    job.answer(id, [:])
    #expect(lab.fake.answer(to: "7") == nil)
    job.committed(id, "Committed.")
    #expect(await lab.until { lab.fake.answer(to: "7") != nil })
    #expect(lab.fake.answer(to: "7")?["result"]?["contentItems"]?.array?.first?["text"]?.string == "Committed.")
    lab.tool("8", "commit", ["message": " "])
    #expect(await lab.until { lab.fake.answer(to: "8") != nil })
    #expect(
      CodexJob.brief(.owners).contains("Don't commit unless") && CodexJob.brief(.new).contains("Commit as you go"))
    job.stop()
  }

  @Test func aStepLeftToTheOwnerIsShownWhole() async throws {
    let lab = Lab()
    let job = try await lab.start()
    let (one, two, three) = (JSONValue.string("1").line, JSONValue.string("2").line, JSONValue.string("3").line)
    lab.ask(
      "1", "item/commandExecution/requestApproval", ["command": "git push", "cwd": "/tmp/Tide", "reason": "May I?"])
    #expect(await lab.heard(.wants(id: one, "git push")))
    // What isn't known to be plain is shown with it.
    lab.ask(
      "2", "item/commandExecution/requestApproval", ["command": "ls", "networkApprovalContext": ["host": "a.example"]])
    #expect(await lab.heard(.wants(id: two, #"ls {"networkApprovalContext":{"host":"a.example"}}"#)))
    lab.ask("3", "item/permissions/requestApproval", ["permissions": ["network": ["enabled": true]]])
    #expect(await lab.heard(.wants(id: three, #"More access: {"network":{"enabled":true}}"#)))
    job.allow(one)
    job.refuse(two, because: "No.")
    job.refuse(three, because: "No.")
    #expect(await lab.until { ["1", "2", "3"].allSatisfy { lab.fake.answer(to: $0) != nil } })
    #expect(lab.fake.answer(to: "1")?["result"] == ["decision": "accept"])
    #expect(lab.fake.answer(to: "2")?["result"] == ["decision": "decline"])
    #expect(lab.fake.answer(to: "3")?["result"]?["permissions"] == [:])
    // It has no room for the reason, so that comes as words.
    #expect(await lab.until { lab.fake.sent("turn/steer").first?["input"]?.array?.first?["text"]?.string == "No." })
    // Somewhere else is said.
    lab.ask("6", "item/commandExecution/requestApproval", ["command": "git clean -fdx", "cwd": "/tmp/Other"])
    #expect(await lab.heard(.wants(id: JSONValue.string("6").line, "git clean -fdx (in /tmp/Other)")))
    // A change names its files before it asks. One that doesn't can't be shown, so it is refused.
    lab.ask("7", "item/fileChange/requestApproval", ["itemId": "none", "reason": "Trust me"])
    #expect(await lab.until { lab.fake.answer(to: "7")?["result"] == ["decision": "decline"] })
    lab.fake.notice(
      "item/started", ["item": ["type": "fileChange", "id": "c", "changes": [["path": "/w/a"], ["path": "/w/b"]]]])
    lab.ask("4", "item/fileChange/requestApproval", ["itemId": "c", "reason": "Other folder"])
    let four = JSONValue.string("4").line
    #expect(await lab.heard(.wants(id: four, "Change /w/a, /w/b")))
    // One that has gone isn't answered.
    lab.fake.notice("serverRequest/resolved", ["requestId": "4"])
    #expect(await lab.heard(.withdrew(id: four)))
    job.allow(four)
    #expect(lab.fake.answer(to: "4") == nil)
    // Anything else it asks of Sosia is refused.
    lab.ask("5", "account/chatgptAuthTokens/refresh", [:])
    #expect(await lab.until { lab.fake.answer(to: "5")?["error"] != nil })
    job.stop()
  }

  @Test func newWordsReachTheTurnInOrder() async throws {
    let lab = Lab { message, fake in
      if message["method"]?.string == "turn/steer" { fake.reply(message, ["turnId": "u1"]) }
    }
    let job = try await lab.start()
    for words in ["Use blue", "And green", "Not red"] { job.say(words) }
    #expect(await lab.until { lab.fake.sent("turn/steer").count == 3 })
    let steers = lab.fake.sent("turn/steer")
    #expect(steers.compactMap { $0["input"]?.array?.first?["text"]?.string } == ["Use blue", "And green", "Not red"])
    #expect(steers.allSatisfy { $0["expectedTurnId"]?.string == "u1" })
    lab.done()
    #expect(await lab.heard(.ended(.finished("It works."))))
    #expect(lab.fake.sent("turn/start").count == 1)
  }

  /// The turn's end comes before the answer that they were too late for it.
  @Test func wordsSaidAsTheTurnEndsAreNotLost() async throws {
    let late = Mutex<JSONValue?>(nil)
    let lab = Lab { message, _ in
      if message["method"]?.string == "turn/steer" { late.withLock { $0 = message["id"] } }
    }
    let job = try await lab.start()
    job.say("Use blue")
    #expect(await lab.until { late.withLock { $0 } != nil })
    lab.done()
    job.say("And green")
    lab.fake.emit([
      "id": late.withLock { $0 } ?? .null, "error": ["code": -32_600, "message": "no active turn"],
    ])
    // Not over: they have one turn of their own.
    #expect(await lab.until { lab.fake.sent("turn/start").count == 2 })
    #expect(lab.fake.sent("turn/start").last?["input"]?.array?.first?["text"]?.string == "Use blue\n\nAnd green")
    #expect(!lab.events.withLock { $0.contains(.ended(.finished("It works."))) })
    lab.fake.notice("turn/started", ["turn": ["id": "u2"]])
    // What the first turn said isn't the second's.
    lab.fake.notice("turn/completed", ["turn": ["id": "u2", "status": "completed"]])
    #expect(await lab.heard(.ended(.finished(""))))
    #expect(lab.fake.sent("turn/start").count == 2)
  }

  // MARK: Ending

  @Test(arguments: [
    ("failed", "usageLimitExceeded", CodexWords.failure("usageLimitExceeded", usage: nil)),
    ("failed", "cyberPolicy", CodexWords.jobDeclined), ("failed", "other", CodexWords.jobEnded),
    ("interrupted", nil, CodexWords.jobEnded),
  ])
  func howItFails(_ status: String, _ code: String?, _ words: String) async throws {
    let lab = Lab()
    let job = try await lab.start()
    lab.done(status: status, code: code)
    #expect(await lab.heard(.ended(.failed(words))))
    _ = job
  }

  @Test func stopEndsItAtOnce() async throws {
    let lab = Lab()
    let job = try await lab.start()
    job.stop()
    #expect(lab.fake.killed)
    #expect(await lab.heard(.ended(.failed(CodexWords.jobEnded))))
  }

  // MARK: The list

  @Test func conversationsOfTheLastHour() async throws {
    let now = Date(timeIntervalSince1970: 10_000)
    let fake = FakeCodex { message, fake in
      switch message["method"]?.string {
      case "thread/list":
        fake.reply(
          message,
          [
            "data": [
              ["id": "a", "name": "Tide", "preview": "My own words", "cwd": "/w/Tide", "updatedAt": 9_990],
              ["id": "b", "name": .null, "preview": "My own words", "cwd": "/w/Pebble", "updatedAt": 9_000],
              ["id": "d", "name": "Unread", "cwd": "/w/Unread", "updatedAt": 8_000],
              ["id": "c", "name": "Old", "cwd": "/w", "updatedAt": 100],
            ]
          ])
      case "thread/turns/list":
        guard message["params"]?["threadId"]?.string != "d" else {
          return fake.emit(["id": message["id"] ?? .null, "error": ["code": -32_600, "message": "no"]])
        }
        let isA = message["params"]?["threadId"]?.string == "a"
        fake.reply(
          message,
          ["data": [["id": "t", "status": isA ? "interrupted" : "completed", "completedAt": isA ? .null : 9_000]]])
      default: break
      }
    }
    let found = try await CodexCli.conversations(AppServer(fake), since: now.addingTimeInterval(-3_600))
    #expect(
      found == [
        .init(id: "a", name: "Tide", folder: "/w/Tide", used: now.addingTimeInterval(-10), isOpen: true),
        .init(id: "b", name: nil, folder: "/w/Pebble", used: now.addingTimeInterval(-1_000), isOpen: false),
        // Not "idle": nobody knows.
        .init(id: "d", name: "Unread", folder: "/w/Unread", used: now.addingTimeInterval(-2_000), isOpen: nil),
      ])
    // The owner stopped this one: it has an end.
    #expect(!CodexCli.isOpen(["status": "interrupted", "completedAt": 5]))
  }
}
