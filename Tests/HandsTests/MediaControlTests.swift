import CoreServices
import Testing

@testable import Hands

/// Music commands that never toggle (plan 14).
@Suite struct MediaControlTests {
  @Test func spotifyLinksBecomeURIs() {
    let id = "37i9dQZF1DXcBWIGoYBM5M"
    #expect(MediaControl.spotifyURI("spotify:playlist:\(id)") == "spotify:playlist:\(id)")
    #expect(MediaControl.spotifyURI("https://open.spotify.com/playlist/\(id)?si=abc") == "spotify:playlist:\(id)")
    #expect(MediaControl.spotifyURI(" https://open.spotify.com/intl-en/album/\(id) ") == "spotify:album:\(id)")
  }

  @Test func anythingElseIsRefused() {
    let id = "37i9dQZF1DXcBWIGoYBM5M"
    #expect(MediaControl.spotifyURI("spotify:user:\(id)") == nil)
    #expect(MediaControl.spotifyURI("spotify:playlist:\(id)\" to quit") == nil)
    #expect(MediaControl.spotifyURI("spotify:playlist:short") == nil)
    #expect(MediaControl.spotifyURI("spotify:playlist:\(id):extra") == nil)
    #expect(MediaControl.spotifyURI("http://open.spotify.com/playlist/\(id)") == nil)
    #expect(MediaControl.spotifyURI("https://evil.example/playlist/\(id)") == nil)
    #expect(MediaControl.spotifyURI("My running mix") == nil)
  }

  @Test func whatToPlayIsAnArgumentNeverScript() {
    let spotify = MediaControl.script(for: MediaRequest(.play, in: .spotify, start: "spotify:playlist:abc"))
    #expect(spotify.arguments == ["spotify:playlist:abc"])
    #expect(!spotify.lines.joined().contains("spotify:playlist:abc"))
    #expect(spotify.lines.contains("tell application id \"com.spotify.client\" to play track (item 1 of argv)"))

    let music = MediaControl.script(for: MediaRequest(.play, in: .music, start: "\" & (do shell script \"ls\") & \""))
    #expect(music.arguments.count == 1)
    #expect(!music.lines.joined().contains("shell"))
    #expect(music.lines.contains("tell application id \"com.apple.Music\" to play playlist (item 1 of argv)"))
  }

  @Test func anArgumentStartingWithADashIsNeverReadAsScript() {
    let sneaky = "-eproperty p : (do shell script \"ls\")"
    let script = MediaControl.script(for: MediaRequest(.play, in: .music, start: sneaky))
    let line = script.commandLine
    #expect(line.last == sneaky)
    // Everything after -- is argv.
    #expect(line[line.count - 2] == "--")
    #expect(line.filter { $0 == "-e" }.count == script.lines.count)
  }

  @Test func consentIsReadFromMacOSsAnswer() {
    #expect(MediaControl.consent(noErr) == .granted)
    #expect(MediaControl.consent(OSStatus(errAEEventNotPermitted)) == .denied)
    #expect(MediaControl.consent(OSStatus(errAEEventWouldRequireUserConsent)) == .unasked)
    #expect(MediaControl.consent(OSStatus(procNotFound)) == .unknown)
  }

  @Test func aStepThatFoundSomethingOutSaysIt() {
    let result = StepResult(via: .script, changed: nil, elapsed: .milliseconds(5), said: "Spotify playing: “Song”")
    #expect(result.words == "ok: Spotify playing: “Song”")
  }

  @Test func playPauseAndSkipNeverToggle() {
    for (action, command) in [
      (MediaAction.play, "play"), (.pause, "pause"), (.next, "next track"), (.previous, "previous track"),
    ] {
      let script = MediaControl.script(for: MediaRequest(action, in: .spotify))
      #expect(script.lines == ["tell application id \"com.spotify.client\" to \(command)"])
      #expect(script.arguments.isEmpty)
      #expect(!script.lines.joined().contains("playpause"))
    }
  }

  @Test func thePlayerIsDescribedPlainly() {
    #expect(MediaControl.describe("playing\nSong\nArtist") == "playing: “Song” by “Artist”")
    #expect(MediaControl.describe("paused\nSong\n") == "paused: “Song”")
    #expect(MediaControl.describe("stopped\n\n") == "stopped")
    #expect(MediaControl.describe("") == "unknown")
  }

  @Test func errorsSayWhatToDo() {
    #expect(MediaControl.failure("execution error: Not authorised (-1743)", app: .spotify).words.contains("Automation"))
    #expect(
      MediaControl.failure("Can’t get playlist \"x\". (-1728)", app: .music).words.contains("nothing by that name"))
    #expect(MediaControl.failure("Application isn’t running. (-600)", app: .music).words.contains("isn't running"))
    #expect(MediaControl.failure("something else", app: .music).words == "failed: Music couldn't do that")
  }
}
