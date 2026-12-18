import AppKit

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

  /// Whether Sosia may send a music app Apple Events, from `AEDeterminePermissionToAutomateTarget`.
  enum Consent: Equatable {
    case granted
    case denied
    /// The user hasn't been asked yet.
    case unasked
    /// The app isn't running, so macOS can't say yet.
    case unknown
  }

  static func consent(_ status: OSStatus) -> Consent {
    switch status {
    case noErr: .granted
    case OSStatus(errAEEventNotPermitted): .denied
    case OSStatus(errAEEventWouldRequireUserConsent): .unasked
    default: .unknown
    }
  }

  /// Asks macOS whether Sosia may control `app`; with `ask`, shows the "Sosia wants to control …" prompt if the
  /// user hasn't answered it yet, and waits for the answer.
  static func permission(for app: MediaApp, ask: Bool) -> OSStatus {
    let target = NSAppleEventDescriptor(bundleIdentifier: app.bundleID)
    guard let address = target.aeDesc else { return OSStatus(procNotFound) }
    return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, ask)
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
  public func media(_ request: MediaRequest) async throws(HandsError) -> StepResult {
    try await run { check in
      let start = ContinuousClock.now
      var request = request
      if request.action != .play, !request.app.isRunning {
        return StepResult(via: .script, changed: nil, elapsed: .now - start, said: "\(request.app.name) isn't open")
      }
      try Self.mayControl(request.app)
      if let other = request.orPlaying, other.isRunning {
        // Both are open and none was named: act on the one that is playing.
        try Self.mayControl(other)
        let here = try await Self.osascript(MediaControl.script(for: MediaRequest(.status, in: request.app)), check)
        if !here.hasPrefix("playing") {
          let there = try await Self.osascript(MediaControl.script(for: MediaRequest(.status, in: other)), check)
          if there.hasPrefix("playing") { request.app = other }
        }
      }
      if request.action != .status {
        _ = try await Self.osascript(MediaControl.script(for: request), check)
        try await Task.sleep(for: MediaControl.settle)
        try check()
      }
      let state = try await Self.osascript(MediaControl.script(for: MediaRequest(.status, in: request.app)), check)
      return StepResult(
        via: .script, changed: nil, elapsed: .now - start, said: "\(request.app.name) " + MediaControl.describe(state))
    }
  }

  /// Throws unless Sosia may control `app`. The first time, macOS's prompt is shown apart from the step: the user's
  /// click on it would otherwise count as taking over and end the step, taking the prompt with it.
  private static func mayControl(_ app: MediaApp) throws {
    switch MediaControl.consent(MediaControl.permission(for: app, ask: false)) {
    case .granted, .unknown: return
    case .denied: throw MediaControl.failure("-1743", app: app)
    case .unasked:
      DispatchQueue.global(qos: .userInitiated).async { _ = MediaControl.permission(for: app, ask: true) }
      throw HandsError.failed(
        "macOS is asking the user to let Sosia control \(app.name); ask them to allow it, then try again")
    }
  }

  /// Runs `osascript` and returns what it printed. Stop, or the user's own input, ends it at once.
  private static func osascript(_ script: MediaControl.Script, _ check: HaltCheck) async throws -> String {
    let app = script.app
    let script = ScriptRun(script)
    try script.launch()
    let deadline = ContinuousClock.now + MediaControl.timeLimit
    while script.isRunning {
      do {
        try check()
      } catch {
        script.stop()
        throw error
      }
      if ContinuousClock.now > deadline {
        script.stop()
        throw HandsError.failed(
          "\(app.name) didn't answer in time; if macOS asked for permission, the user needs to answer it")
      }
      try? await Task.sleep(for: .milliseconds(100))
    }
    let result = script.result()
    guard result.status == 0 else { throw MediaControl.failure(result.error, app: app) }
    return result.output
  }
}

/// One `osascript` run. It stays inside the function that runs it.
private final class ScriptRun {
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
