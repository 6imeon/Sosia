import Foundation

/// Sosia's Claude Code hook (plan 31, docs/research/coding-apps.md): a small script that passes Claude Code's
/// notice to Sosia's socket on this Mac, and the two entries in the owner's `~/.claude/settings.json` that run it.
/// Added only with the owner's yes; Settings removes it. Sosia never touches the Claude login.
nonisolated struct ClaudeHook: Sendable {
  /// Sosia's hooks folder, the script and the socket.
  var folder: URL
  /// The owner's Claude Code settings.
  var settings: URL

  static let standard = ClaudeHook(
    folder: URL.applicationSupportDirectory.appending(path: "Sosia/Hooks", directoryHint: .isDirectory),
    settings: URL.homeDirectory.appending(path: ".claude/settings.json"))

  static let scriptName = "claude-notice.sh"
  static let socketName = "claude.sock"
  /// Each run's limit in Claude Code, in seconds: the script takes well under one.
  static let timeout = 5

  var script: URL { folder.appending(path: Self.scriptName) }
  var socket: URL { folder.appending(path: Self.socketName) }

  /// The command in Claude Code's settings: the script's path, quoted for the shell ("Application Support" has a
  /// space).
  var command: String { Self.quoted(script.path) }

  /// A path in single quotes for the shell.
  static func quoted(_ path: String) -> String {
    "'" + path.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
  }

  /// The script: it passes stdin to the socket and always exits 0, so Claude Code carries on when Sosia isn't
  /// running.
  var scriptText: String {
    """
    #!/bin/sh
    # Sosia's Claude Code hook: passes Claude Code's notice to Sosia, on this Mac, and nothing else.
    /usr/bin/nc -U -w 2 \(Self.quoted(socket.path)) >/dev/null 2>&1
    exit 0

    """
  }

  enum Failure: Error, Equatable {
    /// The settings file isn't a JSON object, so it is left alone.
    case notAnObject
    /// Its `hooks` isn't the shape Claude Code documents, so it is left alone.
    case oddHooks
    /// It is a link to a file that isn't there, so it is left alone.
    case danglingLink
    case couldntRead
    case couldntWrite(String)

    var words: String {
      switch self {
      case .notAnObject: "Claude Code's settings file isn't plain JSON, so Sosia left it alone."
      case .oddHooks: "The hooks in Claude Code's settings file aren't in the usual shape, so Sosia left it alone."
      case .danglingLink: "Claude Code's settings file is a link to a file that isn't there, so Sosia left it alone."
      case .couldntRead: "Sosia couldn't read Claude Code's settings file, so it left it alone."
      case .couldntWrite(let why): "Sosia couldn't change Claude Code's settings: \(why)."
      }
    }
  }

  /// How much of Sosia's hook Claude Code's settings hold.
  enum State: Sendable, Equatable {
    case absent
    /// One event's entry is there and the other isn't: Add puts it right, Remove takes it out.
    case partial
    case added
  }

  /// A copy of the settings as they were before Sosia's last change, kept in Sosia's own folder: not beside the
  /// file, which may be in a dotfiles repo.
  var backup: URL { folder.appending(path: "settings-backup.json") }

  // MARK: - On disk

  var state: State {
    guard let object = try? read() else { return .absent }
    if Self.hasEntries(object, command: command) { return .added }
    return Self.hasAnyEntry(object, command: command) ? .partial : .absent
  }

  /// Whether Claude Code's settings run Sosia's hook on every event.
  var isAdded: Bool { state == .added }

  /// Adds the entries, then writes the script they run. The settings are read first, so a file Sosia leaves alone
  /// leaves no script behind.
  func add() throws(Failure) {
    let object = try read()
    guard Self.fits(object) else { throw .oddHooks }
    do {
      try makeFolder()
      try Data(scriptText.utf8).write(to: script, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    } catch {
      throw .couldntWrite("the hook's script wasn't written")
    }
    let added = Self.adding(to: object, command: command, timeout: Self.timeout)
    if !NSDictionary(dictionary: added).isEqual(to: object) { try write(added) }
  }

  /// Takes Sosia's entries out, each one there, and nothing else; then the script.
  func remove() throws(Failure) {
    let object = try read()
    let removed = Self.removing(from: object, command: command)
    if !NSDictionary(dictionary: removed).isEqual(to: object) { try write(removed) }
    try? FileManager.default.removeItem(at: script)
  }

  private func makeFolder() throws {
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
  }

  /// The file to read and write: the settings file, or the file its link points at.
  private func target() throws(Failure) -> URL? {
    let manager = FileManager.default
    guard let kind = try? manager.attributesOfItem(atPath: settings.path)[.type] as? FileAttributeType else {
      return nil
    }
    guard kind == .typeSymbolicLink else { return settings }
    let resolved = settings.resolvingSymlinksInPath()
    guard resolved.path != settings.path, manager.fileExists(atPath: resolved.path) else { throw .danglingLink }
    return resolved
  }

  /// The settings as a JSON object; an empty one only when there is no file yet.
  private func read() throws(Failure) -> [String: Any] {
    guard let target = try target() else { return [:] }
    guard let data = try? Data(contentsOf: target) else { throw .couldntRead }
    guard !data.isEmpty else { return [:] }
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw .notAnObject }
    return object
  }

  /// Keeps a backup, then writes through a link to its target, swapping in a whole new file.
  private func write(_ object: [String: Any]) throws(Failure) {
    let target = try target() ?? settings
    do {
      let manager = FileManager.default
      if let old = try? Data(contentsOf: target) {
        try makeFolder()
        try old.write(to: backup, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
      }
      try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
      let data = try JSONSerialization.data(
        withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
      try (data + Data("\n".utf8)).write(to: target, options: .atomic)
    } catch {
      throw .couldntWrite("the settings file wasn't written")
    }
  }

  // MARK: - The edit, pure

  /// The events Sosia's hook runs on.
  static let events = ["Notification", "Stop"]

  /// The settings with Sosia's entries added to each event, unless they are there already. Every other key and
  /// entry stays as it was.
  static func adding(to settings: [String: Any], command: String, timeout: Int) -> [String: Any] {
    var settings = settings
    var hooks = settings["hooks"] as? [String: Any] ?? [:]
    for event in events {
      var groups = hooks[event] as? [Any] ?? []
      guard !groups.contains(where: { holds($0, command: command) }) else { continue }
      groups.append(["hooks": [["type": "command", "command": command, "timeout": timeout]]])
      hooks[event] = groups
    }
    settings["hooks"] = hooks
    return settings
  }

  /// The settings without Sosia's entries. A group, an event or the hooks table left empty by that goes too.
  static func removing(from settings: [String: Any], command: String) -> [String: Any] {
    var settings = settings
    guard var hooks = settings["hooks"] as? [String: Any] else { return settings }
    for (event, value) in hooks {
      guard let groups = value as? [Any] else { continue }
      let kept: [Any] = groups.compactMap { group in
        guard var group = group as? [String: Any], let handlers = group["hooks"] as? [Any] else { return group }
        let others = handlers.filter { !isOurs($0, command: command) }
        guard others.count != handlers.count else { return group }
        guard !others.isEmpty else { return nil }
        group["hooks"] = others
        return group
      }
      hooks[event] = kept.isEmpty ? nil : kept
    }
    settings["hooks"] = hooks.isEmpty ? nil : hooks
    return settings
  }

  /// Whether `hooks` and its events are the shape Claude Code documents, or absent.
  static func fits(_ settings: [String: Any]) -> Bool {
    guard let value = settings["hooks"] else { return true }
    guard let hooks = value as? [String: Any] else { return false }
    return events.allSatisfy { hooks[$0] == nil || hooks[$0] is [Any] }
  }

  /// Whether any event runs Sosia's hook.
  static func hasAnyEntry(_ settings: [String: Any], command: String) -> Bool {
    guard let hooks = settings["hooks"] as? [String: Any] else { return false }
    return events.contains { event in
      (hooks[event] as? [Any] ?? []).contains { holds($0, command: command) }
    }
  }

  /// Whether every event runs Sosia's hook.
  static func hasEntries(_ settings: [String: Any], command: String) -> Bool {
    guard let hooks = settings["hooks"] as? [String: Any] else { return false }
    return events.allSatisfy { event in
      (hooks[event] as? [Any] ?? []).contains { holds($0, command: command) }
    }
  }

  private static func holds(_ group: Any, command: String) -> Bool {
    guard let handlers = (group as? [String: Any])?["hooks"] as? [Any] else { return false }
    return handlers.contains { isOurs($0, command: command) }
  }

  private static func isOurs(_ handler: Any, command: String) -> Bool {
    (handler as? [String: Any])?["command"] as? String == command
  }
}
