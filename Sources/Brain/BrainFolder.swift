// Adapted from Lathe: shell/Sources/LatheCore/ClaudeCli.swift (the empty working directory).
import Foundation
import Synchronization

/// The brain's folders for one app run: an empty working directory for a plan's program, and, for Claude Code, a
/// separate folder for the system prompt file. The working directory stays the same all run, because Claude Code
/// writes it into every request and a new one would change the cached prefix; it is replaced if anything lands in
/// it.
public final class BrainFolder: Sendable {
  private let root: URL
  private let current = Mutex<URL?>(nil)

  public init(root: URL = FileManager.default.temporaryDirectory.appending(path: "sosia-brain-\(UUID().uuidString)")) {
    self.root = root
  }

  public func workingDirectory() throws -> URL {
    try current.withLock { current in
      let manager = FileManager.default
      if let directory = current, (try? manager.contentsOfDirectory(atPath: directory.path))?.isEmpty == true {
        return directory
      }
      let made = root.appending(path: "cwd-\(UUID().uuidString)", directoryHint: .isDirectory)
      try manager.createDirectory(at: made, withIntermediateDirectories: true)
      current = made
      return made
    }
  }

  /// Writes the system prompt to a file outside the working directory, and returns its path.
  public func writeSystemPrompt(_ text: String) throws -> String {
    let folder = root.appending(path: "prompt", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "system.md")
    try Data(text.utf8).write(to: file, options: .atomic)
    return file.path
  }

  /// The system prompt bundled with the brain.
  public static func bundledSystemPrompt() throws -> String {
    try bundledPrompt(named: "system")
  }

  /// A prompt bundled with the brain: `system` for the conductor, `task` for a background task (plan 30),
  /// `research` for a research session (plan 32), `fares` for flight prices (plan 60).
  public static func bundledPrompt(named name: String) throws -> String {
    guard let url = Bundle.module.url(forResource: name, withExtension: "md") else {
      throw BrainFailure("The brain's system prompt is missing from the app.")
    }
    return try String(contentsOf: url, encoding: .utf8)
  }
}
