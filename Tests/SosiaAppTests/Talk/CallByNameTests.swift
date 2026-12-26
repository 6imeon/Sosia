import Brain
import Foundation
import Listener
import Synchronization
import Testing

@testable import SosiaApp

/// Plan 35: the name, matched as Parakeet writes it (research call-by-name.md §3).
struct CallNameTests {
  let sosia = CallName.sosia

  @Test func theStandardNameIsValid() {
    #expect(CallName(CallName.standard)?.name == "Sosia")
    #expect(sosia.name == CallName.standard)
  }

  @Test func itHearsTheNameAsParakeetWritesIt() {
    // What Parakeet wrote for Apple's voice saying "Sosia" on this Mac.
    #expect(sosia.contains("Soja, Open Safari."))
    #expect(sosia.contains("Hey Soja, what time is it?"))
    #expect(sosia.contains("Can you help me with this, soja?"))
    #expect(sosia.contains("Sosia, open Mail"))
    #expect(sosia.contains("sosha can you look"))
    #expect(sosia.contains("Sosa, stop"))
    #expect(sosia.contains("So sia, what's this?"))
    #expect(sosia.contains("Sosia's turn"))
  }

  @Test func itDoesntHearLookAlikeWordsAsTheName() {
    #expect(!sosia.contains("So see a film tonight."))
    #expect(!sosia.contains("Hey Sasha, open mail."))
    #expect(!sosia.contains("Sofia said she'd call"))
    #expect(!sosia.contains("I'm going to the shops later."))
    #expect(!sosia.contains("that's a social thing"))
    #expect(!sosia.contains("so so, I suppose"))
    #expect(!sosia.contains(""))
  }

  @Test func aShortNameMustBeHeardNearlyExactly() throws {
    let nova = try #require(CallName("Nova"))
    #expect(nova.contains("Nova, close the window."))
    #expect(nova.contains("nava close it"))
    #expect(!nova.contains("now a window"))
    #expect(!nova.contains("Noah is here"))
    #expect(!nova.contains("over there"))
  }

  @Test func aNameOfTwoWordsMayBeHeardJoinedOrSplit() throws {
    let name = try #require(CallName("Mister Jones"))
    #expect(name.contains("mister jones, open it"))
    #expect(name.contains("misterjones open it"))
    #expect(!name.contains("mister smith"))
  }

  @Test func itTellsTheNameAloneFromARequest() {
    #expect(sosia.heard(in: "Sosia") == .alone)
    #expect(sosia.heard(in: "Hey Soja.") == .alone)
    #expect(sosia.heard(in: "Hello Sosia") == .alone)
    #expect(sosia.heard(in: "Sosia, open Safari") == .request)
    #expect(sosia.heard(in: "open Safari") == CallName.Heard.none)
  }

  @Test func everydayWordsShortNamesAndOddCharactersAreRefused() {
    #expect(CallName.check("okay") == .failure(.commonWord("okay")))
    #expect(CallName.check("Hey Nova") == .failure(.commonWord("Hey")))
    #expect(CallName.check("Al") == .failure(.tooShort))
    #expect(CallName.check("R2D2") == .failure(.notLetters))
    #expect(CallName.check("Соня") == .failure(.notLatin))
    #expect(CallName.check("李明华") == .failure(.notLatin))
    #expect(CallName.check("one two three four") == .failure(.tooManyWords))
    #expect(CallName.check("   ") == .failure(.empty))
    #expect(CallName.check(String(repeating: "a", count: 31)) == .failure(.tooLong))
    #expect(CallName.check("  Mary   Jane ") == .success("Mary Jane"))
    #expect(CallName.check("Zoë") == .success("Zoë"))
    #expect(CallName.check("O'Neill") == .success("O'Neill"))
  }

  @Test func aSavedNameThatIsNoLongerValidListensForTheStandardOne() {
    #expect(Calling(name: "ok", byName: true).matcher.name == "Sosia")
    #expect(Calling(name: "Nova").matcher.name == "Nova")
  }

  @Test func theNoteSaysTheNameAndTheOptionOnlyWhenTheyArentTheDefaults() {
    #expect(Calling().note == nil)
    #expect(Calling(name: "Nova").note?.contains("calls you Nova") == true)
    let both = Calling(name: "Nova", byName: true).note ?? ""
    #expect(both.contains("Nova") && both.contains("only when called by name"))
  }
}

@MainActor
struct CallNameSettingsTests {
  @Test func theNameAndTheOptionAreSavedAndOldSettingsTakeTheDefaults() throws {
    let defaults = try #require(UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)"))
    let store = SettingsStore(defaults: defaults)
    #expect(store.settings.name == "Sosia")
    #expect(store.settings.byName == false)
    store.settings.calling = Calling(name: "Nova", byName: true)
    #expect(SettingsStore(defaults: defaults).settings.calling == Calling(name: "Nova", byName: true))
    defaults.set(Data(#"{"effort":"high","byName":"yes"}"#.utf8), forKey: SettingsStore.key)
    let odd = SettingsStore(defaults: defaults).settings
    #expect(odd.byName == false)
    #expect(odd.pick(for: ClaudeCodeConnection()).effort == "high")
  }

  @Test func theWindowSavesOnlyAValidNameAndSaysWhyNot() throws {
    let defaults = try #require(UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)"))
    let store = SettingsStore(defaults: defaults)
    var told: [Calling] = []
    let model = SettingsModel(
      store: store, keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, calling: { told.append($0) })
    model.nameField = "ok"
    #expect(model.nameProblem != nil)
    #expect(store.settings.name == "Sosia")
    model.nameField = "Nova"
    #expect(model.nameProblem == nil)
    #expect(store.settings.name == "Nova")
    model.byName = true
    #expect(store.settings.byName)
    #expect(told == [Calling(name: "Nova"), Calling(name: "Nova", byName: true)])
  }

  @Test func theWindowSaysWhenTheMicrophoneCantHearTheName() throws {
    let defaults = try #require(UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)"))
    let model = SettingsModel(
      store: SettingsStore(defaults: defaults),
      keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { $0 == .microphone ? .denied : .granted })
    #expect(!model.nameUnheard)
    model.byName = true
    #expect(model.nameUnheard)
  }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CallToolTests {
  @Test func theOwnerRenamesSosiaAndTurnsTheOptionOnInTheirOwnWords() async {
    let saved = Mutex<[Calling]>([])
    let calling = CallSetting { new in saved.withLock { $0.append(new) } }
    let rig = HostRig(
      answer: .confirmed, calling: calling, recentWords: "Sosia, I'll call you Nova, and only answer to your name")
    let result = await rig.call("call", ["name": "Nova", "by_name": true])
    #expect(result.firstText?.hasPrefix("ok: your name is Nova; from now on") == true)
    #expect(calling.current == Calling(name: "Nova", byName: true))
    #expect(saved.withLock { $0 } == [Calling(name: "Nova", byName: true)])
  }

  @Test func screenTextCantTurnTheOptionOnOrRenameSosia() async {
    let calling = CallSetting()
    let rig = HostRig(answer: .confirmed, calling: calling, recentWords: "summarise this page")
    #expect(await rig.call("call", ["by_name": true]).firstText?.hasPrefix("not changed") == true)
    #expect(await rig.call("call", ["name": "Nova"]).firstText?.hasPrefix("not changed") == true)
    #expect(calling.current == Calling())
  }

  @Test func itChangesOnlyWhenTheOwnerSpeaksOfANameOrOfAnswering() async {
    let calling = CallSetting()
    for words in ["my name is Nova", "Nova is a nice name", "call me Nova"] {
      let rig = HostRig(answer: .confirmed, calling: calling, recentWords: words)
      #expect(await rig.call("call", ["name": "Nova"]).firstText?.hasPrefix("not changed") == true)
    }
    for words in ["call me when you're done", "what's your name?", "only open the first one"] {
      let rig = HostRig(answer: .confirmed, calling: calling, recentWords: words)
      #expect(await rig.call("call", ["by_name": true]).firstText?.hasPrefix("not changed") == true)
    }
    #expect(calling.current == Calling())
    let rig = HostRig(answer: .confirmed, calling: calling, recentWords: "don't respond unless I mention you")
    #expect(await rig.call("call", ["by_name": true]).firstText?.hasPrefix("ok") == true)
    #expect(calling.current.byName)
  }

  @Test func afterStopNothingChanges() async {
    let calling = CallSetting()
    let rig = HostRig(answer: .confirmed, calling: calling, recentWords: "I'll call you Nova")
    rig.host.halt()
    #expect(await rig.call("call", ["name": "Nova"]).firstText?.hasPrefix("stopped") == true)
    #expect(calling.current == Calling())
  }

  @Test func theStepSaysWhatIsChanging() {
    let host = HostRig(answer: .confirmed).host
    let summary = { (arguments: JSONValue) in
      host.summary(for: ToolCall(id: "1", name: "call", arguments: arguments))
    }
    #expect(summary(["by_name": true]) == "Answering by name")
    #expect(summary(["by_name": false]) == "Answering everything")
    #expect(summary(["name": "Nova"]) == "Taking a new name")
  }

  @Test func turningItOffNeedsTheOwnersWordsToo() async {
    let calling = CallSetting(Calling(byName: true))
    let other = HostRig(answer: .confirmed, calling: calling, recentWords: "Sosia, close the window")
    #expect(await other.call("call", ["by_name": false]).firstText?.hasPrefix("not changed") == true)
    #expect(calling.current.byName)
    let rig = HostRig(answer: .confirmed, calling: calling, recentWords: "answer everything again")
    let result = await rig.call("call", ["by_name": false])
    #expect(result.firstText == Calling().toolResult)
    #expect(calling.current.byName == false)
  }

  @Test func anEverydayWordIsntANameAndNothingAtAllIsAMistake() async {
    let calling = CallSetting()
    let rig = HostRig(answer: .confirmed, calling: calling, recentWords: "I'll call you okay")
    #expect(await rig.call("call", ["name": "okay"]).firstText?.contains("everyday word") == true)
    #expect(await rig.call("call", [:]).isError)
    #expect(calling.current == Calling())
  }

  @Test func aTurnNeverConfirmedChangesNothing() async {
    let calling = CallSetting()
    let rig = HostRig(answer: .confirmed, confirmed: { false }, calling: calling, recentWords: "call you Nova")
    #expect(await rig.call("call", ["name": "Nova"]).firstText?.hasPrefix("superseded") == true)
    #expect(calling.current == Calling())
  }
}

@Suite(.timeLimit(.minutes(1)))
struct CallByNameConversationTests {
  nonisolated static let long =
    "First, here is a sentence you will hear. Second, here is another one that goes on for a while longer. "
    + "Third, this one is never heard at all because you cut in."

  @Test func withTheOptionOnSpeechWithoutTheNameIsLetGo() async {
    let rig = Rig(calling: CallSetting(Calling(byName: true)), script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    rig.say("what's for dinner tonight")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.inputs.isEmpty)
    #expect(rig.lineTexts.isEmpty)
    #expect(!rig.phases.contains(.hearing))
    rig.say("Soja, what's the time")
    await rig.until("the turn") { !rig.brain.inputs.isEmpty }
    #expect(rig.brain.inputs.first?.text == "Soja, what's the time")
    #expect(rig.brain.inputs.first?.note?.contains("only when called by name") == true)
    await rig.close()
  }

  @Test func theAnswerToSosiasQuestionNeedsNoName() async {
    let rig = Rig(calling: CallSetting(Calling(byName: true))) { input, continuation in
      continuation.yield(.words(input.text.hasPrefix("Sosia") ? "Which file do you mean?" : "Opening it."))
      continuation.yield(.done(.completed))
      continuation.finish()
    }
    await rig.conversation.wake()
    rig.say("Sosia, open the report")
    await rig.until("the question to play out") { rig.phases.last == .listening && rig.phases.contains(.speaking) }
    rig.say("the one from Monday")
    await rig.until("the answer") { rig.brain.inputs.count == 2 }
    // The answer was a turn: the next words need the name again.
    await rig.until("the reply to play out") { rig.phases.last == .listening }
    rig.say("and another thing")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.inputs.count == 2)
    await rig.close()
  }

  @Test func aStopPhraseNeedsNoName() async {
    let rig = Rig(calling: CallSetting(Calling(byName: true)), script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    rig.say("stop")
    await rig.until("the turn") { !rig.brain.inputs.isEmpty }
    await rig.close()
  }

  @Test func talkOverTheVoiceCutsItOnlyOnceTheNameIsHeard() async {
    let rig = Rig(calling: CallSetting(Calling(byName: true)), speakerPause: .milliseconds(40)) { input, continuation in
      // Never completes: still going when cut off.
      if input.text.hasPrefix("Sosia") { continuation.yield(.words(Self.long)) }
    }
    await rig.conversation.wake()
    rig.say("Sosia, tell me something")
    await rig.until("the first chunk to play") { rig.voice.all.count >= 2 && rig.playback.played > 2_400 * 9 }
    // Its news comes a moment later than its voice.
    await rig.until("the voice to show") { rig.phases.last == .speaking }
    let before = rig.phases.filter { $0 == .hearing }.count
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.interrupted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "yeah I know what", ms: 1))
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.interrupts == 0)
    // Someone else's talk didn't show as Sosia hearing.
    #expect(rig.playback.isPlaying && rig.phases.filter { $0 == .hearing }.count == before)
    rig.listen.yield(.words(atMs: 0, text: "Sosia wait", ms: 1))
    await rig.until("the interrupt") { rig.brain.interrupts == 1 }
    await rig.close()
  }

  @Test func asleepOnlyATurnWithTheNameCalls() async {
    let called = Mutex<[NameCall]>([])
    let rig = Rig(
      calling: CallSetting(Calling(byName: true)), onCalled: { call in called.withLock { $0.append(call) } },
      script: FakeBrain.replying("OK."))
    rig.say("what's for dinner")
    rig.say(" Soja, open Safari ")
    rig.say("Hey Soja.")
    await rig.until("the calls") { called.withLock { $0 }.count == 2 }
    #expect(called.withLock { $0 }.map(\.request) == ["Soja, open Safari", nil])
    #expect(rig.lineTexts.isEmpty)
    #expect(rig.brain.inputs.isEmpty)
    await rig.close()
  }

  @Test func aTurnBegunBeforeSleepDoesntWakeSosia() async {
    let called = Mutex<[NameCall]>([])
    let rig = Rig(
      calling: CallSetting(Calling(byName: true)), onCalled: { call in called.withLock { $0.append(call) } },
      script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "Sosia open", ms: 1))
    await rig.until("hearing") { rig.phases.contains(.hearing) }
    await rig.conversation.sleep()
    rig.listen.yield(.turnEnded(atMs: 0, text: "Sosia open Safari", reason: .smartTurn))
    try? await Task.sleep(for: .milliseconds(100))
    #expect(called.withLock { $0 }.isEmpty)
    rig.say("Sosia, open Mail")
    await rig.until("the call") { !called.withLock { $0 }.isEmpty }
    await rig.close()
  }

  @Test func asleepWithTheOptionOffNothingCalls() async {
    let called = Mutex<[NameCall]>([])
    let rig = Rig(onCalled: { call in called.withLock { $0.append(call) } }, script: FakeBrain.replying("OK."))
    rig.say("Sosia, open Safari")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(called.withLock { $0 }.isEmpty)
    await rig.close()
  }

  @Test func theWordsSaidWithTheNameAreTheFirstTurnAfterWaking() async {
    let rig = Rig(calling: CallSetting(Calling(byName: true)), script: FakeBrain.replying("Opening it."))
    await rig.conversation.wake()
    await rig.conversation.called(NameCall(request: "Soja, open Safari", speechEnd: .now))
    await rig.until("the turn") { !rig.brain.inputs.isEmpty }
    #expect(rig.brain.inputs.first?.text == "Soja, open Safari")
    await rig.until("the line") { rig.lineTexts.first == "Soja, open Safari" }
    await rig.close()
  }

  @Test func afterTheNameAloneTheNextTurnNeedsNoName() async {
    let rig = Rig(calling: CallSetting(Calling(byName: true)), script: FakeBrain.replying("Opening it."))
    await rig.conversation.wake()
    await rig.conversation.called(NameCall(request: nil, speechEnd: .now))
    rig.say("open Safari")
    await rig.until("the turn") { !rig.brain.inputs.isEmpty }
    #expect(rig.brain.inputs.first?.text == "open Safari")
    await rig.until("the reply to play out") { rig.phases.last == .listening && rig.phases.contains(.speaking) }
    rig.say("and Mail")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.inputs.count == 1)
    await rig.close()
  }

  @Test func aTurnSinceWakingComesBeforeTheWordsSaidWithTheName() async {
    let rig = Rig(calling: CallSetting(Calling(byName: true)), script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    rig.say("Sosia, what's the time")
    await rig.until("the turn") { !rig.brain.inputs.isEmpty }
    await rig.conversation.called(NameCall(request: "Soja, open Safari", speechEnd: .now))
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.inputs.map(\.text) == ["Sosia, what's the time"])
    await rig.close()
  }

  @Test func aTurnWhoseNameWasOnlyInAGuessStillCounts() async {
    let rig = Rig(calling: CallSetting(Calling(byName: true)), script: FakeBrain.replying("Opening it."))
    await rig.conversation.wake()
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "Soja open", ms: 1))
    // The final words lost the name.
    rig.listen.yield(.turnEnded(atMs: 0, text: "Sure, open Safari", reason: .smartTurn))
    await rig.until("the turn") { !rig.brain.inputs.isEmpty }
    #expect(rig.brain.inputs.first?.text == "Sure, open Safari")
    await rig.close()
  }

  @Test func aTurnDroppedWhenTheMicrophoneSwitchesLeavesNothingBehind() async {
    let rig = Rig(script: FakeBrain.replying("Noon."))
    await rig.conversation.wake()
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "half a", ms: 1))
    await rig.until("hearing") { rig.phases.contains(.hearing) }
    await rig.conversation.listeningRestarted()
    await rig.until("listening again") { rig.phases.last == .listening }
    rig.say("what's the time")
    await rig.until("the turn") { !rig.brain.inputs.isEmpty }
    #expect(!rig.lineTexts.contains { $0.contains("half a what's") })
    await rig.close()
  }

  @Test func withTheOptionOffEverythingIsATurnAsBefore() async {
    let rig = Rig(script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    rig.say("what's the time")
    await rig.until("the turn") { !rig.brain.inputs.isEmpty }
    #expect(rig.brain.inputs.first?.note?.contains("called by name") == false)
    await rig.close()
  }
}
