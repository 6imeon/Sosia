import Foundation

/// One of the owner's saved conversations with an agent that lists them by ACP (plans 91 and 94). The name and the folder are
/// other people's words: data.
public struct SavedConversation: Sendable, Equatable {
  public var id: String
  public var name: String?
  public var folder: String
  public var used: Date
  /// The program that has it open in a terminal now, when that can be told.
  public var pid: pid_t?

  public init(id: String, name: String?, folder: String, used: Date, pid: pid_t? = nil) {
    (self.id, self.name, self.folder, self.used, self.pid) = (id, name, folder, used, pid)
  }

  /// Those that are in `open` or were used after `since`, latest first. The program has been said hello to.
  static func list(
    _ server: AppServer, open: [String: pid_t] = [:], since: Date
  ) async throws -> [SavedConversation] {
    var (rows, next): ([JSONValue], JSONValue) = ([], .null)
    // The latest come first, some at a time. An open one may be further back; the limit is for a list without an end.
    for _ in 0..<10 {
      let answer = try await server.request("session/list", next == .null ? [:] : ["cursor": next])
      guard let more = answer["sessions"]?.array else { throw AppServer.Failure(message: "a list can't be read") }
      rows += more
      next = answer["nextCursor"] ?? .null
      let found = Set(rows.compactMap { $0["sessionId"]?.string })
      let isPast = more.last?["updatedAt"]?.string.flatMap(AcpReading.date).map { $0 < since } ?? true
      if next == .null || more.isEmpty || (isPast && open.keys.allSatisfy(found.contains)) { break }
    }
    return rows.compactMap { row -> SavedConversation? in
      // A helper's is part of another.
      guard row["_meta"]?[AcpReading.helper] == nil else { return nil }
      guard let id = row["sessionId"]?.string, let used = row["updatedAt"]?.string.flatMap(AcpReading.date) else {
        return nil
      }
      guard used >= since || open[id] != nil else { return nil }
      return SavedConversation(
        id: id, name: row["title"]?.string, folder: row["cwd"]?.string ?? "", used: used, pid: open[id])
    }.sorted { $0.used > $1.used }
  }
}

public enum SavedListing: Sendable, Equatable {
  case notInstalled
  case failed
  case listed([SavedConversation])
}
