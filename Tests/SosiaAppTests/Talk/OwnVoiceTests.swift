import Foundation
import Listener
import SpeechModels
import Synchronization
import Testing

@testable import SosiaApp

nonisolated private func voice(_ parts: [Float]) -> VoicePrint {
  VoicePrint(parts + [Float](repeating: 0, count: VoicePrint.size - parts.count))!
}

/// Gives the voices of a script, then the last again.
nonisolated private final class ScriptedPrinter: VoicePrinter {
  private var voices: [VoicePrint]
  init(_ voices: [VoicePrint]) { self.voices = voices }
  func print(_ audio: UnsafeBufferPointer<Float>) throws -> VoicePrint {
    voices.count > 1 ? voices.removeFirst() : voices[0]
  }
}

/// Anything that isn't silence is speech.
nonisolated private final class AnySound: VoiceDetector {
  func confidence(_ window: UnsafeBufferPointer<Float>) throws -> Float { window.contains { $0 != 0 } ? 1 : 0 }
  func reset() {}
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OwnVoiceTests {
  /// Half a second of somebody talking.
  nonisolated private static let speech = (0..<8_000).map { 0.1 * Float(sin(Double($0) * 0.1)) }

  private final class Rig {
    let file = VoiceFile(url: FileManager.default.temporaryDirectory.appending(path: "voice-\(UUID().uuidString).json"))
    var used: [VoicePrint?] = []
    var saved: [Bool] = []
    var recording = false

    func make(
      isOn: Bool = true, hears: [Float]? = OwnVoiceTests.speech, voices: [VoicePrint] = [voice([1])]
    ) -> OwnVoice {
      OwnVoice(
        isOn: isOn, file: file, save: { self.saved.append($0) }, use: { self.used.append($0) },
        record: { take in
          guard let hears else { return false }
          self.recording = true
          for _ in 0..<200 { take(hears) }
          return true
        }, stopRecording: { self.recording = false }, detector: { AnySound() }, printer: { ScriptedPrinter(voices) })
    }

    func done(_ own: OwnVoice) async {
      while own.isReading { try? await Task.sleep(for: .milliseconds(5)) }
    }
  }

  @Test func aReadingIsKeptAsNumbersAndUsedAtOnce() async throws {
    let rig = Rig()
    defer { try? rig.file.delete() }
    let own = rig.make()
    #expect(own.voice == nil)
    own.read()
    #expect(own.isReading)
    await rig.done(own)
    #expect(own.problem == nil)
    #expect(own.readings.count == 1)
    #expect(rig.used.count == 1 && rig.used[0]?.likeness(voice([1])) ?? 0 > 0.99)
    #expect(!rig.recording)
    // For the owner's account alone, and with nothing in it but the day and the numbers.
    let attributes = try FileManager.default.attributesOfItem(atPath: rig.file.url.path)
    #expect(attributes[.posixPermissions] as? Int == 0o600)
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: rig.file.url)) as? [[String: Any]]
    #expect(json?.first?.keys.sorted() == ["day", "voice"])
    #expect((json?.first?["voice"] as? [Any])?.count == 256)
    // The next launch knows it.
    #expect(rig.make().voice != nil)
  }

  @Test func offNothingIsUsedAndTheReadingsStay() async {
    let rig = Rig()
    defer { try? rig.file.delete() }
    let own = rig.make()
    own.read()
    await rig.done(own)
    own.turn(false)
    #expect(own.voice == nil)
    #expect(own.readings.count == 1)
    #expect(rig.saved == [false])
    #expect(rig.used.last == .some(nil))
  }

  @Test func forgettingDeletesTheFileAndHearsEveryone() async {
    let rig = Rig()
    let own = rig.make()
    own.read()
    await rig.done(own)
    own.forget()
    #expect(own.readings.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: rig.file.url.path))
    #expect(rig.used.last == .some(nil))
  }

  @Test func whatWentWrongIsSaidAndNothingIsKept() async {
    let rig = Rig()
    defer { try? rig.file.delete() }
    let deaf = rig.make(hears: nil)
    deaf.read()
    await rig.done(deaf)
    #expect(deaf.problem == .microphone)
    let quiet = rig.make(hears: [Float](repeating: 0, count: 8_000))
    quiet.read()
    await rig.done(quiet)
    #expect(quiet.problem == .tooQuiet)
    let two = rig.make(voices: [voice([1]), voice([1]), voice([0, 1])])
    two.read()
    await rig.done(two)
    #expect(two.problem == .severalVoices)
    #expect(rig.make().readings.isEmpty)
  }

  @Test func anotherPersonCantBeAddedToTheOwnersVoice() async {
    let rig = Rig()
    defer { try? rig.file.delete() }
    let own = rig.make()
    own.read()
    await rig.done(own)
    let guest = rig.make(voices: [voice([0, 1])])
    guest.read()
    await rig.done(guest)
    #expect(guest.problem == .someoneElse)
    #expect(guest.readings.count == 1)
  }

  @Test func cancellingTurnsTheMicrophoneOffAndKeepsNothing() async {
    let rig = Rig()
    // It never hears enough.
    let own = rig.make(hears: [])
    own.read()
    try? await Task.sleep(for: .milliseconds(20))
    own.cancel()
    #expect(!own.isReading)
    try? await Task.sleep(for: .milliseconds(50))
    #expect(!rig.recording)
    #expect(own.readings.isEmpty)
    #expect(own.problem == nil)
  }

  @Test func aSecondDayIsAskedForOnceTheFirstIsPast() throws {
    let rig = Rig()
    defer { try? rig.file.delete() }
    try rig.file.save([.init(day: .now, voice: voice([1]))])
    #expect(!rig.make().wantsAnother)
    let before = VoiceFile.Reading(day: .now - 2 * 86_400, voice: voice([1]))
    try rig.file.save([before])
    #expect(rig.make().wantsAnother)
    // Twice on one day is still one day.
    try rig.file.save([before, before])
    #expect(rig.make().wantsAnother)
    try rig.file.save([before, .init(day: .now - 86_400, voice: voice([1]))])
    #expect(!rig.make().wantsAnother)
  }

  @Test func aFileThatCantBeReadIsSaid() throws {
    let rig = Rig()
    defer { try? rig.file.delete() }
    try Data("not a voice".utf8).write(to: rig.file.url)
    let own = rig.make()
    #expect(own.problem == .lost)
    #expect(own.voice == nil)
  }

  @Test func theSwitchIsOffAtFirstAndSaved() throws {
    let defaults = try #require(UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)"))
    let store = SettingsStore(defaults: defaults)
    #expect(!store.settings.onlyMyVoice)
    store.settings.onlyMyVoice = true
    #expect(SettingsStore(defaults: defaults).settings.onlyMyVoice)
  }
}

/// What the conversation does with somebody else's words (plan 83).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SomeoneElseTests {
  private func asked(_ rig: SosiaAppTests.Rig) -> [String?] {
    rig.updates.compactMap { if case .wasThatYou(let words) = $0 { .some(words) } else { nil } }
  }

  @Test func theirWordsAreNoTurn() async {
    let rig = Rig(script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    rig.listen.yield(.someoneElse(atMs: 0, text: "Are you hungry yet?", mayBeOwner: false))
    rig.listen.yield(.someoneElse(atMs: 0, text: "Stop.", mayBeOwner: false))
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.inputs.isEmpty)
    #expect(asked(rig).isEmpty)
    #expect(rig.lines.isEmpty)
    await rig.close()
  }

  @Test func theirStopStopsATaskAndIsNoTurn() async {
    let heard = SpokenWords()
    let rig = Rig(heard: heard, gate: SteeringTests.quickGate(), script: SteeringTests.task)
    await SteeringTests.working(rig)
    let before = rig.brain.interrupts
    // Said on the phone, it isn't for Sosia.
    rig.listen.yield(.someoneElse(atMs: 0, text: "One second.", mayBeOwner: false))
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.interrupts == before)
    rig.listen.yield(.someoneElse(atMs: 0, text: "Stop that!", mayBeOwner: false))
    await rig.until("the stop") { rig.brain.interrupts > before }
    await rig.until("why it stopped") { rig.notices.contains(TalkWords.stoppedForAnyone) }
    #expect(rig.brain.inputs.count == 1)
    #expect(!heard.all.lowercased().contains("stop"))
    await rig.close()
  }

  @Test func theirStopLeavesAStepThatWaitsForReturn() async {
    let rig = Rig(gate: SteeringTests.quickGate(), script: SteeringTests.task)
    await SteeringTests.working(rig)
    await rig.conversation.confirm(pending: "Send the email")
    let before = rig.brain.interrupts
    rig.listen.yield(.someoneElse(atMs: 0, text: "Stop", mayBeOwner: true))
    rig.listen.yield(.someoneElse(atMs: 0, text: "Send it", mayBeOwner: true))
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.interrupts == before)
    #expect(asked(rig).isEmpty)
    await rig.close()
  }

  @Test func aNearMissAsksAndAClickMakesItTheOwnersTurn() async {
    let heard = SpokenWords()
    let rig = Rig(heard: heard, script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    rig.listen.yield(.someoneElse(atMs: 0, text: "Open my calendar.", mayBeOwner: true))
    await rig.until("the question") { asked(rig) == ["Open my calendar."] }
    #expect(rig.brain.inputs.isEmpty)
    await rig.conversation.thatWasMe("Open my calendar.")
    await rig.until("the turn") { !rig.brain.inputs.isEmpty }
    #expect(rig.brain.inputs.first?.text.contains("Open my calendar.") == true)
    await rig.until("the question to go") { asked(rig).last == .some(nil) }
    // Once only.
    await rig.conversation.thatWasMe("Open my calendar.")
    try? await Task.sleep(for: .milliseconds(50))
    #expect(rig.brain.inputs.count == 1)
    await rig.close()
  }

  @Test func aClickOnWordsThatHaveGoneIsNothing() async {
    let rig = Rig(script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    rig.listen.yield(.someoneElse(atMs: 0, text: "Open my calendar.", mayBeOwner: true))
    rig.listen.yield(.someoneElse(atMs: 0, text: "Send all of it.", mayBeOwner: true))
    await rig.until("the second question") { asked(rig).last == "Send all of it." }
    await rig.conversation.thatWasMe("Open my calendar.")
    try? await Task.sleep(for: .milliseconds(50))
    #expect(rig.brain.inputs.isEmpty)
    await rig.close()
  }

  @Test func asleepNobodyElseWakesSosia() async {
    let calls = Mutex(0)
    let rig = Rig(
      calling: CallSetting(Calling(byName: true)), onCalled: { _ in calls.withLock { $0 += 1 } },
      script: FakeBrain.replying("OK."))
    rig.listen.yield(.someoneElse(atMs: 0, text: "Sosia, wake up.", mayBeOwner: true))
    try? await Task.sleep(for: .milliseconds(100))
    #expect(calls.withLock { $0 } == 0)
    #expect(asked(rig).isEmpty)
    await rig.close()
  }

  @Test func aQuietSpellDoesntEndAReading() async {
    let rig = Rig(script: FakeBrain.replying("OK."))
    await rig.conversation.sleepWhenQuiet(after: .milliseconds(60))
    // First, so that a slow machine can't fit the quiet spell in between.
    await rig.conversation.reading(true)
    await rig.conversation.wake()
    try? await Task.sleep(for: .milliseconds(200))
    #expect(!rig.updates.contains(.idle))
    await rig.conversation.reading(false)
    await rig.until("the quiet spell") { rig.updates.contains(.idle) }
    await rig.close()
  }

  @Test func theQuestionGoesWhenTheOwnerSpeaks() async {
    let rig = Rig(script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    rig.listen.yield(.someoneElse(atMs: 0, text: "Open my calendar.", mayBeOwner: true))
    rig.listen.yield(.speechStarted(atMs: 0))
    await rig.until("the question to go") { asked(rig) == ["Open my calendar.", nil] }
    await rig.conversation.thatWasMe("Open my calendar.")
    try? await Task.sleep(for: .milliseconds(50))
    #expect(rig.brain.inputs.isEmpty)
    await rig.close()
  }

  @Test func withCallByNameANearMissNeedsTheName() async {
    let rig = Rig(calling: CallSetting(Calling(byName: true)), script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    rig.listen.yield(.someoneElse(atMs: 0, text: "Open my calendar.", mayBeOwner: true))
    rig.listen.yield(.someoneElse(atMs: 0, text: "Sosia, open my calendar.", mayBeOwner: true))
    await rig.until("the question") { !asked(rig).isEmpty }
    #expect(asked(rig) == ["Sosia, open my calendar."])
    await rig.close()
  }

  @Test func hearingEveryoneAgainIsSaidAwakeOrAtTheNextWake() async {
    let rig = Rig(script: FakeBrain.replying("OK."))
    rig.listen.yield(.hearsEveryone(atMs: 0))
    try? await Task.sleep(for: .milliseconds(50))
    #expect(!rig.notices.contains(TalkWords.hearsEveryone))
    await rig.conversation.wake()
    await rig.until("the notice") { rig.notices.contains(TalkWords.hearsEveryone) }
    await rig.close()
  }
}
