import Foundation
import os

/// Loggers for the shell. Never log what the user says, screen text or keys (CLAUDE.md).
nonisolated enum Log {
  static let subsystem = "app.sosia"
  static let app = Logger(subsystem: subsystem, category: "app")
  static let keys = Logger(subsystem: subsystem, category: "keys")
  static let permissions = Logger(subsystem: subsystem, category: "permissions")
  /// The coding programs' hooks (plan 31).
  static let hooks = Logger(subsystem: subsystem, category: "hooks")

  /// `~/Library/Logs/Sosia/`, created on demand. The action log lives here (plan 06).
  static func folder() throws -> URL {
    let url = FileManager.default.homeDirectoryForCurrentUser
      .appending(path: "Library/Logs/Sosia", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }
}
