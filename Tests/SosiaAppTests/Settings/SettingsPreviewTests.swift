import AppKit
import AudioIO
import Brain
import Foundation
import Overlay
import Safety
import Speaker
import SwiftUI
import Synchronization
import Testing

@testable import SosiaApp

private func previewModel(
  permissions: @escaping (PermissionKind) -> PermissionState = { _ in .granted }, welcomed: Bool = true,
  sample: VoiceSample = VoiceSample(open: { _ in {} })
) -> SettingsModel {
  let defaults = UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)") ?? UserDefaults()
  let store = SettingsStore(defaults: defaults)
  store.settings.welcomed = welcomed
  return SettingsModel(
    store: store, keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
    loginItem: FakeLoginItem(),
    checkPermission: permissions, sample: sample)
}

/// What the preview says (plan 46).
@Suite struct PreviewWordsTests {
  /// "Ask when risky" goes by the owner's words, so the example must hold words that really ask for the step.
  @Test(arguments: ApprovalKind.allCases) func theExampleReallyAsksForItsStep(kind: ApprovalKind) {
    let example = ApprovalExample(kind)
    #expect(Approvals.asked(for: kind, in: example.said))
    // A button the rules always ask about would make "it goes ahead" untrue.
    #expect(!RiskTables.alwaysAsk.contains(example.button.lowercased()))
    #expect(PreviewWords.approval(kind, .whenRisky).title.contains(ApprovalExample(kind).said))
  }

  @Test func theApprovalPreviewFollowsTheKindLastChanged() {
    let model = previewModel()
    model.place = .approvals
    model.approvals[.deleting] = .alwaysAsk
    #expect(model.shownKind == .deleting)
    #expect(PreviewWords(model).title == "It waits for you, every time.")
    model.approvals[.deleting] = .justDoIt
    #expect(PreviewWords(model).title == "It goes ahead without asking.")
  }

  @Test func theWorkingPreviewSaysHowLongItSleepsAndRemembers() {
    #expect(
      PreviewWords.working(.steady, quiet: .thirtySeconds, remember: .hour).detail
        == "Sleeps after 30 seconds of quiet, and remembers for 1\u{a0}hour after it sleeps.")
    #expect(
      PreviewWords.working(.quick, quiet: .never, remember: .off).detail
        == "Stays awake until you stop it, and starts fresh at each wake.")
  }

  /// Plan 57: a kind that sends anything turns on only from its warning.
  @Test func aWidgetThatSendsSaysWhatFirst() {
    let model = previewModel()
    model.place = .widgets
    #expect(PreviewWords(model) == PreviewWords("Weather: off", "Nothing is sent until you turn it on."))
    model.switchWidget(.weather, on: true)
    #expect(!model.widgets.isOn(.weather) && model.askingWidget == .weather)
    model.allowWidget(.weather)
    #expect(model.widgets.isOn(.weather) && model.askingWidget == nil)
    #expect(PreviewWords(model).detail == "Sent: the place you ask about, such as London.")
    model.switchWidget(.weather, on: false)
    #expect(model.widgets.off == [.weather])
    model.switchWidget(.money, on: true)
    model.keepWidgetOff(.money)
    #expect(model.widgets.off == [.weather, .money] && model.askingWidget == nil)
    model.switchWidget(.time, on: false)
    #expect(PreviewWords(model) == PreviewWords("World time: off", "Sosia answers in words instead."))
    model.switchWidget(.money, on: true)
    model.place = .look
    #expect(model.askingWidget == nil)
  }

  @Test func theGuidesAreCounted() {
    #expect(PreviewWords.guides(0).title == "No guides yet.")
    #expect(PreviewWords.guides(1).title == "Sosia has learnt one app.")
    #expect(PreviewWords.guides(3).title == "Sosia has learnt three apps.")
  }

  @Test func aMissingPermissionIsNamedAndOneNeverAskedForIsNot() {
    let model = previewModel(permissions: { kind in
      switch kind {
      case .microphone: .notDetermined
      case .screenRecording: .notGranted
      default: .granted
      }
    })
    model.place = .mac
    #expect(model.missingPermissions == [.screenRecording])
    #expect(PreviewWords(model).detail == "Screen Recording isn't allowed.")
  }

  @Test func theFirstLaunchOpensWithHowToWakeAndStop() {
    let model = previewModel(welcomed: false)
    #expect(model.place == .mac)
    let words = PreviewWords(model)
    #expect(words.title.contains("⌃Space"))
    #expect(words.detail.contains("Esc twice"))
    #expect(previewModel().place == .voice)
  }

  @Test func theVoiceLineUsesTheSavedNameNotAHalfTypedOne() {
    let model = previewModel()
    model.nameField = "Ada"
    #expect(PreviewWords(model).title.contains("I'm Ada."))
    model.nameField = ""
    #expect(model.nameProblem != nil)
    #expect(PreviewWords(model).title.contains("I'm Ada."))
  }

  @Test func everyTabHasWords() {
    let model = previewModel()
    for place in SettingsPlace.allCases {
      model.place = place
      #expect(!PreviewWords(model).title.isEmpty)
    }
  }
}

/// A voice that says a short tone, fails, or never stops.
private struct SampleTone: TextToSpeech {
  enum Way { case speaks, fails, endless }
  struct Failed: Error {}
  let name = "tone"
  var way = Way.speaks

  func speak(_ text: String) -> AsyncThrowingStream<[UInt8], any Error> {
    let piece = PCM16.bytes([Float](repeating: 0.2, count: 2_400))
    let (stream, continuation) = AsyncThrowingStream.makeStream(of: [UInt8].self, throwing: (any Error).self)
    let way = way
    let task = Task {
      if way == .fails { return continuation.finish(throwing: Failed()) }
      repeat {
        continuation.yield(piece)
        try? await Task.sleep(for: .milliseconds(5))
      } while way == .endless && !Task.isCancelled
      continuation.finish()
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }
}

/// Plays voices in Settings without choosing them (plan 46). No sound: the playback is rendered away.
@Suite(.timeLimit(.minutes(1))) struct VoiceSampleTests {
  /// Reads the playback away faster than it would play.
  private nonisolated static let silent: VoiceSample.Open = { playback in
    let drain = Task.detached {
      var buffer = [Float](repeating: 0, count: 2_400)
      while !Task.isCancelled {
        buffer.withUnsafeMutableBufferPointer { playback.render(into: $0) }
        try? await Task.sleep(for: .milliseconds(1))
      }
    }
    return { drain.cancel() }
  }

  private final class Hushes { var all: [Bool] = [] }

  private func sample(
    _ way: SampleTone.Way = .speaks, open: @escaping VoiceSample.Open = silent, hushes: Hushes = Hushes(),
    make: ((VoiceChoice) -> any TextToSpeech)? = nil
  ) -> VoiceSample {
    VoiceSample(
      make: make ?? { _ in SampleTone(way: way) }, open: open, hush: { hushes.all.append($0) },
      quietAfter: .milliseconds(20))
  }

  private func wait(_ condition: () -> Bool) async {
    while !condition() { try? await Task.sleep(for: .milliseconds(5)) }
  }

  @Test func itPlaysWithTheListenerHushedThenGivesItBack() async {
    let hushes = Hushes()
    let sample = sample(hushes: hushes)
    sample.play(.maeve, name: "Sosia")
    #expect(sample.playing == .maeve)
    #expect(hushes.all == [true])
    await wait { sample.playing == nil }
    #expect(sample.problem == nil)
    await wait { hushes.all.count == 2 }
    #expect(hushes.all == [true, false])
  }

  @Test func playingDoesNotChooseTheVoice() async {
    let sample = sample()
    let model = previewModel(sample: sample)
    sample.play(.apple, name: "Sosia")
    #expect(model.voice == .deepCalmMan)
    #expect(PreviewWords(model).detail == "Apple")
    await wait { sample.playing == nil }
  }

  @Test func stopIsAtOnceAndTheListenerComesBack() async {
    let hushes = Hushes()
    let sample = sample(.endless, hushes: hushes)
    sample.play(.maeve, name: "Sosia")
    await wait { sample.speaking }
    sample.stop()
    #expect(sample.playing == nil)
    #expect(!sample.speaking)
    await wait { hushes.all.count == 2 }
    #expect(sample.problem == nil)
  }

  @Test func aSecondVoiceTakesOverWithoutALetUpInTheHush() async {
    let hushes = Hushes()
    let sample = sample(.endless, hushes: hushes)
    sample.play(.maeve, name: "Sosia")
    await wait { sample.speaking }
    sample.toggle(.apple, name: "Sosia")
    #expect(sample.playing == .apple)
    try? await Task.sleep(for: .milliseconds(60))
    #expect(!hushes.all.contains(false))
    #expect(sample.playing == .apple)
    sample.toggle(.apple, name: "Sosia")
    #expect(sample.playing == nil)
  }

  @Test func anotherTabStopsIt() async {
    let sample = sample(.endless)
    let model = previewModel(sample: sample)
    sample.play(.maeve, name: "Sosia")
    model.place = .look
    #expect(sample.playing == nil)
  }

  @Test func aFailedVoiceOrNoSpeakersIsSaid() async {
    let voice = sample(.fails)
    voice.play(.maeve, name: "Sosia")
    await wait { voice.playing == nil }
    #expect(voice.problem == .failed(.maeve))
    let speakers = sample(open: { _ in throw AudioFailure.badFormat })
    speakers.play(.maeve, name: "Sosia")
    await wait { speakers.playing == nil }
    #expect(speakers.problem == .failed(.maeve))
  }

  @Test func applesVoiceStandingInIsSaid() async {
    let sample = sample(make: { _ in FallbackVoice(primary: SampleTone(way: .fails), fallback: SampleTone()) })
    let model = previewModel(sample: sample)
    sample.play(.maeve, name: "Sosia")
    await wait { sample.playing == nil }
    #expect(sample.problem == .stoodIn(.maeve))
    #expect(PreviewWords(model).detail.contains("that was Apple's voice"))
    // It is about that sample only.
    model.voice = .apple
    #expect(sample.problem == nil)
  }

  @Test func choosingAVoiceUsesItAtOnce() {
    let store = SettingsStore(
      defaults: UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)") ?? UserDefaults())
    var used: [VoiceChoice] = []
    let model = SettingsModel(
      store: store, keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), voice: { used.append($0) }, sample: sample())
    model.voice = .maeve
    model.voice = .maeve
    #expect(used == [.maeve])
    #expect(store.settings.voiceChoice == .maeve)
  }

  @Test func theStandInIsSaidAsItSpeaks() async {
    let sample = sample(make: { _ in
      FallbackVoice(primary: SampleTone(way: .fails), fallback: SampleTone(way: .endless))
    })
    let model = previewModel(sample: sample)
    sample.play(.maeve, name: "Sosia")
    await wait { sample.speaking }
    #expect(PreviewWords(model).detail.contains("that is Apple's voice"))
    sample.stop()
  }

  @Test func speakersThatGoAwayEndIt() async {
    let hushes = Hushes()
    // Nothing ever reads the playback.
    let sample = sample(open: { _ in {} }, hushes: hushes)
    sample.play(.maeve, name: "Sosia")
    await wait { sample.playing == nil }
    #expect(sample.problem == .failed(.maeve))
    await wait { hushes.all.count == 2 }
  }

  @Test func whileSosiaSpeaksNothingPlays() {
    let hushes = Hushes()
    let sample = VoiceSample(
      make: { _ in SampleTone() }, open: Self.silent, hush: { hushes.all.append($0) }, mayPlay: { false })
    sample.play(.maeve, name: "Sosia")
    #expect(sample.playing == nil)
    #expect(sample.problem == .busy)
    #expect(hushes.all.isEmpty)
  }

  /// Loads each model, which slows the timing tests beside it, so only when live tests are on.
  @Test(
    .enabled(if: ProcessInfo.processInfo.environment["SOSIA_LIVE"] == "1" && PhononVoice.isInstalled()),
    arguments: [VoiceChoice.deepCalmMan, .lowCalmWoman, .maeve])
  func theRealVoicesPlay(choice: VoiceChoice) async {
    let sample = VoiceSample(open: Self.silent, quietAfter: .zero)
    sample.play(choice, name: "Sosia")
    await wait { sample.playing == nil }
    #expect(sample.problem == nil)
  }
}

@Suite struct ListenerMutedTests {
  @Test func theListenerHearsOnlyWhenItShould() {
    func muted(_ muted: Bool, _ hushed: Bool, _ awake: Bool, _ byName: Bool) -> Bool {
      Talk.listenerMuted(muted: muted, hushed: hushed, awake: awake, byName: byName)
    }
    // Awake: the owner's Mute, and a sample whatever Mute says.
    #expect(!muted(false, false, true, false))
    #expect(muted(true, false, true, false))
    #expect(muted(false, true, true, true))
    // Asleep: only for the name.
    #expect(muted(false, false, false, false))
    #expect(!muted(false, false, false, true))
    #expect(muted(false, true, false, true))
  }
}

/// The window itself, off screen.
@Suite(.serialized) struct SettingsWindowTests {
  @Test func itFitsTheScreen() {
    #expect(
      WindowSize.fitting(CGSize(width: 1_800, height: 1_100), least: SettingsView.least, ideal: SettingsView.ideal)
        == SettingsView.ideal)
    let small = WindowSize.fitting(
      CGSize(width: 1_024, height: 640), least: SettingsView.least, ideal: SettingsView.ideal)
    #expect(small.width <= 1_024 && small.height <= 640)
  }

  /// The tabs run under the hidden title bar: a click must reach them, not drag the window.
  /// It opens a window, which holds the main thread long enough to fail the timing tests beside it, so it runs only
  /// when UI tests are on.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_UI_TESTS"] == "1"))
  func aClickReachesATabRightToTheTop() async throws {
    let model = previewModel()
    let window = SettingsWindow.window(SettingsView(model: model, art: Overlay().orbArt))
    window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
    window.orderBack(nil)
    defer { window.close() }
    window.contentView?.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(100))
    let size = try #require(window.contentView?.bounds.size)
    // The tabs share the width right of the preview.
    let tab = (size.width - 392 - 28) / CGFloat(SettingsPlace.allCases.count)
    for (index, place) in SettingsPlace.allCases.enumerated().reversed() {
      for depth in [14.0, 40] {
        model.place = place == .voice ? .look : .voice
        let point = NSPoint(x: 392 + 14 + tab * (CGFloat(index) + 0.5), y: size.height - depth)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = try #require(
            NSEvent.mouseEvent(
              with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
          window.sendEvent(event)
        }
        try await Task.sleep(for: .milliseconds(30))
        #expect(model.place == place, "\(place.title) at \(depth)")
      }
    }
  }
}
