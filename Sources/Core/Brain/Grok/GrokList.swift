import Foundation

extension GrokCli {
  /// The conversations that are open or were used in the last `span`, latest first. No model is asked and no message is read.
  public static func conversations(within span: TimeInterval, now: Date = .now) async -> SavedListing {
    let programs = candidates()
    for cli in programs {
      guard let server = try? server(cli) else { continue }
      defer { server.kill() }
      if (try? await hello(server)) != nil,
        let all = try? await SavedConversation.list(server, open: open(), since: now.addingTimeInterval(-span))
      {
        return .listed(all)
      }
    }
    return programs.isEmpty ? .notInstalled : .failed
  }

  /// The conversations open in a terminal now, each with its program, from the list Grok Build keeps of them. One it left
  /// behind when it was cut off is told by its program: that has gone.
  public static func open() -> [String: pid_t] {
    let home =
      ProcessInfo.processInfo.environment["GROK_HOME"].map { URL(filePath: $0) }
      ?? .homeDirectory.appending(path: ".grok")
    guard let text = try? String(contentsOf: home.appending(path: "active_sessions.json"), encoding: .utf8) else {
      return [:]
    }
    return open(text, isRunning: isItsProgram)
  }

  static func open(_ text: String, isRunning: (pid_t) -> Bool) -> [String: pid_t] {
    var open: [String: pid_t] = [:]
    for row in JSONValue.parse(text)?.array ?? [] {
      guard let id = row["session_id"]?.string, let pid = row["pid"]?.whole.flatMap(pid_t.init(exactly:)), pid > 1,
        isRunning(pid)
      else { continue }
      open[id] = pid
    }
    return open
  }

  /// A number is given to another program later.
  private static func isItsProgram(_ pid: pid_t) -> Bool {
    // Four times the longest path, as Apple's own header has it.
    var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = Int(proc_pidpath(pid, &path, UInt32(path.count)))
    guard length > 0 else { return false }
    return URL(filePath: String(decoding: path.prefix(length), as: UTF8.self)).lastPathComponent.contains(
      /^(grok|agent-host)/)
  }
}
