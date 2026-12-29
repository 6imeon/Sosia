import Brain
import Foundation
import Synchronization
import os

/// What is kept of a job so it can be carried on after Sosia quits (plan 87), or gone back to later (plan 89): no words of
/// the owner's or the agent's.
nonisolated struct HandedRecord: Codable, Sendable, Equatable {
  var name: String
  var folder: URL
  var session: ConversationNumber
  /// None in a record from before there were two.
  var agent: CodeAgent?
  /// When it was last at work.
  var used: Date?
  /// It is done, or the owner cleared its card: it doesn't come back to the board by itself.
  var isOver: Bool?
  /// How many tokens it has used. None in a record from before they were kept.
  var tokens: Int?
  /// The disk's number of the folder, when Sosia made it.
  var made: Int?

  /// In a repository of the owner's: how the last job left it, and where it stood before when all that isn't committed is the
  /// agent's (plan 90).
  var left: String?
  var standing: String?
  /// The branch Sosia made for it, and whether the owner asked for a commit that isn't made yet.
  var branch: String?
  var wantsCommit: Bool?

  init(name: String, _ work: HandedWork, used: Date? = .now) {
    (self.name, folder, session, agent) = (name, work.folder, work.session, work.agent)
    (self.used, made) = (used, work.isMade ? ProjectFolder.number(work.folder) : nil)
    tokens = work.tokens
    (branch, wantsCommit) = (work.branch, work.wantsCommit ? true : nil)
  }

  /// The folder there now is the one Sosia made, and not another in its place, such as a repository of the owner's.
  var isMade: Bool { made != nil && made == ProjectFolder.number(folder) }

  /// The job as it comes back: it can go on. Its steps aren't kept, being the agent's words: it tells them again.
  var work: HandedWork {
    HandedWork(
      agent: agent ?? .original, folder: folder, session: session, began: nil, tokens: tokens ?? 0,
      hasBegun: true, isMade: isMade, wantsCommit: wantsCommit ?? false, branch: branch,
      note: HandedWork.unfinished)
  }
}

/// Those records, in a file the owner can read and delete: it is read each time, so that counts at once. No file when there
/// are none.
nonisolated final class HandedRecords: Sendable {
  static let standardFile = URL.applicationSupportDirectory.appending(path: "Sosia/Handed-over jobs.json")

  private let file: URL
  private let using = Mutex<Void>(())

  init(file: URL = standardFile) { self.file = file }

  var all: [HandedRecord] { using.withLock { _ in (try? read()) ?? [] } }

  /// One for each folder: a new conversation there takes the place of the old.
  func keep(_ record: HandedRecord) {
    write { records in
      var record = record
      if let old = records.first(where: { PastProject.isSame($0.folder, record.folder) }) {
        (record.left, record.standing) = (old.left, old.standing)
      }
      records.removeAll { $0.session == record.session || PastProject.isSame($0.folder, record.folder) }
      records.append(record)
    }
  }

  /// Changes the one for a folder, when there is one.
  func change(_ folder: URL, _ body: (inout HandedRecord) -> Void) {
    write { records in
      for index in records.indices where PastProject.isSame(records[index].folder, folder) { body(&records[index]) }
    }
  }

  /// None when there is no file. Throws for one that can't be read.
  private func read() throws -> [HandedRecord] {
    guard FileManager.default.fileExists(atPath: file.path) else { return [] }
    return try JSONDecoder().decode([HandedRecord].self, from: Data(contentsOf: file))
  }

  private func write(_ body: (inout [HandedRecord]) -> Void) {
    using.withLock { _ in
      do {
        var records: [HandedRecord] = []
        do { records = try read() } catch {
          // Never written over: the owner may want to mend it.
          let aside = file.deletingPathExtension().lastPathComponent + " unreadable \(UUID().uuidString.prefix(8)).json"
          try FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appending(path: aside))
          Self.log.error("the notes of jobs couldn't be read, and were put aside")
        }
        let before = records
        body(&records)
        guard records != before else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        let data = try encoder.encode(records)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
      } catch { Self.log.error("a job's note couldn't be kept") }
    }
  }

  private static let log = Logger(subsystem: "app.sosia", category: "jobs")
}
