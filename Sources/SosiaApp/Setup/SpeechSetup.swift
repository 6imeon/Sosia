import Foundation
import Observation
import Speaker
import SpeechModels

/// Downloads what Sosia needs to hear and to speak, once, when the owner presses Download (plan 78): Parakeet, then the
/// Phonon voice. Stopped half way, it carries on from there.
@Observable final class SpeechSetup {
  enum Stage: Equatable {
    case checking
    /// Something is missing.
    case needed
    case fetching
    case ready
  }

  /// One thing to download, and what to do with it once it is here and checked.
  struct Piece: Sendable {
    let file: PinnedFile
    let isVoice: Bool
    let install: @Sendable (URL) async throws -> Void
  }

  typealias Fetch =
    @Sendable (PinnedFile, _ part: URL, _ progress: @escaping @Sendable (Int) -> Void) async throws -> Void

  private(set) var stage = Stage.checking
  /// Bytes here, and in all, of what was missing.
  private(set) var done = 0
  private(set) var total = 0
  /// Why it stopped, in the owner's words.
  private(set) var problem: String?

  /// Pressed Download, or it is over: kept in the settings.
  @ObservationIgnored var onFetching: (Bool) -> Void = { _ in }
  @ObservationIgnored var onHearing: () -> Void = {}
  @ObservationIgnored var onVoice: () -> Void = {}
  @ObservationIgnored private let missing: @Sendable () async -> [Piece]
  @ObservationIgnored private let fetch: Fetch
  @ObservationIgnored private let room: @Sendable () -> Int?
  @ObservationIgnored private let parts: URL
  @ObservationIgnored private let retryAfter: Duration
  @ObservationIgnored private var pieces: [Piece] = []
  @ObservationIgnored private var work: Task<Void, Never>?

  init(
    missing: @escaping @Sendable () async -> [Piece] = SpeechSetup.missingPieces,
    fetch: @escaping Fetch = { try await PinnedDownload.fetch($0, into: $1, progress: $2) },
    parts: URL = URL.applicationSupportDirectory.appending(path: "Sosia/Downloads", directoryHint: .isDirectory),
    room: @escaping @Sendable () -> Int? = SpeechSetup.freeSpace, retryAfter: Duration = .seconds(2)
  ) {
    (self.missing, self.fetch, self.parts, self.room, self.retryAfter) = (missing, fetch, parts, room, retryAfter)
  }

  /// Looks at what is here. Hashing the files the first time takes about a second, off the main thread.
  func look() async {
    guard stage != .fetching else { return }
    let found = await missing()
    guard stage != .fetching else { return }
    show(found)
  }

  private func show(_ found: [Piece]) {
    pieces = found
    (done, total) = (here(), pieces.reduce(0) { $0 + $1.file.bytes })
    stage = pieces.isEmpty ? .ready : .needed
  }

  func start() {
    guard work == nil else { return }
    problem = nil
    work = Task {
      await look()
      if !pieces.isEmpty { await run() }
      work = nil
    }
  }

  /// Stops, and keeps what came.
  func stop() {
    work?.cancel()
    onFetching(false)
  }

  private func run() async {
    if let room = room(), room < total - done + Self.spare {
      let needs = Int64(total - done + Self.spare).formatted(.byteCount(style: .file))
      problem = "This Mac needs \(needs) free for this."
      return onFetching(false)
    }
    stage = .fetching
    onFetching(true)
    var before = 0
    do {
      let all = pieces
      for (place, piece) in all.enumerated() {
        let part = part(of: piece)
        try await fetchPatiently(piece, into: part, before: before)
        try await piece.install(part)
        try? FileManager.default.removeItem(at: part)
        before += piece.file.bytes
        done = before
        if piece.isVoice { onVoice() } else if all[(place + 1)...].allSatisfy(\.isVoice) { onHearing() }
      }
      stage = .ready
    } catch {
      let stopped = Task.isCancelled
      // The button to carry on comes last: pressed any earlier, it would do nothing.
      let left = await missing()
      if !stopped { problem = Self.words(error) }
      show(left)
    }
    // Quitting ends the process without coming here, so a restart carries on.
    onFetching(false)
  }

  /// A dropped line is tried again a few times, from where it dropped.
  private func fetchPatiently(_ piece: Piece, into part: URL, before: Int) async throws {
    let shown = LatestBytes()
    let showing = Task { [weak self] in
      while !Task.isCancelled {
        if let now = shown.value { self?.done = before + now }
        try? await Task.sleep(for: .milliseconds(200))
      }
    }
    defer { showing.cancel() }
    var tries = 0
    while true {
      let had = PinnedDownload.size(of: part)
      do { return try await fetch(piece.file, part) { shown.set($0) } } catch DownloadProblem.interrupted {
        try Task.checkCancellation()
        // One that moved on isn't stuck.
        tries = PinnedDownload.size(of: part) > had ? 0 : tries + 1
        if tries >= 3 { throw DownloadProblem.interrupted }
        try await Task.sleep(for: retryAfter)
      }
    }
  }

  private func part(of piece: Piece) -> URL { parts.appending(path: "\(piece.file.sha256.prefix(16)).part") }

  private func here() -> Int {
    pieces.reduce(0) { $0 + min($1.file.bytes, PinnedDownload.size(of: part(of: $1))) }
  }

  // MARK: - What this Mac needs

  /// Room for unpacking the voice, and for macOS to go on working.
  static let spare = 700_000_000

  @concurrent static func missingPieces() async -> [Piece] {
    var pieces: [Piece] = []
    if let store = try? ModelStore.standard(), let entries = try? store.toDownload() {
      pieces = entries.compactMap { entry in
        guard let url = entry.url else { return nil }
        return Piece(file: PinnedFile(url: url, bytes: entry.bytes, sha256: entry.sha256), isVoice: false) {
          try store.install($0, as: entry)
        }
      }
    }
    if !PhononVoice.isInstalled(), let url = PhononPackage.url {
      let file = PinnedFile(url: url, bytes: PhononPackage.bytes, sha256: PhononPackage.sha256)
      pieces.append(Piece(file: file, isVoice: true) { try await PhononPackage.install($0) })
    }
    return pieces
  }

  nonisolated static func freeSpace() -> Int? {
    let values = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    return values?.volumeAvailableCapacityForImportantUsage.map(Int.init)
  }

  static func words(_ error: any Error) -> String {
    switch error as? DownloadProblem {
    case .interrupted: "The connection dropped. Press Download to carry on from here."
    case .refused: "The download isn't available right now. Try again later."
    case .wrongFile: "What came wasn't the right file, so Sosia threw it away. Try again."
    case .notSaved, nil: "It couldn't be saved on this Mac. Check there is space, then try again."
    }
  }
}
