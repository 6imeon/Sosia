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
  private let gather: Duration
  /// The notice each program's tasks will be told of next.
  private let next = Mutex<[CodingTool: HookNotice]>([:])

  init(
    tasks: @escaping @Sendable () -> [Running], titles: @escaping @Sendable (pid_t) -> [String] = HookDesk.windowTitles,
    deliver: @escaping @Sendable (Int, HookNotice) -> Void,
    gather: Duration = .seconds(2)
  ) {
    self.tasks = tasks
    self.titles = titles
    self.deliver = deliver
    self.gather = gather
  }

  /// A notice from the listener. A notice that means nothing is dropped before any task is looked at.
  func heard(_ notice: HookNotice) {
    guard notice.meaning != .ignored, !notice.isSosiasBrain else { return }
    guard notice.tool.noticesMatchOneTask else { return tellAll(notice) }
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
    guard let route = HookRouter.route(notice, among: candidates) else { return }
    if route.binds { bindings.withLock { $0[route.id] = notice.session } }
    deliver(route.id, notice)
  }

  /// Nothing says which conversation the notice is about, so every task in the program's app is told to look, as each
  /// is when the app changes on screen. Codex can ask and then answer by itself, many times over: notices that come
  /// close together are told as one, and one that asks is never lost behind one that is done.
  private func tellAll(_ notice: HookNotice) {
    let isFirst = next.withLock { next in
      let held = next[notice.tool]
      if held?.asks != true || notice.asks { next[notice.tool] = notice }
      return held == nil
    }
    guard isFirst else { return }
    Task { [self] in
      try? await Task.sleep(for: gather)
      guard let notice = next.withLock({ $0.removeValue(forKey: notice.tool) }) else { return }
      for task in tasks() where CodingRecipe.tool(in: task.bundleID) == notice.tool { deliver(task.id, notice) }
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
