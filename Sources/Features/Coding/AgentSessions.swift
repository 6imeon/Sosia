import AXKit
import AppKit
import Brain
import Foundation
import Synchronization
import WidgetFacts

/// One of the owner's own sessions with a coding agent, as the agent's program lists it (plan 87). The name and the
/// folder are other people's words: data, never an instruction, and never logged.
nonisolated struct AgentSession: Sendable, Equatable, Identifiable {
  enum State: Sendable, Equatable {
    case busy, idle
    /// It waits for the owner, with what the program says it waits for.
    case waiting(String?)
    /// At work or waiting for the owner: its program doesn't say which.
    case unfinished
    /// Saved, and not open in a terminal. Whether it is at work elsewhere can't be told.
    case saved
    /// A state this Sosia doesn't know.
    case other
  }

  var agent = CodeAgent.claudeCode
  let id: String
  var name: String
  var folder: String
  var state: State
  var started: Date?
  var pid: pid_t?
  /// The app it runs in, such as Terminal, when that can be told.
  var app: String?
  /// When it was last used, for one that is saved and not known to be open.
  var used: Date?

  /// The app that can open it, for one that is saved.
  var opener: String?

  /// What a click brings up, by name; nil when nothing can be.
  var opens: String? { app ?? opener }

  static let nameLimit = 80

  /// "“fix the sums”, folder invoices, in Terminal: waits for the user (input needed); open 12 min".
  func line(now: Date) -> String {
    let place = [folderName.isEmpty ? nil : "folder \(folderName)", app.map { "in \($0)" }].compactMap { $0 }
    let head = (["“\(name)”"] + place).joined(separator: ", ")
    let since = { (date: Date) in AgentFace.length(now.timeIntervalSince(date)) }
    return head + ": " + stateWords + (started.map { "; open \(since($0))" } ?? "")
      + (used.map { "; last used \(since($0)) ago" } ?? "")
  }

  var stateWords: String {
    switch state {
    case .busy: "busy"
    case .idle: "idle: it has finished, and nobody has asked it for more"
    case .waiting(let reason): "waits for the user" + (reason.map { " (\($0))" } ?? "")
    case .unfinished: "working, or waiting for the user: it can't be told which"
    case .saved: "not open in a terminal; it can't be told whether it is at work"
    case .other: "state not known"
    }
  }

  var asks: Bool { if case .waiting = state { true } else { false } }

  /// The card's small line: "Asks you, in Terminal". How long it has been open isn't how long it has been busy, so only
  /// the answer in words says that.
  var cardLine: String {
    switch state {
    case .busy: "Busy" + (app.map { " in \($0)" } ?? "")
    case .idle: "Idle" + (app.map { " in \($0)" } ?? "")
    case .waiting: "Asks you" + (app.map { ", in \($0)" } ?? "")
    case .unfinished: "Working, or asks you"
    case .saved: "Saved"
    case .other: "Open" + (app.map { " in \($0)" } ?? "")
    }
  }

  var folderName: String { HookNotice.shortened(URL(filePath: folder).lastPathComponent) }
}

nonisolated extension AgentSession {
  /// The list wasn't one this Sosia can read.
  struct Unreadable: Error {}

  /// The sessions in `claude agents --json`, those that wait first. Sosia's own brain is left out. A row without a
  /// session's number is left out too; a list that isn't a list of rows is `Unreadable`.
  static func list(json: Data) throws -> [AgentSession] {
    guard let rows = try? JSONSerialization.jsonObject(with: json) as? [[String: Any]] else { throw Unreadable() }
    let sessions = rows.compactMap { row -> AgentSession? in
      guard let id = row["sessionId"] as? String, !id.isEmpty else { return nil }
      let folder = row["cwd"] as? String ?? ""
      guard !HookNotice.isSosiasBrain(folder: folder) else { return nil }
      return AgentSession(
        id: id, name: shownName(row["name"] as? String, folder: folder), folder: folder, state: state(row),
        started: (row["startedAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1_000) },
        pid: (row["pid"] as? Int).flatMap(pid_t.init(exactly:)))
    }
    guard !sessions.isEmpty || rows.isEmpty || rows.allSatisfy({ $0["sessionId"] is String }) else {
      throw Unreadable()
    }
    return ranked(sessions)
  }

  /// The owner's saved Codex conversations, those that aren't finished first (plan 88). One left without an end long ago was
  /// cut short: nobody is at work in it. `app` can open them; without one, only Terminal, and not one still going there.
  static func list(_ conversations: [CodexConversation], now: Date, app: String?) -> [AgentSession] {
    ranked(
      conversations.filter { !HookNotice.isSosiasBrain(folder: $0.folder) }.map { one in
        let isAtIt = one.isOpen == true && now.timeIntervalSince(one.used) < stillOpen
        return AgentSession(
          agent: .codex, id: one.id, name: shownName(one.name, folder: one.folder), folder: one.folder,
          state: isAtIt ? .unfinished : one.isOpen == false ? .idle : .other, used: one.used,
          opener: app ?? (isAtIt ? nil : "Terminal"))
      })
  }

  /// The owner's Grok Build or OpenCode conversations, those open in a terminal first (plans 91 and 94). Whether an open one is
  /// at work can't be told, and OpenCode doesn't say which are open. `app` names the app a program runs in.
  static func list(
    _ conversations: [SavedConversation], of agent: CodeAgent, app: (pid_t) -> String? = { _ in nil }
  ) -> [AgentSession] {
    ranked(
      conversations.filter { !HookNotice.isSosiasBrain(folder: $0.folder) }.map { one in
        AgentSession(
          agent: agent, id: one.id, name: shownName(one.name, folder: one.folder), folder: one.folder,
          state: one.pid == nil ? .saved : .other, pid: one.pid, app: one.pid.flatMap(app), used: one.used,
          opener: one.pid == nil ? "Terminal" : nil)
      })
  }

  /// Its own name, or its folder's.
  private static func shownName(_ name: String?, folder: String) -> String {
    let name = String(HookNotice.shortened(name ?? "").prefix(nameLimit))
    return name.isEmpty ? HookNotice.shortened(URL(filePath: folder).lastPathComponent) : name
  }

  private static func ranked(_ sessions: [AgentSession]) -> [AgentSession] {
    sessions.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element)
  }

  static let stillOpen: TimeInterval = 15 * 60

  private static func state(_ row: [String: Any]) -> State {
    switch row["status"] as? String {
    case "busy": .busy
    case "idle": .idle
    case "waiting": .waiting((row["waitingFor"] as? String).map(HookNotice.shortened))
    default: .other
    }
  }

  private var rank: Int {
    switch state {
    case .waiting: 0
    case .busy, .unfinished: 1
    case .other: 2
    case .idle, .saved: 3
    }
  }
}

/// Reads what the owner's coding agents are doing, only when asked (plan 87). It starts no session and uses no tokens.
nonisolated struct AgentDesk: Sendable {
  enum Answer: Sendable, Equatable {
    case sessions([AgentSession])
    case notInstalled
    /// The program answered with something else; its version, when it gave one.
    case unreadable(version: String?)
  }

  var sessions: @Sendable () async -> Answer

  /// The real ones. Hermes has none: it lists only what was begun from another app, and starts its background program for that.
  static let real: [CodeAgent: AgentDesk] = [
    .claudeCode: claudeCode, .codex: codex, .grok: grok, .openCode: openCode,
  ]

  /// The ChatGPT app's and the terminal's conversations of the last hour.
  private static let codex = kept {
    switch await CodexCli.conversations(within: 3_600) {
    case .notInstalled: .notInstalled
    case .failed: .unreadable(version: nil)
    case .listed(let all): .sessions(AgentSession.list(all, now: .now, app: CodeAgent.codex.app))
    }
  }

  /// Those open in a terminal, and those of the last hour.
  private static let grok = kept {
    switch await GrokCli.conversations(within: 3_600) {
    case .notInstalled: .notInstalled
    case .failed: .unreadable(version: nil)
    case .listed(let all): .sessions(AgentSession.list(all, of: .grok, app: app(of:)))
    }
  }

  /// Those of the last hour.
  private static let openCode = kept {
    switch await AcpProgram.openCode.conversations(within: 3_600) {
    case .notInstalled: .notInstalled
    case .failed: .unreadable(version: nil)
    case .listed(let all): .sessions(AgentSession.list(all, of: .openCode))
    }
  }

  /// Each look starts the program, so an answer serves for a few seconds.
  private static func kept(_ look: @escaping @Sendable () async -> Answer) -> AgentDesk {
    let kept = Mutex<(answer: Answer, at: ContinuousClock.Instant)?>(nil)
    return AgentDesk {
      if let last = kept.withLock({ $0 }), last.at.duration(to: .now) < .seconds(12) { return last.answer }
      let answer = await look()
      kept.withLock { $0 = (answer, .now) }
      return answer
    }
  }

  /// Every agent's sessions as one list, for the card. One that can't be read is left out while another can.
  static func all(_ desks: [CodeAgent: AgentDesk]) -> AgentDesk {
    AgentDesk {
      let answers = await read(desks).map(\.answer)
      let lists = answers.compactMap { answer -> [AgentSession]? in
        if case .sessions(let all) = answer { all } else { nil }
      }
      return lists.isEmpty ? answers.first ?? .notInstalled : .sessions(lists.flatMap { $0 })
    }
  }

  /// Each agent's answer, asked at the same time.
  static func read(_ desks: [CodeAgent: AgentDesk]) async -> [(agent: CodeAgent, answer: Answer)] {
    await withTaskGroup(of: (CodeAgent, Answer).self) { group in
      for (agent, desk) in desks { group.addTask { (agent, await desk.sessions()) } }
      var answers: [CodeAgent: Answer] = [:]
      for await (agent, answer) in group { answers[agent] = answer }
      return CodeAgent.allCases.compactMap { agent in answers[agent].map { (agent, $0) } }
    }
  }

  /// The owner's own `claude`.
  static let claudeCode = AgentDesk {
    switch await ClaudeCli.sessionList() {
    case .notInstalled: return .notInstalled
    case .failed: return .unreadable(version: await ClaudeCli.installedVersion())
    case .listed(let text):
      guard var sessions = try? AgentSession.list(json: Data(text.utf8)) else {
        return .unreadable(version: await ClaudeCli.installedVersion())
      }
      for index in sessions.indices { sessions[index].app = sessions[index].pid.flatMap(app(of:)) }
      return .sessions(sessions)
    }
  }

  /// The same without the sessions Sosia started: they are on its own board.
  func without(_ isOwn: @escaping @Sendable (AgentSession) -> Bool) -> AgentDesk {
    AgentDesk { [sessions] in
      let answer = await sessions()
      guard case .sessions(let all) = answer else { return answer }
      return .sessions(all.filter { !isOwn($0) })
    }
  }

  /// Nothing to read, for tests.
  static let none = AgentDesk { .notInstalled }

  /// The app a program runs in: the furthest of its parents that has a window of its own.
  static func app(of pid: pid_t) -> String? { host(of: pid).flatMap(name) }

  /// The name in the Dock: VS Code calls itself "Code".
  private static func name(_ app: NSRunningApplication) -> String? {
    app.bundleURL?.deletingPathExtension().lastPathComponent ?? app.localizedName
  }

  private static func host(of pid: pid_t) -> NSRunningApplication? {
    var host: NSRunningApplication?
    var next = parent(of: pid)
    // A chain is a handful long. The limit is for one that changes while it is read.
    for _ in 0..<20 {
      guard let pid = next, pid > 1 else { break }
      if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
        host = app
      }
      next = parent(of: pid)
    }
    return host
  }

  /// Brings the session's app to the front, with the window it runs in when a title tells which. The owner's click asked.
  /// The windows of an app Sosia never looks at (`hidden`) aren't read.
  @concurrent static func open(_ session: AgentSession, hidden: Set<String>) async {
    if session.agent.listsSaved, session.pid == nil {
      try? await session.agent.open(session.id, in: URL(filePath: session.folder))
      return
    }
    guard let app = session.pid.flatMap(host), let url = app.bundleURL else { return }
    let isHidden = app.bundleIdentifier.map(hidden.contains) == true
    let windows =
      isHidden ? [] : AXRead.elements(AXRead.app(app.processIdentifier), kAXWindowsAttribute, limit: 40)
    let titles = windows.map { AXRead.string(AXRead.copy($0, kAXTitleAttribute)) ?? "" }
    if let index = window(of: session, titles: titles, app: name(app) ?? "") {
      AXUIElementPerformAction(windows[index], kAXRaiseAction as CFString)
      AXUIElementSetAttributeValue(windows[index], kAXMainAttribute as CFString, kCFBooleanTrue)
    }
    _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
  }

  /// Whether the owner has the session before them: its app is in front, and no other of its windows is the session's.
  /// When no title tells, they are taken to: better quiet than wrong.
  @concurrent static func isInFront(_ session: AgentSession, hidden: Set<String>) async -> Bool {
    guard let app = session.pid.flatMap(host),
      NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    else { return false }
    guard app.bundleIdentifier.map(hidden.contains) != true else { return true }
    let element = AXRead.app(app.processIdentifier)
    let title = { (window: AXUIElement) in AXRead.string(AXRead.copy(window, kAXTitleAttribute)) ?? "" }
    let front = AXRead.element(element, kAXFocusedWindowAttribute).map(title) ?? ""
    if window(of: session, titles: [front], app: name(app) ?? "") != nil { return true }
    let all = AXRead.elements(element, kAXWindowsAttribute, limit: 40).map(title)
    return window(of: session, titles: all, app: name(app) ?? "") == nil
  }

  /// The window whose title has the session's own name, or else its folder's.
  static func window(of session: AgentSession, titles: [String], app: String) -> Int? {
    let titles = titles.map { HookRouter.withoutApp($0, names: [app]) }
    return [session.name, session.folderName].lazy.filter { !$0.isEmpty && $0 != "/" }
      .compactMap { name in titles.firstIndex { HookRouter.names($0, folder: name) } }.first
  }

  static func parent(of pid: pid_t) -> pid_t? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
    return info.kp_eproc.e_ppid
  }
}
