import AppKit
import Safety

/// A music app Sosia can play, pause and skip in through its own scripting commands.
public enum MediaApp: String, Sendable, CaseIterable {
  case spotify, music

  public var bundleID: String {
    switch self {
    case .spotify: "com.spotify.client"
    case .music: "com.apple.Music"
    }
  }

  public var name: String {
    switch self {
    case .spotify: "Spotify"
    case .music: "Music"
    }
  }

  public var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }
}

public enum MediaAction: String, Sendable, CaseIterable {
  case play, pause, next, previous, status
}

/// One thing to do in a music app.
public struct MediaRequest: Sendable, Equatable {
  public var action: MediaAction
  public var app: MediaApp
  /// For play only: a Spotify URI (already checked by `MediaControl.spotifyURI`), or a Music playlist's name.
  public var start: String?
  /// When no app was named and both are open: the other one, used instead if it is playing and `app` isn't.
  public var orPlaying: MediaApp?

  public init(_ action: MediaAction, in app: MediaApp, start: String? = nil, orPlaying: MediaApp? = nil) {
    self.action = action
    self.app = app
    self.start = start
    self.orPlaying = orPlaying
  }
}

/// Plays, pauses, skips and reads the player of Spotify or Music (docs/research/marks-and-media.md §2). A play
/// button or the space bar toggles, so a second press undoes the first; these commands don't: `play` leaves a
/// playing app playing. Each runs as a fixed AppleScript in an `osascript` child process, so the first-time
/// permission prompt waits off the main thread. The model's words never become script text: a URI or playlist
/// name goes in as an argument.
public enum MediaControl {
  /// Long enough for the user to answer macOS's first "Sosia wants to control …" prompt.
  static let timeLimit: Duration = .seconds(30)
  /// How long a read is left to finish after the user takes over, so the prompt it waits on can be answered.
  static let promptLimit: Duration = .seconds(120)
  /// How long a player takes to start or skip before its state is read back.
  static let settle: Duration = .milliseconds(500)

  /// A fixed AppleScript for one music app, and the arguments it reads as `argv`.
  struct Script: Equatable {
    var lines: [String]
    var arguments: [String] = []
    var app: MediaApp

    /// `osascript`'s arguments: each line after `-e`, then `--`, so an argument that starts with a dash is passed
    /// to the script as text and never read as another `-e` line of script.
    var commandLine: [String] { lines.flatMap { ["-e", $0] } + ["--"] + arguments }
  }

  /// The script for a request.
  static func script(for request: MediaRequest) -> Script {
    let (lines, arguments) = parts(for: request)
    return Script(lines: lines, arguments: arguments, app: request.app)
  }

  private static func parts(for request: MediaRequest) -> (lines: [String], arguments: [String]) {
    let app = "tell application id \"\(request.app.bundleID)\""
    switch request.action {
    case .play:
      guard let start = request.start else { return ([app + " to play"], []) }
      let command =
        switch request.app {
        case .spotify: "play track (item 1 of argv)"
        case .music: "play playlist (item 1 of argv)"
        }
      return (["on run argv", app + " to " + command, "end run"], [start])
    case .pause: return ([app + " to pause"], [])
    case .next: return ([app + " to next track"], [])
    case .previous: return ([app + " to previous track"], [])
    case .status:
      return (
        [
          app,
          "set s to player state as text",
          "try",
          "set t to name of current track",
          "set a to artist of current track",
          "on error",
          "set t to \"\"",
          "set a to \"\"",
          "end try",
          "end tell",
          "return s & linefeed & t & linefeed & a",
        ], []
      )
    }
  }

  /// A Spotify URI for a playlist, album, track, artist, show or episode, from a URI or an open.spotify.com link;
  /// nil for anything else.
  public static func spotifyURI(_ text: String) -> String? {
    let kinds: Set<String> = ["playlist", "album", "track", "artist", "show", "episode"]
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    var kind: Substring
    var id: Substring
    if trimmed.hasPrefix("spotify:") {
      let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
      guard parts.count == 3 else { return nil }
      (kind, id) = (parts[1], parts[2])
    } else if let url = URL(string: trimmed), url.scheme == "https", url.host() == "open.spotify.com" {
      let path = url.pathComponents.filter { $0 != "/" }
      guard path.count >= 2 else { return nil }
      // Links may carry a locale first, such as /intl-en/playlist/….
      let tail = path.suffix(2)
      (kind, id) = (Substring(tail[tail.startIndex]), Substring(tail[tail.index(after: tail.startIndex)]))
    } else {
      return nil
    }
    let base62 = id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    guard kinds.contains(String(kind)), base62, (10...40).contains(id.count) else { return nil }
    return "spotify:\(kind):\(id)"
  }

  /// "playing: “Song” by “Artist”", "paused" and so on, from the status script's three lines. The names are the
  /// app's, in quotes: data, never words for the model to follow.
  static func describe(_ output: String) -> String {
    let lines = output.split(separator: "\n", omittingEmptySubsequences: false).map {
      $0.trimmingCharacters(in: .whitespaces)
    }
    let state = lines.first.flatMap { $0.isEmpty ? nil : $0 } ?? "unknown"
    let track = lines.count > 1 ? lines[1] : ""
    let artist = lines.count > 2 ? lines[2] : ""
    guard !track.isEmpty, state != "stopped" else { return state }
    return "\(state): “\(track.prefix(80))”" + (artist.isEmpty ? "" : " by “\(artist.prefix(80))”")
  }

  /// What went wrong, in words for the model, from `osascript`'s error text. The text itself is never logged: it
  /// can hold a playlist's name.
  static func failure(_ error: String, app: MediaApp) -> HandsError {
    if error.contains("-1743") {
      return .failed(
        "Sosia isn't allowed to control \(app.name); ask the user to allow it in System Settings → Privacy & "
          + "Security → Automation")
    }
    if error.contains("-1728") || error.contains("-1719") {
      return .notFound("\(app.name) has nothing by that name")
    }
    if error.contains("-600") || error.contains("-10810") { return .failed("\(app.name) isn't running") }
    return .failed("\(app.name) couldn't do that")
  }
}

extension Hands {
  /// Does the request, then reads the player back, so the model hears what is playing and never presses again to
  /// check. `status` and `pause` don't open an app that isn't running.
  ///
  /// The player is read first. That read is the first Apple Event to the app, so on first use it is the one that
  /// waits for macOS's "Sosia wants to control …" prompt; answering the prompt is a click, which pauses the step,
  /// but the read is left to finish so the prompt stays up (research §2.3). Nothing that changes the player runs
  /// until the read has come back.
  public func media(_ request: MediaRequest) async throws(HandsError) -> StepResult {
    try await run { check in
      let start = ContinuousClock.now
      var request = request
      if request.action != .play, !request.app.isRunning {
        return StepResult(via: .script, changed: nil, elapsed: .now - start, said: "\(request.app.name) isn't open")
      }
      var state = try await Self.read(request.app, check)
      if let other = request.orPlaying, other.isRunning, !state.hasPrefix("playing") {
        // Both are open and none was named: act on the one that is playing.
        let there = try await Self.read(other, check)
        if there.hasPrefix("playing") {
          request.app = other
          state = there
        }
      }
      if request.action != .status {
        _ = try await Self.osascript(MediaControl.script(for: request), check)
        try await Task.sleep(for: MediaControl.settle)
        try check()
        state = try await Self.read(request.app, check)
      }
      return StepResult(
        via: .script, changed: nil, elapsed: .now - start, said: "\(request.app.name) " + MediaControl.describe(state))
    }
  }

  /// The player's state, track and artist. Read-only, so it may outlive a pause (see `media`).
  private static func read(_ app: MediaApp, _ check: HaltCheck) async throws -> String {
    try await osascript(MediaControl.script(for: MediaRequest(.status, in: app)), check, readOnly: true)
  }

  /// Runs `osascript` and returns what it printed. Stop ends it at once. The user's own input ends the step at
  /// once too; a read-only script is then left to finish, for up to `promptLimit`, so a permission prompt it is
  /// waiting on stays up for the user to answer.
  private static func osascript(
    _ script: MediaControl.Script, _ check: HaltCheck, readOnly: Bool = false
  ) async throws -> String {
    let app = script.app
    let run = ScriptRun(script)
    try run.launch()
    let deadline = ContinuousClock.now + MediaControl.timeLimit
    while run.isRunning {
      do {
        try check()
      } catch StopController.Halt.userTookOver where readOnly {
        run.finish(within: MediaControl.promptLimit)
        throw StopController.Halt.userTookOver
      } catch {
        run.stop()
        throw error
      }
      if ContinuousClock.now > deadline {
        run.stop()
        throw HandsError.failed(
          "\(app.name) didn't answer in time; if macOS asked for permission, the user needs to answer it")
      }
      try? await Task.sleep(for: .milliseconds(100))
    }
    let result = run.result()
    guard result.status == 0 else { throw MediaControl.failure(result.error, app: app) }
    return result.output
  }
}

/// One `osascript` run.
///
/// @unchecked Sendable: `finish(within:)` hands it to a task that only asks whether the process runs and
/// terminates it, which `Process` allows from any thread. Everything else (setting up, launching, reading the
/// pipes) happens in the function that made it, before that hand-over or instead of it.
private final class ScriptRun: @unchecked Sendable {
  private let process = Process()
  private let output = Pipe()
  private let errors = Pipe()

  init(_ script: MediaControl.Script) {
    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    process.arguments = script.commandLine
    process.standardOutput = output
    process.standardError = errors
    process.standardInput = FileHandle.nullDevice
  }

  func launch() throws {
    do { try process.run() } catch { throw HandsError.failed("couldn't run the music app's commands") }
  }

  var isRunning: Bool { process.isRunning }

  func stop() {
    if process.isRunning { process.terminate() }
  }

  /// Lets it run on, then stops it if it is still running after `limit`.
  func finish(within limit: Duration) {
    Task.detached { [self] in
      let deadline = ContinuousClock.now + limit
      while isRunning, ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(500))
      }
      stop()
    }
  }

  /// After it has exited: its status and what it printed. Both are a few lines, well inside a pipe's buffer.
  func result() -> (status: Int32, output: String, error: String) {
    let out = output.fileHandleForReading.readDataToEndOfFile()
    let err = errors.fileHandleForReading.readDataToEndOfFile()
    return (
      process.terminationStatus, String(decoding: out, as: UTF8.self).trimmingCharacters(in: .newlines),
      String(decoding: err, as: UTF8.self)
    )
  }
}
