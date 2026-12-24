import Foundation

/// Finds files by Spotlight, and only reads (plan 73).
public enum FileFinder {
  public enum Kind: String, Sendable, CaseIterable {
    case any, folder, pdf, image, movie, audio, document

    /// The type it must be, as Spotlight names it.
    var type: String? {
      switch self {
      case .any: nil
      case .folder: "public.folder"
      case .pdf: "com.adobe.pdf"
      case .image: "public.image"
      case .movie: "public.movie"
      case .audio: "public.audio"
      case .document: "public.composite-content"
      }
    }
  }

  public struct Found: Sendable, Equatable {
    public var path: String
    public var changed: Date?

    public init(path: String, changed: Date?) { (self.path, self.changed) = (path, changed) }
  }

  public static let limit = 20

  /// Files whose names have all of `words`; with none, those whose text has them. The last changed come first.
  public static func find(
    _ words: String, kind: Kind = .any, in folder: String? = nil, isStopped: @escaping @Sendable () -> Bool
  ) async throws(HandsError) -> [Found] {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let place = folder.map { ($0 as NSString).expandingTildeInPath } ?? home
    for byName in [true, false] {
      let end = try await ChildRun.run(
        "/usr/bin/mdfind", ["-onlyin", place, query(words, kind: kind, byName: byName)], limit: .seconds(8),
        isStopped: isStopped)
      let found = end.text.split(whereSeparator: \.isNewline).map(String.init).filter { isShown($0, home: home) }
        .map { path in
          Found(
            path: path,
            changed: (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date)
        }
        .sorted { ($0.changed ?? .distantPast) > ($1.changed ?? .distantPast) }
      if !found.isEmpty { return Array(found.prefix(limit)) }
    }
    return []
  }

  /// A Spotlight query. The words are only ever text in it: quotes, stars and backslashes are taken out.
  static func query(_ words: String, kind: Kind, byName: Bool) -> String {
    let clean = words.split { $0.isWhitespace || "\"*\\'?".contains($0) }
    let attribute = byName ? "kMDItemFSName" : "kMDItemTextContent"
    var parts = clean.map { "\(attribute) == \"*\($0)*\"cd" }
    if !byName { parts = clean.map { "\(attribute) == \"\($0)*\"cdw" } }
    if let type = kind.type { parts.append("kMDItemContentTypeTree == \"\(type)\"") }
    return parts.joined(separator: " && ")
  }

  /// Not the Library, nor what Finder hides.
  public static func isShown(_ path: String, home: String) -> Bool {
    !path.hasPrefix(home + "/Library/") && !path.split(separator: "/").contains { $0.hasPrefix(".") }
  }
}
