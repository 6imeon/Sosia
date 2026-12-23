import Foundation

/// Sosia's hook in a coding program (plans 31 and 50, docs/research/coding-apps.md): a small script that passes the
/// program's notice to Sosia's socket on this Mac, and the entries in the owner's file that run it. Added only with
/// the owner's yes; Settings removes it. Sosia never touches the program's login.
nonisolated struct CodingHook: Sendable {
  let tool: CodingTool
  /// Sosia's hooks folder, the script and the socket.
  var folder: URL
  /// The owner's file of hooks.
  var settings: URL

  static func standard(_ tool: CodingTool) -> CodingHook {
    CodingHook(
      tool: tool,
      folder: URL.applicationSupportDirectory.appending(path: "Sosia/Hooks", directoryHint: .isDirectory),
      settings: tool.settings)
  }

  /// Each run's limit, in seconds: the script takes well under one.
  static let timeout = 5

  var script: URL { folder.appending(path: "\(tool.rawValue)-notice.sh") }
  var socket: URL { folder.appending(path: "\(tool.rawValue).sock") }

  /// The marks of messages a task is typing (`TaskConversations`).
  var marks: URL { folder.appending(path: "\(tool.rawValue)-marks") }

  /// The command in the owner's file: the script's path, quoted for the shell ("Application Support" has a
  /// space).
  var command: String { Self.quoted(script.path) }

  /// A path in single quotes for the shell.
  static func quoted(_ path: String) -> String {
    "'" + path.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
  }

  /// The script: it passes stdin to the socket and always exits 0, so the program carries on when Sosia isn't
  /// running. It prints nothing: words from a hook would reach the program.
  var scriptText: String {
    let pass = "/usr/bin/nc -U -w 2 \(Self.quoted(socket.path)) >/dev/null 2>&1"
    switch tool {
    case .claudeCode:
      return """
        #!/bin/sh
        # Sosia's \(tool.name) hook: passes \(tool.name)'s notice to Sosia, on this Mac, and nothing else.
        \(pass)
        exit 0

        """
    // Codex hands over every message sent, the owner's own too. Those never leave the script: it only says that a
    // message is one a task typed, and in which conversation. A notice `plutil` can't read (one with a NUL in it) still
    // goes: only a notice has its event's name unescaped. A message it can't read is dropped.
    case .codex:
      return #"""
        #!/bin/sh
        # Sosia's Codex hook, on this Mac. Notices go to Sosia. A message sent never does: only its conversation's id,
        # and only when Sosia typed it.
        exec 2>/dev/null
        export LC_ALL=C
        notice=$(cat; echo .)
        notice=${notice%.}
        get() { printf %s "$notice" | /usr/bin/plutil -extract "$1" raw -o - -- -; }
        named() { printf %s "$notice" | grep -Eq "\"hook_event_name\"[[:space:]]*:[[:space:]]*\"($1)\""; }
        if event=$(get hook_event_name); then :
        elif named UserPromptSubmit; then exit 0
        elif named 'PermissionRequest|Stop'; then event=Stop
        fi
        case $event in
        PermissionRequest | Stop) printf %s "$notice" | \#(pass) ;;
        UserPromptSubmit)
          marks=\#(Self.quoted(marks.path))
          [ -s "$marks" ] || exit 0
          prompt=$(get prompt) || exit 0
          salt=$(head -n 1 "$marks")
          # Bytes of a no-break space, and the first two of curly quotes, dashes and their like.
          space=$(printf '\302\240')
          dashes=$(printf '\342\200')
          plain() { sed "s/$space//g; s/$dashes.//g" | tr -d '\000-\057\072-\100\133-\140\173-\177'; }
          mark() { { printf %s "$salt"; plain; } | /sbin/sha256sum | cut -c 1-64; }
          whole=$(printf %s "$prompt" | mark)
          # Codex's own app can put files and other context first, under a heading of its own.
          asked=$(printf %s "$prompt" | sed -n '/^## My request/,$p' | sed 1d | mark)
          for one in "$whole" "$asked"; do
            grep -qxF "$one" "$marks" || continue
            session=$(get session_id | tr -cd 'A-Za-z0-9_-')
            printf '{"hook_event_name":"UserPromptSubmit","session_id":"%s","mark":"%s"}' "$session" "$one" | \#(pass)
            break
          done
          ;;
        esac
        exit 0

        """#
    }
  }

  enum Failure: Error, Equatable {
    /// The settings file isn't a JSON object, so it is left alone.
    case notAnObject
    /// Its `hooks` isn't the shape the program documents, so it is left alone.
    case oddHooks
    /// It is a link to a file that isn't there, so it is left alone.
    case danglingLink
    case couldntRead
    case couldntWrite(String)

    func words(_ tool: CodingTool) -> String {
      let file = tool.file
      return switch self {
      case .notAnObject: "\(file) isn't plain JSON, so Sosia left it alone."
      case .oddHooks: "The hooks in \(file) aren't in the usual shape, so Sosia left it alone."
      case .danglingLink: "\(file) is a link to a file that isn't there, so Sosia left it alone."
      case .couldntRead: "Sosia couldn't read \(file), so it left it alone."
      case .couldntWrite(let why): "Sosia couldn't change \(file): \(why)."
      }
    }
  }

  /// How much of Sosia's hook the owner's file holds.
  enum State: Sendable, Equatable {
    case absent
    /// Some events' entries are there and others aren't, as when it was added before a new one came (plan 52): Add puts
    /// it right, Remove takes it out.
    case partial
    case added
  }

  /// A copy of the settings as they were before Sosia's last change, kept in Sosia's own folder: not beside the
  /// file, which may be in a dotfiles repo.
  var backup: URL { folder.appending(path: tool.backupName) }

  // MARK: - On disk

  var state: State {
    guard let object = try? read() else { return .absent }
    if Self.hasEntries(object, events: tool.events, command: command) { return .added }
    return Self.hasAnyEntry(object, events: tool.events, command: command) ? .partial : .absent
  }

  /// Whether the owner's file runs Sosia's hook on every event.
  var isAdded: Bool { state == .added }

  /// Adds the entries, then writes the script they run. The settings are read first, so a file Sosia leaves alone
  /// leaves no script behind.
  func add() throws(Failure) {
    let object = try read()
    guard Self.fits(object, events: tool.events) else { throw .oddHooks }
    do {
      try makeFolder()
      try Data(scriptText.utf8).write(to: script, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    } catch {
      throw .couldntWrite("the hook's script wasn't written")
    }
    let added = Self.adding(to: object, events: tool.events, command: command, timeout: Self.timeout)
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
      throw .couldntWrite("the file wasn't written")
    }
  }

  // MARK: - The edit, pure

  /// The settings with Sosia's entries added to each event, unless they are there already. Every other key and
  /// entry stays as it was.
  static func adding(
    to settings: [String: Any], events: [String], command: String, timeout: Int
  ) -> [String: Any] {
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

  /// Whether `hooks` and its events are the shape the program documents, or absent.
  static func fits(_ settings: [String: Any], events: [String]) -> Bool {
    guard let value = settings["hooks"] else { return true }
    guard let hooks = value as? [String: Any] else { return false }
    return events.allSatisfy { hooks[$0] == nil || hooks[$0] is [Any] }
  }

  /// Whether any event runs Sosia's hook.
  static func hasAnyEntry(_ settings: [String: Any], events: [String], command: String) -> Bool {
    guard let hooks = settings["hooks"] as? [String: Any] else { return false }
    return events.contains { event in
      (hooks[event] as? [Any] ?? []).contains { holds($0, command: command) }
    }
  }

  /// Whether every event runs Sosia's hook.
  static func hasEntries(_ settings: [String: Any], events: [String], command: String) -> Bool {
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
