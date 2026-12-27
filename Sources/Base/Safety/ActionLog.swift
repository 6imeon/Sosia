import Foundation
import os

/// One line of the action log (SPEC §11 "Log"; docs/research/eyes-hands-safety.md §7.6): what Sosia did or didn't
/// do, when, in which app and to which control. A control is kept by role, id and frame, never its label, which is
/// screen text. Typed text is kept as a length only, and nothing the user said is ever written.
public struct ActionLogEntry: Codable, Sendable, Equatable {
  public struct Target: Codable, Sendable, Equatable {
    public var role: String?
    public var id: String?
    public var frame: [Int]?
    public var secure: Bool?

    public init(role: String? = nil, id: String? = nil, frame: [Int]? = nil, secure: Bool = false) {
      self.role = role
      self.id = id
      self.frame = frame
      self.secure = secure ? true : nil
    }
  }

  public struct TextInfo: Codable, Sendable, Equatable {
    public var len: Int
    /// The longest run of its words that was on the screen and that the owner never said, as a count (plan 65).
    public var copied: Int?
  }

  /// What a step's result waited for after the step itself (plan 33), in milliseconds: the screen settling, the
  /// fresh look, and the frame. Nil: not done.
  public struct After: Codable, Sendable, Equatable {
    public var settleMs: Int?
    /// How the wait for the screen ended, as `SettleRule.Outcome` names it (plan 65).
    public var settle: String?
    public var lookMs: Int?
    public var frameMs: Int?

    public init(settleMs: Int? = nil, settle: String? = nil, lookMs: Int? = nil, frameMs: Int? = nil) {
      self.settleMs = settleMs
      self.settle = settle
      self.lookMs = lookMs
      self.frameMs = frameMs
    }
  }

  public var ts: String = ""
  public var seq: Int = 0
  /// `tool` for a tool call; `blocked`, `cancelled`, `stopped`, `refused` (never a step: the kind of fault alone) or `pause_by_user` for the rest; `after` for the
  /// time a done step's result took after it.
  public var kind: String
  public var tool: String?
  public var action: String?
  public var app: String?
  public var target: Target?
  public var text: TextInfo?
  public var via: String?
  public var because: String?
  public var risk: String?
  public var confirm: String?
  public var result: String
  public var ms: Int?
  public var after: After?
  /// How long a background task's step waited for its turn, and where it was done: `behind` the owner's app, or why it
  /// needed the front (plan 76).
  public var waitedMs: Int?
  public var place: String?

  public init(
    kind: String = "tool", tool: String? = nil, action: String? = nil, app: String? = nil, target: Target? = nil,
    typed: String? = nil, copied: Int? = nil, via: String? = nil, because: String? = nil, risk: String? = nil,
    confirm: String? = nil,
    result: String, ms: Int? = nil, after: After? = nil, waitedMs: Int? = nil,
    place: String? = nil
  ) {
    self.kind = kind
    self.tool = tool
    self.action = action
    self.app = app
    self.target = target
    self.text = typed.map { TextInfo(len: $0.count, copied: copied) }
    self.via = via
    self.because = because
    self.risk = risk
    self.confirm = confirm
    self.result = result
    self.ms = ms
    self.after = after
    self.waitedMs = waitedMs
    self.place = place
  }
}

/// JSON Lines at `~/Library/Logs/Sosia/actions-YYYY-MM-DD.jsonl`, readable by the owner only, kept 14 days. Local
/// only.
public actor ActionLog {
  private let folder: URL
  private let keepDays: Int
  private let now: @Sendable () -> Date
  private var seq = 0
  private var prunedDay: String?
  private static let log = Logger(subsystem: "app.sosia", category: "actions")

  public init(folder: URL, keepDays: Int = 14, now: @escaping @Sendable () -> Date = Date.init) {
    self.folder = folder
    self.keepDays = keepDays
    self.now = now
  }

  /// The owner's log folder.
  public static func standardFolder() -> URL {
    FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/Sosia", directoryHint: .isDirectory)
  }

  public func write(_ entry: ActionLogEntry) {
    var entry = entry
    let date = now()
    seq += 1
    entry.seq = seq
    entry.ts = Self.timestamp(date)
    do {
      let line = try Self.encode(entry) + Data("\n".utf8)
      try append(line, to: file(for: date))
    } catch {
      Self.log.error("action log not written: \(String(describing: error), privacy: .public)")
    }
  }

  static func encode(_ entry: ActionLogEntry) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(entry)
  }

  static func timestamp(_ date: Date) -> String {
    date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted))
  }

  static func day(_ date: Date) -> String {
    date.formatted(.iso8601.year().month().day().dateSeparator(.dash))
  }

  func file(for date: Date) throws -> URL {
    let manager = FileManager.default
    try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let day = Self.day(date)
    if prunedDay != day {
      prunedDay = day
      prune(before: date)
    }
    let url = folder.appending(path: "actions-\(day).jsonl")
    if !manager.fileExists(atPath: url.path) {
      guard manager.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
        throw CocoaError(.fileWriteNoPermission)
      }
    }
    return url
  }

  private func append(_ data: Data, to url: URL) throws {
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: data)
  }

  /// Deletes action logs older than `keepDays`.
  private func prune(before date: Date) {
    let manager = FileManager.default
    guard let names = try? manager.contentsOfDirectory(atPath: folder.path) else { return }
    let cutoff = Self.day(date.addingTimeInterval(-Double(keepDays) * 86_400))
    for name in names where name.hasPrefix("actions-") && name.hasSuffix(".jsonl") {
      let day = name.dropFirst("actions-".count).dropLast(".jsonl".count)
      if day.count == 10, String(day) < cutoff { try? manager.removeItem(at: folder.appending(path: name)) }
    }
  }
}
