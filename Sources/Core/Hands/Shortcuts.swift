import Foundation

/// The owner's own Shortcuts, run by macOS's `shortcuts` command (plan 73).
public enum Shortcuts {
  public struct Item: Sendable, Codable, Equatable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) { (self.id, self.name) = (id, name) }
  }

  static let command = "/usr/bin/shortcuts"
  /// A Shortcut may ask the owner things as it goes.
  static let limit: Duration = .seconds(120)

  public static func list() async -> [Item] {
    let found = try? await ChildRun.run(
      command, ["list", "--show-identifiers"], limit: .seconds(10), isStopped: { false })
    return found.map { items(in: $0.text) } ?? []
  }

  /// "Log water (0A1B2C3D-…)", one on each line.
  static func items(in text: String) -> [Item] {
    text.split(whereSeparator: \.isNewline).compactMap { line in
      guard let match = line.wholeMatch(of: /(.+) \(([0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12})\)/) else {
        return nil
      }
      return Item(id: String(match.2), name: String(match.1))
    }
  }

  /// Runs it, and gives what it hands back, if that is text. `input` goes in by a file only the owner can read.
  public static func run(_ item: Item, input: String?, isStopped: @escaping @Sendable () -> Bool)
    async throws(HandsError)
    -> String?
  {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sosia-shortcut-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let (given, made) = (folder.appending(path: "input.txt"), folder.appending(path: "output.txt"))
    var arguments = ["run", item.id, "--output-path", made.path, "--output-type", "public.utf8-plain-text"]
    do {
      try FileManager.default.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      if let input {
        try Data(input.utf8).write(to: given)
        arguments += ["--input-path", given.path]
      }
    } catch { throw .failed("the Shortcut couldn't be given its input") }
    let end = try await ChildRun.run(command, arguments, limit: limit, isStopped: isStopped)
    guard end.status == 0 else { throw .failed("the Shortcut ended with an error: \(end.error.prefix(300))") }
    return (try? String(contentsOf: made, encoding: .utf8)).flatMap { $0.isEmpty ? nil : $0 }
  }
}
