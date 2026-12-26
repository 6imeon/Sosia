import Foundation
import Synchronization

/// The `PATH` of the owner's own shell, asked for until it answers once (plan 87): `node` and the like are found there, and not in
/// what an app opened from Finder is given.
public final class LoginPath: Sendable {
  public static let shared = LoginPath()

  private let asking = Mutex<Task<String?, Never>?>(nil)

  public var value: String? {
    get async {
      let path = await asking.withLock { asking in
        if let asking { return asking }
        let new = Task { await Self.ask(ProcessInfo.processInfo.environment) }
        asking = new
        return new
      }.value
      if path == nil { asking.withLock { $0 = nil } }
      return path
    }
  }

  private static let mark = "sosia-path:"

  /// Nil when the shell says nothing in time. What its start-up files leave running may hold its output open, so the time is
  /// kept here too.
  static func ask(_ parent: [String: String]) async -> String? {
    guard let shell = parent["SHELL"], FileManager.default.isExecutableFile(atPath: shell) else { return nil }
    let kept = parent.filter { ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "PATH"].contains($0.key) }
    let (answers, answer) = AsyncStream.makeStream(of: String?.self)
    Task {
      let output = try? await ChildProcess.output(
        of: shell, ["-ilc", "printf '\\n\(mark)%s\\n' \"$PATH\""], environment: kept, directory: NSHomeDirectory(),
        timeout: .seconds(5))
      answer.yield(output.flatMap { read($0.text) })
    }
    let timer = Task {
      try await Task.sleep(for: .seconds(6))
      answer.finish()
    }
    defer { timer.cancel() }
    for await path in answers { return path }
    return nil
  }

  /// The path in what the shell printed, whatever its start-up files said round it.
  static func read(_ text: String) -> String? {
    let line = text.split(separator: "\n").last { $0.hasPrefix(mark) }
    let path = line.map { $0.dropFirst(mark.count) } ?? ""
    return path.contains("/") ? String(path) : nil
  }
}
