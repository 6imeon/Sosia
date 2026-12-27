import Foundation

/// One run of a macOS command, such as `shortcuts` or `osascript` (plan 73). What it prints goes to files of its own, so
/// however much it prints nothing waits on a full pipe.
public enum ChildRun {
  public struct Output: Sendable, Equatable {
    public var status: Int32
    public var text: String
    public var error: String
    /// It printed more than is read.
    public var isCut = false
  }

  /// The most that is read of what it prints.
  static let outputLimit = 200_000

  /// Runs until it ends, `limit` passes or `isStopped` says so; then it is ended. The command is named by its whole path,
  /// and its arguments go in as they are: no shell reads them. It gets only the few settings a command needs, with the
  /// system's own `PATH` unless another is given, and what `adding` says.
  @concurrent public static func run(
    _ command: String, _ arguments: [String], limit: Duration, path: String? = nil,
    adding: [String: String] = [:],
    isStopped: @escaping @Sendable () -> Bool
  ) async throws(HandsError) -> Output {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sosia-run-\(UUID().uuidString)")
    let (out, err) = (folder.appending(path: "out"), folder.appending(path: "err"))
    defer { try? FileManager.default.removeItem(at: folder) }
    let process = Process()
    do {
      try FileManager.default.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      try Data().write(to: out)
      try Data().write(to: err)
      process.executableURL = URL(filePath: command)
      process.arguments = arguments
      process.environment = environment.merging(path.map { ["PATH": $0] } ?? [:]) { $1 }.merging(adding) { $1 }
      process.standardInput = FileHandle.nullDevice
      process.standardOutput = try FileHandle(forWritingTo: out)
      process.standardError = try FileHandle(forWritingTo: err)
      try process.run()
    } catch { throw .failed("that couldn't be started") }
    let end = ContinuousClock.now + limit
    while process.isRunning {
      let stopped = isStopped() || Task.isCancelled
      if stopped || ContinuousClock.now > end {
        // What it started goes too, when it has a group of its own.
        let id = process.processIdentifier
        if id > 1, getpgid(id) == id { kill(-id, SIGTERM) } else { process.terminate() }
        throw stopped ? .halted(.stopped) : .failed("it didn't finish in time, so Sosia stopped waiting")
      }
      try? await Task.sleep(for: .milliseconds(20))
    }
    let size = (try? FileManager.default.attributesOfItem(atPath: out.path))?[.size] as? Int ?? 0
    return Output(
      status: process.terminationStatus, text: read(out), error: read(err), isCut: size > outputLimit)
  }

  private static func read(_ file: URL) -> String {
    guard let handle = try? FileHandle(forReadingFrom: file) else { return "" }
    defer { try? handle.close() }
    let data = (try? handle.read(upToCount: outputLimit)) ?? Data()
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static var environment: [String: String] {
    let own = ProcessInfo.processInfo.environment
    var kept = own.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "__CF_USER_TEXT_ENCODING"].contains($0.key) }
    kept["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
    return kept
  }
}
