import Foundation

/// A plan's program, put on this Mac by its maker's own installer at the owner's click (plan 124). It runs as it would in
/// Terminal, out of sight, and Sosia brings no program of its own. Installing again brings the newest.
public struct PlanInstall: Sendable {
  /// The maker's documented script.
  let script: URL
  let shell: String
  var environment: [String: String] = [:]
  /// Where the program is while it arrives, in the home folder, so that Sosia can say how much has come. Only sizes are read.
  var arrivesIn: String?
  /// How much it is and who it comes from: "340 MB from Anthropic".
  public let about: String

  /// The only variables the installer inherits, with the system's own programs to find.
  private static let inherited = ["HOME", "USER", "LOGNAME", "SHELL", "LANG", "LC_ALL", "LC_CTYPE", "TZ"]

  /// True once the installer says that all is well. Cancelling stops it, with all that it started. `progress` is told how many
  /// bytes have come.
  func run(
    parent: [String: String] = ProcessInfo.processInfo.environment, limit: Duration = .seconds(3_600),
    fetch: @Sendable (URL) async -> Data? = Self.fetch, progress: @escaping @Sendable (Int64) -> Void
  ) async -> Bool {
    // A page that says "not here" isn't an installer.
    guard let text = await fetch(script), text.starts(with: Data("#!".utf8)), !Task.isCancelled else { return false }
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "sosia-install-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "install.sh")
    var given = parent.filter { Self.inherited.contains($0.key) }.merging(environment) { $1 }
    given["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
    // What it leaves there when it is stopped goes with the folder.
    given["TMPDIR"] = folder.path
    let start = Date()
    guard
      (try? FileManager.default.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil,
      (try? text.write(to: file)) != nil,
      let child = try? ChildProcess(
        executable: shell, arguments: [file.path], environment: given, directory: folder.path)
    else { return false }
    // It has nobody to ask.
    child.closeInput()
    let arriving = arrivesIn.flatMap { place in given["HOME"].map { URL(filePath: $0).appending(path: place) } }
    let watch = Task {
      while (try? await Task.sleep(for: .seconds(1))) != nil {
        if let size = arriving.map({ Self.come(to: $0, since: start) })?.map(\.size).max(), size > 0 { progress(size) }
      }
    }
    defer { watch.cancel() }
    let isDone = await child.finish(within: limit) == 0 && !Task.isCancelled
    // Half a program is of no use to anybody.
    if !isDone, let arriving {
      for file in Self.come(to: arriving, since: start) { try? FileManager.default.removeItem(at: file.url) }
    }
    return isDone
  }

  /// What this installer has brought there so far.
  private static func come(to folder: URL, since start: Date) -> [(url: URL, size: Int64)] {
    let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
    let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
    return (files ?? []).compactMap { file in
      guard let facts = try? file.resourceValues(forKeys: keys), facts.isRegularFile == true, let size = facts.fileSize,
        let changed = facts.contentModificationDate, changed >= start
      else { return nil }
      return (file, Int64(size))
    }
  }

  @Sendable private static func fetch(_ page: URL) async -> Data? {
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    guard let (data, answer) = try? await session.data(from: page), (answer as? HTTPURLResponse)?.statusCode == 200,
      answer.url?.scheme == "https", data.count < 1_000_000
    else { return nil }
    return data
  }
}
