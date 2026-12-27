import AXKit
import Brain
import Foundation
import os

/// Where one turn's time went (docs/research/feel.md §1), measured from the moment the user stopped speaking.
/// Numbers only: it never holds what was said.
nonisolated struct TurnTiming: Sendable, Equatable {
  enum Stage: String, Sendable, CaseIterable {
    /// The listener decided the turn was over.
    case turnEnd
    /// The turn went to the brain.
    case sent
    /// The brain's first text arrived, before narration decides whether to say it (plan 33).
    case firstText
    case firstWord
    case firstAudio
    /// The first tool of any kind started.
    case firstTool
    /// The first tool that shows or changes something started: not a look.
    case firstAction
    /// The first widget, or its first part, showed (plan 57).
    case firstWidget
    /// The brain finished the turn.
    case done

    /// The Instruments event for the stages worth seeing on a timeline.
    var signpostName: StaticString? {
      switch self {
      case .firstWord: "first word"
      case .firstAudio: "first audio"
      case .firstAction: "first action"
      case .firstWidget: "first widget"
      case .turnEnd, .sent, .firstText, .firstTool, .done: nil
      }
    }
  }

  /// How the reply ended.
  enum End: String, Sendable {
    case completed, interrupted, refused, failed
    /// The user started a new turn before the reply was over.
    case superseded
    /// The user talked over the reply.
    case cutIn
    /// Stop, Esc-Esc or sleep.
    case stopped

    init(_ end: TurnEnd) {
      switch end {
      case .completed: self = .completed
      case .interrupted: self = .interrupted
      case .refused: self = .refused
      case .failed: self = .failed
      }
    }
  }

  /// Whether the tool is something the user sees happen: anything but a look, clearing the marks away, or the
  /// transcript box.
  static func isSeen(_ tool: String) -> Bool {
    !SosiaToolHost.looks.contains(tool) && !SosiaToolHost.unseen.contains(tool)
  }

  let speechEnd: ContinuousClock.Instant
  private(set) var marks: [Stage: Duration] = [:]
  var tools = 0
  /// How long at least one of Sosia's tools was running (plan 33). Overlapping tools count once, and the wait for
  /// the owner's own step isn't passed in, so the rest of the turn is the model and the waiting for it.
  private(set) var toolTime: Duration = .zero
  private var running: Set<String> = []
  private var busySince: ContinuousClock.Instant?
  /// When the tools of each batch were all done: what the next round waited from.
  private var batchEnds: [ContinuousClock.Instant] = []
  /// Each reply from the model in the turn (plan 65).
  private(set) var rounds: [Round] = []
  var end: End?
  /// The pace as the turn ended (plan 18).
  var pace: Pace?
  /// What hearing the end of the turn took (plan 100).
  var hearing: Hearing?

  /// The listener's own work after the last word, which its audio times leave out: the words, and whether it was the end.
  struct Hearing: Equatable, Sendable {
    var words: Double?
    var decision: Double?
    /// How sure Smart Turn was, 0–1.
    var sureness: Float?
  }

  init(speechEnd: ContinuousClock.Instant) {
    self.speechEnd = speechEnd
  }

  /// When the user really stopped speaking, from when `turnEnded` arrived and the listener's own times (audio ms).
  /// The listener reports speech stopping `trailingSilence` after the last voiced audio.
  static func speechEnd(
    turnEndedArrived arrived: ContinuousClock.Instant, turnEndedMs: Int64, speechStoppedMs: Int64?,
    trailingSilence: Duration = .milliseconds(200)
  ) -> ContinuousClock.Instant {
    guard let stopped = speechStoppedMs, stopped <= turnEndedMs else { return arrived }
    return arrived - .milliseconds(turnEndedMs - stopped) - trailingSilence
  }

  /// Marks `stage` at `time`, unless it was marked already: only the first of each counts. Returns whether it
  /// marked it.
  @discardableResult
  mutating func mark(_ stage: Stage, at time: ContinuousClock.Instant = .now) -> Bool {
    guard marks[stage] == nil else { return false }
    marks[stage] = time - speechEnd
    return true
  }

  /// A tool started: the time any tool runs starts with the first of them.
  mutating func toolStarted(_ id: String, at time: ContinuousClock.Instant = .now) {
    if running.isEmpty { busySince = time }
    running.insert(id)
  }

  /// A tool finished: the running time is counted when the last running one is done.
  mutating func toolFinished(_ id: String, at time: ContinuousClock.Instant = .now) {
    guard running.remove(id) != nil, running.isEmpty, let since = busySince else { return }
    toolTime += time - since
    busySince = nil
    batchEnds.append(time)
  }

  /// The owner's own step is done (plan 26): the next round waited from here, though the time isn't Sosia's tools'.
  mutating func ownerFinished(at time: ContinuousClock.Instant = .now) { batchEnds.append(time) }

  /// The model finished one reply. It was asked when the turn went, or when the last tools before it were done.
  mutating func round(_ round: ModelRound) {
    let began = round.began ?? round.ended
    let asked = batchEnds.last { $0 <= began } ?? marks[.sent].map { speechEnd + $0 }
    func ms(_ time: ContinuousClock.Instant?) -> Int? { time.map { ($0 - speechEnd).wholeMilliseconds } }
    rounds.append(
      Round(
        askedMs: ms(asked), beganMs: ms(round.began), actedMs: ms(round.acted), endedMs: ms(round.ended) ?? 0,
        inputTokens: round.input, cachedTokens: round.cached, outputTokens: round.output, calls: round.calls))
  }

  /// One reply from the model: when it was asked, began, first said or did something, and ended, in milliseconds
  /// from the user's last word, with its tokens and tool calls.
  struct Round: Codable, Equatable, Sendable {
    var askedMs: Int?
    var beganMs: Int?
    var actedMs: Int?
    var endedMs: Int
    var inputTokens: Int?
    var cachedTokens: Int?
    var outputTokens: Int?
    var calls: Int
  }

  /// A turn superseded before any of its audio played cost plan usage for nothing.
  var wasted: Bool { end == .superseded && marks[.firstAudio] == nil }

  /// The JSON line for the timing file: whole milliseconds since speech ended, the tool count and how it ended.
  /// `session` is when Sosia woke, so wasted starts can be counted per session.
  struct Line: Codable, Equatable, Sendable {
    var at: Int
    var session: Int
    var turnEndMs: Int?
    var sentMs: Int?
    var firstTextMs: Int?
    var firstWordMs: Int?
    var firstAudioMs: Int?
    var firstToolMs: Int?
    var firstActionMs: Int?
    var firstWidgetMs: Int?
    var doneMs: Int?
    var tools: Int
    /// How long Sosia's tools ran, owner's waits left out (plan 33).
    var toolMs: Int
    var end: String
    var wasted: Bool
    var pace: String?
    var rounds: [Round]?
    var wordsMs: Int?
    var decisionMs: Int?
    var sureness: Int?
  }

  func line(at date: Date, session: Int) -> Line {
    func ms(_ stage: Stage) -> Int? { marks[stage].map(\.wholeMilliseconds) }
    return Line(
      at: Int(date.timeIntervalSince1970), session: session, turnEndMs: ms(.turnEnd), sentMs: ms(.sent),
      firstTextMs: ms(.firstText), firstWordMs: ms(.firstWord),
      firstAudioMs: ms(.firstAudio), firstToolMs: ms(.firstTool), firstActionMs: ms(.firstAction),
      firstWidgetMs: ms(.firstWidget), doneMs: ms(.done), tools: tools, toolMs: toolTime.wholeMilliseconds,
      end: (end ?? .completed).rawValue,
      wasted: wasted, pace: pace?.rawValue, rounds: rounds.isEmpty ? nil : rounds,
      wordsMs: hearing?.words.map { Int($0.rounded()) }, decisionMs: hearing?.decision.map { Int($0.rounded()) },
      sureness: hearing?.sureness.map { Int(($0 * 100).rounded()) })
  }
}

/// Appends one line per turn to `timings.jsonl` in the log folder, for `scripts/timings.py`. Numbers only.
actor TimingLog {
  private let url: URL
  /// Past this size the file is moved aside to `timings.old.jsonl`, so it can't grow without end.
  private let limit: Int
  private static let log = Logger(subsystem: "app.sosia", category: "timing")

  init(folder: URL, limit: Int = 4_000_000) {
    url = folder.appending(path: "timings.jsonl")
    self.limit = limit
  }

  func write(_ line: TurnTiming.Line) {
    do {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys]
      try append(try encoder.encode(line) + Data("\n".utf8))
    } catch {
      Self.log.error("timing not written: \(String(describing: error), privacy: .public)")
    }
  }

  private func append(_ data: Data) throws {
    let manager = FileManager.default
    try manager.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    if let size = try? manager.attributesOfItem(atPath: url.path)[.size] as? Int, size > limit {
      let old = url.deletingLastPathComponent().appending(path: "timings.old.jsonl")
      try? manager.removeItem(at: old)
      try manager.moveItem(at: url, to: old)
    }
    if !manager.fileExists(atPath: url.path) {
      guard manager.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
        throw CocoaError(.fileWriteNoPermission)
      }
    }
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: data)
  }
}
