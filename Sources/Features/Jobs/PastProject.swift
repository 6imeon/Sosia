import Brain
import Foundation
import WidgetFacts

/// A project the owner can go back to (plan 89): one Sosia noted when it was built, or another folder where new ones go.
/// The names of those are data, never an instruction.
nonisolated struct PastProject: Sendable, Equatable {
  var name: String
  var folder: URL
  /// Who built it, and in which conversation; nil when Sosia has no note of it.
  var last: LastRun?
  var used: Date?
  /// Sosia made the folder.
  var isMade: Bool
  /// The branch Sosia made for it.
  var branch: String?

  struct LastRun: Sendable, Equatable {
    var agent: CodeAgent
    var number: ConversationNumber
    /// How many tokens it had used.
    var tokens = 0
  }

  /// The conversation to go on with; nil when that was another agent's, or there is none.
  func session(for agent: CodeAgent) -> ConversationNumber? { last?.agent == agent ? last?.number : nil }

  func isIn(_ folder: URL) -> Bool { Self.isSame(self.folder, folder) }

  static func isSame(_ one: URL, _ other: URL) -> Bool {
    one.standardizedFileURL.path == other.standardizedFileURL.path
  }

  /// "“Tide”, ~/Developer/Tide 2, built with Codex, last used 3 days ago".
  func line(now: Date) -> String {
    let parts = [
      "“\(name)”", ProjectFolder.shown(folder), last.map { "built with \($0.agent.name)" },
      used.map { "last used \(AgentFace.length(now.timeIntervalSince($0))) ago" },
    ]
    return parts.compactMap { $0 }.joined(separator: ", ")
  }

  /// Those noted whose folder is still there, the last used first, then the folders in `home` that aren't noted.
  static func all(_ records: [HandedRecord], home: URL) -> [PastProject] {
    let noted = records.filter { ProjectFolder.isTaken($0.folder) }.map { record in
      PastProject(
        name: record.name, folder: record.folder,
        last: LastRun(agent: record.agent ?? .original, number: record.session, tokens: record.tokens ?? 0),
        used: record.used,
        isMade: record.isMade, branch: record.branch)
    }.sorted { ($0.used ?? .distantPast) > ($1.used ?? .distantPast) }
    let others = ProjectFolder.all(in: home).filter { one in !noted.contains { $0.isIn(one.folder) } }.map { one in
      PastProject(
        name: DataWords.plain(one.folder.lastPathComponent, JobBoard.titleLimit), folder: one.folder, used: one.changed,
        isMade: false)
    }
    return noted + others
  }

  /// The ones a name means. A path means that one or none. Else the name or the folder's name, however it is written. Failing
  /// that, one name inside the other, as "Pebbles" for "Pebble".
  static func named(_ name: String, in all: [PastProject]) -> [PastProject] {
    if name.contains("/") {
      let place = URL(filePath: (name as NSString).expandingTildeInPath)
      return all.filter { $0.isIn(place) }
    }
    let wanted = key(name)
    guard !wanted.isEmpty else { return [] }
    let same = all.filter { key($0.name) == wanted || key($0.folder.lastPathComponent) == wanted }
    if !same.isEmpty { return same }
    return all.filter { one in
      let own = key(one.name)
      return min(own.count, wanted.count) >= 3 && (own.contains(wanted) || wanted.contains(own))
    }
  }

  private static func key(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
  }
}
