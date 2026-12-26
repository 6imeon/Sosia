import Foundation

/// One of the owner's saved Codex conversations (plan 88). The name and the folder are other people's words: data.
public struct CodexConversation: Sendable, Equatable {
  public var id: String
  /// Nil when it has none. Its first message isn't given in its place: that is the owner's own words.
  public var name: String?
  public var folder: String
  public var used: Date
  /// Its last turn has no end yet: Codex is at work in it, or waits for the owner. From outside, the two look the same.
  /// Nil when that couldn't be read.
  public var isOpen: Bool?

  public init(id: String, name: String?, folder: String, used: Date, isOpen: Bool?) {
    (self.id, self.name, self.folder, self.used, self.isOpen) = (id, name, folder, used, isOpen)
  }
}

public enum CodexListing: Sendable, Equatable {
  case notInstalled
  case failed
  case listed([CodexConversation])
}

extension CodexCli {
  /// The conversations used in the last `span`, in the ChatGPT app or a terminal, latest first. No model is asked and no
  /// message is read. Of several programs, the first that can say.
  public static func conversations(within span: TimeInterval, now: Date = .now) async -> CodexListing {
    let programs = candidates()
    for cli in programs {
      guard let server = try? await isolatedServer(cli) else { continue }
      defer { server.kill() }
      if let all = try? await conversations(server, since: now.addingTimeInterval(-span)) { return .listed(all) }
    }
    return programs.isEmpty ? .notInstalled : .failed
  }

  /// The program a job of the owner's opens in: the one that can run it.
  public static func program() async -> String? { await find().cli }

  static func conversations(_ server: AppServer, since: Date) async throws -> [CodexConversation] {
    try await CodexSession.hello(server)
    let answer = try await server.request(
      "thread/list", ["limit": 20, "sortKey": "updated_at", "sortDirection": "desc"])
    guard let rows = answer["data"]?.array else { throw AppServer.Failure(message: "a list can't be read") }
    var found: [CodexConversation] = []
    for row in rows {
      guard let id = row["id"]?.string, let used = row["updatedAt"]?.number.map({ Date(timeIntervalSince1970: $0) }),
        used >= since
      else { continue }
      let turns = try? await server.request(
        "thread/turns/list", ["threadId": .string(id), "limit": 1, "sortDirection": "desc", "itemsView": "notLoaded"])
      found.append(
        CodexConversation(
          id: id, name: row["name"]?.string, folder: row["cwd"]?.string ?? "", used: used,
          isOpen: turns?["data"]?.array.map { $0.first.map(isOpen) ?? false }))
    }
    return found
  }

  /// A program that isn't running the turn calls it "interrupted" while it goes on. Only a turn that is over has an end.
  static func isOpen(_ turn: JSONValue) -> Bool {
    turn["completedAt"]?.number == nil && ["interrupted", "inProgress"].contains(turn["status"]?.string)
  }
}
