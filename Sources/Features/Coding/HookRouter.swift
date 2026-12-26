import AXKit
import ApplicationServices
import Foundation
import Synchronization

/// Which task a notice is for, from a program whose windows name the project (plan 31, "Which task a notice is for").
/// Pure, so it is tested.
nonisolated enum HookRouter {
  /// A running task in one of the program's apps.
  struct Candidate: Sendable, Equatable {
    var id: Int
    /// The program's session it is bound to, once a notice matched it.
    var session: String?
    /// Its app's main and focused window titles, with the app's own name taken out.
    var titles: [String]
  }

  /// Where a notice goes: the task, and whether to bind it to the notice's session.
  struct Route: Sendable, Equatable {
    var id: Int
    var binds: Bool
  }

  /// 1. a task bound to the notice's session; 2. otherwise the one task whose app's window is titled with the
  /// folder's name, which is then bound to this session (a new conversation in its window takes over); 3. otherwise
  /// nothing. Two such tasks are one too many: nothing.
  static func route(_ notice: HookNotice, among candidates: [Candidate]) -> Route? {
    guard !notice.isSosiasBrain else { return nil }
    if let bound = candidates.first(where: { $0.session == notice.session }) {
      return Route(id: bound.id, binds: false)
    }
    let name = notice.folderName
    guard !name.isEmpty, name != "/" else { return nil }
    let matches = candidates.filter { candidate in
      candidate.titles.contains { names($0, folder: name) }
    }
    guard matches.count == 1, let match = matches.first else { return nil }
    return Route(id: match.id, binds: true)
  }

  /// The title without the app's own names, so a folder called "code" doesn't match "Visual Studio Code".
  static func withoutApp(_ title: String, names: [String]) -> String {
    names.filter { !$0.isEmpty }.sorted { $0.count > $1.count }.reduce(title) { title, name in
      title.replacingOccurrences(of: name, with: " ", options: [.caseInsensitive, .diacriticInsensitive])
    }
  }

  /// Whether a window title names the folder as a whole word: "Sosia — Sosia.swift" names "Sosia", "Sosia2" doesn't.
  static func names(_ title: String, folder: String) -> Bool {
    var start = title.startIndex
    while let found = title.range(
      of: folder, options: [.caseInsensitive, .diacriticInsensitive], range: start..<title.endIndex)
    {
      let before = found.lowerBound == title.startIndex ? nil : title[title.index(before: found.lowerBound)]
      let after = found.upperBound == title.endIndex ? nil : title[found.upperBound]
      if !(before.map(isWordy) ?? false), !(after.map(isWordy) ?? false) { return true }
      start = found.upperBound
    }
    return false
  }

  private static func isWordy(_ character: Character) -> Bool {
    character.isLetter || character.isNumber || character == "_" || character == "-"
  }
}

/// The hook's notices, passed to the tasks (plan 31): keeps which task each session is bound to.
nonisolated final class HookDesk: Sendable {
  /// A running task's id, its bundle id, and how to reach its session.
  struct Running: Sendable {
    var id: Int
    var bundleID: String?
    var appName: String
    var pid: pid_t?
  }

  private let bindings = Mutex<[Int: String]>([:])
  private let tasks: @Sendable () -> [Running]
  private let titles: @Sendable (pid_t) -> [String]
  private let deliver: @Sendable (Int, HookNotice) -> Void
  private let gatherTime: Duration
  private let conversations: TaskConversations?
  /// Sessions of jobs handed over, which Sosia hears from directly (plan 87).
  private let isHandedOver: @Sendable (String) -> Bool
  /// A notice of a program whose windows name the project, that is no task's (plan 87).
  private let unclaimed: @Sendable (HookNotice) -> Void
  /// The notices each program's tasks will be told of next, one a conversation.
  private let next = Mutex<[CodingTool: [String: HookNotice]]>([:])

  init(
    tasks: @escaping @Sendable () -> [Running], titles: @escaping @Sendable (pid_t) -> [String] = HookDesk.windowTitles,
    deliver: @escaping @Sendable (Int, HookNotice) -> Void, conversations: TaskConversations? = nil,
    isHandedOver: @escaping @Sendable (String) -> Bool = { _ in false },
    unclaimed: @escaping @Sendable (HookNotice) -> Void = { _ in }, gatherTime: Duration = .seconds(2)
  ) {
    self.isHandedOver = isHandedOver
    self.unclaimed = unclaimed
    self.conversations = conversations
    self.tasks = tasks
    self.titles = titles
    self.deliver = deliver
    self.gatherTime = gatherTime
  }

  /// A notice from the listener, or a task's message seen sent, which only says whose conversation it is. A notice that
  /// means nothing is dropped before any task is looked at.
  func heard(_ notice: HookNotice) {
    if let mark = notice.mark {
      conversations?.sent(mark, in: notice.session)
      return
    }
    guard notice.meaning != .ignored, !notice.isSosiasBrain, !isHandedOver(notice.session) else { return }
    guard notice.tool.noticesMatchOneTask else {
      if notice.event == "Stop" { conversations?.heardEnd() }
      return gather(notice)
    }
    let running = tasks().filter { CodingRecipe.tool(in: $0.bundleID) == notice.tool }
    let bound = bindings.withLock { bindings in
      // A task that has ended lets go of its session.
      bindings = bindings.filter { id, _ in running.contains { $0.id == id } }
      return bindings
    }
    let known = bound.values.contains(notice.session)
    let candidates = running.map { task in
      let appNames = [task.appName] + (CodingRecipe.forApp(task.bundleID)?.titleNames ?? [])
      // A bound session's notice needs no titles: they are read only for a session not yet known.
      let shown = known ? [] : task.pid.map(titles) ?? []
      return HookRouter.Candidate(
        id: task.id, session: bound[task.id], titles: shown.map { HookRouter.withoutApp($0, names: appNames) })
    }
    guard let route = HookRouter.route(notice, among: candidates) else { return unclaimed(notice) }
    if route.binds { bindings.withLock { $0[route.id] = notice.session } }
    deliver(route.id, notice)
  }

  /// Codex can ask and then answer by itself, many times over: notices that come close together are told as one, a
  /// conversation's latest.
  private func gather(_ notice: HookNotice) {
    let isFirst = next.withLock { next in
      let isFirst = next[notice.tool] == nil
      next[notice.tool, default: [:]][notice.session] = notice
      return isFirst
    }
    guard isFirst else { return }
    Task { [self] in
      try? await Task.sleep(for: gatherTime)
      tell(next.withLock { $0.removeValue(forKey: notice.tool) } ?? [:], in: notice.tool)
    }
  }

  /// A conversation known to be a task's is told to that task alone (plan 52). Nothing says whose the others are, so
  /// every task there whose own isn't known is told to look, once: that one asks, if any does.
  private func tell(_ notices: [String: HookNotice], in tool: CodingTool) {
    let running = tasks().filter { CodingRecipe.tool(in: $0.bundleID) == tool }
    var unknown: HookNotice?
    var told: Set<Int> = []
    for (session, notice) in notices {
      let own = conversations?.tasks(in: session) ?? []
      guard !own.isEmpty else {
        if unknown?.asks != true { unknown = notice }
        continue
      }
      var notice = notice
      notice.isTasksOwn = true
      for task in running where own.contains(task.id) {
        told.insert(task.id)
        deliver(task.id, notice)
      }
    }
    guard let unknown else { return }
    for task in running where !told.contains(task.id) && conversations?.isMatched(task.id) != true {
      deliver(task.id, unknown)
    }
  }

  /// The app's main and focused window titles, read through accessibility: the window a task works in. Window
  /// titles are screen text: only matched, never logged.
  @Sendable static func windowTitles(_ pid: pid_t) -> [String] {
    let app = AXRead.app(pid)
    let windows = [kAXMainWindowAttribute, kAXFocusedWindowAttribute].compactMap { AXRead.element(app, $0) }
    return Array(Set(windows.compactMap { AXRead.string(AXRead.copy($0, kAXTitleAttribute)) }))
  }
}
