import AudioIO
import Brain
import Foundation
import Listener
import Overlay
import Speaker
import Synchronization
import Testing

@testable import SosiaApp

// MARK: - Fakes

/// A brain whose replies a test scripts. Each send ends the one before as interrupted, as the real one does.
nonisolated final class FakeBrain: Brain {
  let maker = "Fake"
  typealias Script = @Sendable (TurnInput, AsyncStream<BrainEvent>.Continuation) -> Void
  private struct State {
    var inputs: [TurnInput] = []
    var steers: [TurnInput] = []
    var interrupts = 0
    var current: AsyncStream<BrainEvent>.Continuation?
  }
  private let state = Mutex(State())
  private let script: Script
  /// Whether a running turn takes steers; false plays a turn that ended just as the user spoke.
  private let takesSteers: Bool

  init(takesSteers: Bool = true, script: @escaping Script) {
    self.takesSteers = takesSteers
    self.script = script
  }

  var inputs: [TurnInput] { state.withLock { $0.inputs } }
  var steers: [TurnInput] { state.withLock { $0.steers } }
  var interrupts: Int { state.withLock { $0.interrupts } }

  func steer(_ input: TurnInput) async -> Bool {
    state.withLock { state in
      guard takesSteers, state.current != nil else { return false }
      state.steers.append(input)
      return true
    }
  }

  func prepare() async throws {}

  func send(_ input: TurnInput) -> AsyncStream<BrainEvent> {
    let (stream, continuation) = AsyncStream.makeStream(of: BrainEvent.self)
    let previous = state.withLock { state in
      state.inputs.append(input)
      defer { state.current = continuation }
      return state.current
    }
    previous?.yield(.done(.interrupted))
    previous?.finish()
    script(input, continuation)
    return stream
  }

  func interrupt() async {
    let current = state.withLock { state in
      state.interrupts += 1
      defer { state.current = nil }
      return state.current
    }
    current?.yield(.done(.interrupted))
    current?.finish()
  }

  func shutdown() async { await interrupt() }

  /// ReplyMode with `words`, then completes.
  static func replying(_ words: String...) -> Script {
    { _, continuation in
      for word in words { continuation.yield(.words(word)) }
      continuation.yield(.done(.completed))
      continuation.finish()
    }
  }
}

/// A voice that says each chunk as a tone, 0.1 s a word, and records what it was asked to say.
nonisolated final class ToneVoice: TextToSpeech {
  let name = "Tone"
  let said = Mutex<[String]>([])

  func speak(_ text: String) -> AsyncThrowingStream<[UInt8], any Error> {
    said.withLock { $0.append(text) }
    let samples = (0..<Self.samples(for: text)).map { index in
      Float(sin(Double(index) * 2 * .pi * 440 / Double(Playback.sampleRate)) * 0.5)
    }
    return AsyncThrowingStream { continuation in
      continuation.yield(PCM16.bytes(samples))
      continuation.finish()
    }
  }

  /// How many samples it makes for `text`: 0.1 s a word.
  static func samples(for text: String) -> Int {
    Playback.sampleRate / 10 * max(1, text.split(separator: " ").count)
  }

  var all: [String] { said.withLock { $0 } }
  /// Everything said, as one text: the chunker may split a sentence at a comma.
  var text: String { all.joined(separator: " ") }
}

/// The speakers, faster than real time: renders 32 ms of playback every millisecond, or every `pause`. A test that cuts in on
/// the words needs them slower, or a busy Mac has them all played before it does.
func speakers(_ playback: Playback, pause: Duration = .milliseconds(1)) -> Task<Void, Never> {
  Task.detached {
    var block = [Float](repeating: 0, count: Playback.sampleRate * 32 / 1000)
    while !Task.isCancelled {
      block.withUnsafeMutableBufferPointer { playback.render(into: $0) }
      try? await Task.sleep(for: pause)
    }
  }
}

/// A conversation wired to fakes, with its updates collected.
@MainActor
final class Rig {
  let brain: FakeBrain
  let voice = ToneVoice()
  let playback = Playback()
  let speaker: SpeakQueue
  let conversation: Conversation
  let gate: TurnGate
  let listen: AsyncStream<ListenEvent>.Continuation
  private(set) var updates: [Conversation.Update] = []
  private var tasks: [Task<Void, Never>] = []

  init(
    timing: Conversation.Timing = Conversation.Timing(), heard: SpokenWords = SpokenWords(),
    gate: TurnGate = TurnGate(), timingLog: TimingLog? = nil, takesSteers: Bool = true,
    pace: PaceSetting = PaceSetting(), replies: ReplyModeSetting = ReplyModeSetting(),
    calling: CallSetting = CallSetting(), onCalled: @escaping @Sendable (NameCall) -> Void = { _ in },
    onTurn: @escaping @Sendable () async -> String? = { nil }, onUserSpoke: @escaping @Sendable () -> Void = {},
    isPaused: @escaping @Sendable () -> Bool = { false }, onFinish: @escaping @Sendable () async -> Void = {},
    onLong: @escaping @Sendable () async -> FreshStart? = { nil },
    onNote: @escaping @Sendable (TagPiece) async -> Bool = { _ in false },
    onCard: @escaping @Sendable (TagPiece) async -> WidgetAnswer = { _ in WidgetAnswer() },
    review: ReviewEar = ReviewEar(), show: ShowEar = ShowEar(), watch: WatchEar = WatchEar(),
    speakerPause: Duration = .milliseconds(1), script: @escaping FakeBrain.Script
  ) {
    brain = FakeBrain(takesSteers: takesSteers, script: script)
    speaker = SpeakQueue(voice: voice, playback: playback)
    self.gate = gate
    conversation = Conversation(
      brain: brain, speaker: speaker, playback: playback, heard: heard, timing: timing, gate: gate,
      timingLog: timingLog, pace: pace, replies: replies, calling: calling, onCalled: onCalled,
      onTurn: { _ in await onTurn() },
      onUserSpoke: onUserSpoke, review: review, show: show, watch: watch, isPaused: isPaused, onFinish: onFinish,
      onLong: onLong, onNote: onNote,
      onCard: onCard)
    let (events, listen) = AsyncStream.makeStream(of: ListenEvent.self)
    self.listen = listen
    let conversation = conversation
    tasks.append(Task { await conversation.run(listening: events) })
    tasks.append(speakers(playback, pause: speakerPause))
    tasks.append(
      Task { [weak self] in
        for await update in conversation.updates { self?.updates.append(update) }
      })
  }

  func close() async {
    listen.finish()
    await speaker.close()
    tasks.forEach { $0.cancel() }
  }

  var phases: [OverlayPhase] {
    updates.compactMap { if case .phase(let phase, _, _) = $0 { phase } else { nil } }
  }

  /// Every transcript line sent, in order, each update separately.
  var lines: [TranscriptLine] { updates.compactMap { if case .line(let line) = $0 { line } else { nil } } }

  /// The text of each update to the transcript.
  var lineTexts: [String] { lines.map(\.text) }

  var dropped: [Int] { updates.compactMap { if case .dropLine(let id) = $0 { id } else { nil } } }

  /// The reply's messages on screen (plan 56), each as it was at every change; nil is one taken away.
  var replies: [ShownReply?] { updates.compactMap { if case .reply(let reply) = $0 { .some(reply) } else { nil } } }
  /// The words of the reply on screen now.
  var reply: String? { replies.last??.text }
  /// The notices the island was asked to show, in order; nil clears it.
  var notices: [String?] { updates.compactMap { if case .notice(let text) = $0 { .some(text) } else { nil } } }

  /// Waits until `condition` holds, or fails after 5 s.
  func until(_ what: Comment, _ condition: () -> Bool) async {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition() {
      guard ContinuousClock.now < deadline else {
        Issue.record("timed out waiting for \(what)")
        return
      }
      try? await Task.sleep(for: .milliseconds(2))
    }
  }

  func say(_ text: String) {
    listen.yield(.speechStarted(atMs: 0))
    listen.yield(.words(atMs: 0, text: text, ms: 1))
    listen.yield(.turnEnded(atMs: 0, text: text, reason: .smartTurn))
  }
}

// MARK: - Tests

@Suite(.timeLimit(.minutes(1)))
struct ConversationTests {
  @Test func aClickedAnswerIsATurnButNotWordsTheUserSaid() async {
    let heard = SpokenWords()
    let rig = Rig(heard: heard, script: FakeBrain.replying("Carrying on."))
    await rig.conversation.wake()
    await rig.conversation.chose("On the card for task t1, the user clicked the answer “Plain CSS”.")
    await rig.until("the brain to get it") { !rig.brain.inputs.isEmpty }
    #expect(rig.brain.inputs.first?.text.contains("Plain CSS") == true)
    // Approvals and the screen limit read the owner's own words: a click's words came from the model.
    #expect(heard.all.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    await rig.close()
  }

  @Test func aClickedTurnMovesSpokenWordsOnLikeAnyTurn() async {
    let heard = SpokenWords()
    heard.add("send the report")
    heard.add("thanks")
    let rig = Rig(heard: heard, script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    await rig.conversation.chose("On the card for task t1, the user clicked the answer “Yes”.")
    await rig.until("the brain to get it") { !rig.brain.inputs.isEmpty }
    // "send the report" was two turns ago: "Ask when risky" no longer reads it.
    #expect(!heard.recent.contains("send"))
    await rig.close()
  }

  @Test func aClickedAnswerWhileAStepWaitsForReturnIsDropped() async {
    let rig = Rig(script: FakeBrain.replying("OK."))
    await rig.conversation.wake()
    await rig.conversation.confirm(pending: "Send the email")
    await rig.conversation.chose("On the card for task t1, the user clicked the answer “Yes”.")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.inputs.isEmpty)
    #expect(rig.brain.steers.isEmpty)
    await rig.close()
  }

  @Test func aClickedAnswerMidTaskSteersIt() async {
    let heard = SpokenWords()
    let rig = Rig(heard: heard, gate: SteeringTests.quickGate(), script: SteeringTests.task)
    await SteeringTests.working(rig)
    await rig.conversation.chose("On the card for task t1, the user clicked the answer “Yes”.")
    await rig.until("the steer") { !rig.brain.steers.isEmpty }
    #expect(rig.brain.steers.first?.text.contains("“Yes”") == true)
    #expect(rig.brain.inputs.count == 1)
    #expect(!heard.all.contains("“Yes”"))
    await rig.close()
  }

  @Test func aTurnGoesFromHearingToSpeakingAndBack() async {
    let rig = Rig(script: FakeBrain.replying("It's ", "noon."))
    await rig.conversation.wake()
    rig.say("What time is it")
    await rig.until("the reply to play out") { rig.phases.last == .listening && rig.phases.contains(.speaking) }

    #expect(rig.phases == [.listening, .hearing, .working, .speaking, .listening])
    #expect(rig.lineTexts.first == "What time is it")
    #expect(rig.lineTexts.last == "It's noon.")
    let input = rig.brain.inputs.first
    #expect(input?.text == "What time is it")
    #expect(input?.note == TalkWords.voiceNote)
    #expect(input?.recap == nil)
    #expect(rig.voice.all == ["It's noon."])
    await rig.close()
  }

  @Test func aNoteForTheNewTurnGoesWithIt() async {
    let rig = Rig(onTurn: { "A plan is still open." }, script: FakeBrain.replying("Done."))
    await rig.conversation.wake()
    rig.say("Carry on")
    await rig.until("the turn to be sent") { !rig.brain.inputs.isEmpty }
    #expect(rig.brain.inputs.first?.note == TalkWords.voiceNote + "\nA plan is still open.")
    await rig.close()
  }

  @Test func eachReplyWritesItsTimingLine() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sosia-timing-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let rig = Rig(timingLog: TimingLog(folder: folder), script: FakeBrain.replying("It's ", "noon."))
    await rig.conversation.wake()
    rig.say("What time is it")
    await rig.until("the reply to play out") { rig.phases.last == .listening && rig.phases.contains(.speaking) }
    let url = folder.appending(path: "timings.jsonl")
    await rig.until("the timing line") { FileManager.default.fileExists(atPath: url.path) }
    await rig.close()
    let data = try Data(contentsOf: url)
    let line = try JSONDecoder().decode(TurnTiming.Line.self, from: data)
    #expect(line.end == "completed")
    #expect(line.session > 0)
    #expect(line.turnEndMs != nil)
    #expect(line.sentMs != nil)
    #expect(line.firstWordMs != nil)
    #expect(line.firstAudioMs != nil)
    #expect(line.doneMs != nil)
    #expect(line.tools == 0)
    #expect(!line.wasted)
  }

  @Test func talkingOverItStopsItAndTheNextTurnSaysWhatWasHeard() async {
    let long =
      "First, here is a sentence you will hear. Second, here is another one that goes on for a while longer. "
      + "Third, this one is never heard at all because you cut in."
    let rig = Rig(speakerPause: .milliseconds(40)) { input, continuation in
      if input.text == "Tell me something" {
        continuation.yield(.words(long))  // Never completes: still going when cut off.
      } else {
        continuation.yield(.done(.completed))
        continuation.finish()
      }
    }
    await rig.conversation.wake()
    rig.say("Tell me something")
    // Wait until the first chunk has played in full.
    await rig.until("the first chunk to play") { rig.voice.all.count >= 2 && rig.playback.played > 2_400 * 9 }
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.interrupted(atMs: 0))
    await rig.until("the interrupt") { rig.brain.interrupts == 1 }
    // The phase comes through the update stream, which may lag the interrupt under load.
    await rig.until("hearing") { rig.phases.last == .hearing }
    #expect(!rig.playback.isPlaying)

    rig.listen.yield(.turnEnded(atMs: 0, text: "Stop there", reason: .smartTurn))
    await rig.until("the second turn") { rig.brain.inputs.count == 2 }
    let note = rig.brain.inputs[1].note ?? ""
    #expect(note.hasPrefix(TalkWords.voiceNote))
    #expect(note.contains("The user cut in. They heard your last reply up to: \"First, here is a sentence"))
    #expect(!note.contains("Third"))
    // The transcript keeps what was heard of the reply, marked as cut off.
    // It comes through the update stream too, so it may lag the turn.
    await rig.until("the reply to be marked as cut off") {
      rig.lines.last { $0.source == .sosia }?.text.hasSuffix("…") == true
    }
    let reply = rig.lines.first { $0.source == .sosia }?.id
    let kept = rig.lines.last { $0.id == reply }?.text ?? ""
    #expect(kept.hasPrefix("First, here is a sentence"))
    #expect(kept.hasSuffix("…"))
    #expect(!kept.contains("Third"))
    #expect(rig.brain.inputs[1].recap?.hasPrefix("User: Tell me something\nYou: First, here is") == true)
    await rig.close()
  }

  @Test func aCutInBeforeAnyAudioSaysSo() async {
    let rig = Rig { input, continuation in
      if input.text != "Slow one" {
        continuation.yield(.done(.completed))
        continuation.finish()
      }
    }
    await rig.conversation.wake()
    rig.say("Slow one")
    await rig.until("working") { rig.phases.last == .working }
    rig.say("Never mind")
    await rig.until("the second turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.inputs[1].note?.contains("cut in before hearing any of your last reply") == true)
    await rig.close()
  }

  /// A brain that answers "Scafell Pike." to the mountain question once `release` is finished, however slow the Mac
  /// is, and at once to others.
  static func heldAnswer(until release: AsyncStream<Void>) -> FakeBrain.Script {
    { input, continuation in
      let late = input.text == "What's the tallest mountain in England?"
      Task {
        if late { for await _ in release {} }
        continuation.yield(.words(late ? "Scafell Pike. " : "It's hard work. "))
        continuation.yield(.done(.completed))
        continuation.finish()
      }
    }
  }

  @Test func speakingAgainBeforeHearingAnythingHoldsTheReplyAndATurnDropsIt() async {
    let (release, answer) = AsyncStream.makeStream(of: Void.self)
    let rig = Rig(script: Self.heldAnswer(until: release))
    await rig.conversation.wake()
    rig.say("What's the tallest mountain in England?")
    await rig.until("working") { rig.phases.last == .working }
    rig.listen.yield(.speechStarted(atMs: 0))
    await rig.until("hearing") { rig.phases.last == .hearing }
    answer.finish()
    try? await Task.sleep(for: .milliseconds(200))
    #expect(rig.voice.all.isEmpty)
    #expect(rig.phases.last == .hearing)

    rig.listen.yield(.turnEnded(atMs: 0, text: "And is it hard to climb?", reason: .smartTurn))
    await rig.until("the second reply") { rig.voice.text.contains("hard work") }
    #expect(!rig.voice.text.contains("Scafell"))
    #expect(rig.brain.inputs.count == 2)
    await rig.close()
  }

  @Test func aSoundWithNoWordsLetsAHeldReplyGoOn() async {
    let (release, answer) = AsyncStream.makeStream(of: Void.self)
    let rig = Rig(script: Self.heldAnswer(until: release))
    await rig.conversation.wake()
    rig.say("What's the tallest mountain in England?")
    await rig.until("working") { rig.phases.last == .working }
    rig.listen.yield(.speechStarted(atMs: 0))
    await rig.until("hearing") { rig.phases.last == .hearing }
    answer.finish()
    try? await Task.sleep(for: .milliseconds(200))
    #expect(rig.voice.all.isEmpty)

    rig.listen.yield(.speechIgnored(atMs: 0))
    await rig.until("the reply") { rig.voice.text.contains("Scafell Pike") }
    await rig.until("listening again") { rig.phases.last == .listening }
    #expect(rig.brain.interrupts == 0)
    await rig.close()
  }

  /// A gate that only the user's speech can confirm in a test's time.
  static func slowGate() -> TurnGate { TurnGate(timing: TurnGate.Timing(settle: .seconds(3), poll: .milliseconds(5))) }

  @Test func aNewTurnSupersedesTheToolsOfTheOneBefore() async {
    let (release, answer) = AsyncStream.makeStream(of: Void.self)
    let rig = Rig(gate: Self.slowGate(), script: Self.heldAnswer(until: release))
    await rig.conversation.wake()
    rig.say("What's the tallest mountain in England?")
    await rig.until("working") { rig.phases.last == .working }
    let gate = rig.gate
    let waiting = Task { await gate.confirmed() }
    // The tool's wait begins during the first turn.
    try? await Task.sleep(for: .milliseconds(30))
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.turnEnded(atMs: 0, text: "And is it hard to climb?", reason: .smartTurn))
    #expect(await waiting.value == false)
    answer.finish()
    await rig.close()
  }

  @Test func speechThatComesToNothingConfirmsTheTurn() async {
    let gate = TurnGate(timing: TurnGate.Timing(settle: .milliseconds(300), poll: .milliseconds(5)))
    let (release, answer) = AsyncStream.makeStream(of: Void.self)
    let rig = Rig(gate: gate, script: Self.heldAnswer(until: release))
    await rig.conversation.wake()
    rig.say("What's the tallest mountain in England?")
    await rig.until("working") { rig.phases.last == .working }
    let waiting = Task { await gate.confirmed() }
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.speechIgnored(atMs: 0))
    #expect(await waiting.value)
    answer.finish()
    await rig.close()
  }

  @Test func speakingAgainOnceAToolRanLeavesTheWorkGoing() async {
    let rig = Rig { _, continuation in
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "open", arguments: [:]), summary: "Opening Mail"))
    }
    await rig.conversation.wake()
    rig.say("Open my mail")
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Opening Mail")) }
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.speechIgnored(atMs: 0))
    await rig.until("back to work") { rig.phases.last == .working }
    #expect(rig.brain.interrupts == 0)
    await rig.close()
  }

  @Test func quietWorkGetsAtMostThreeProgressLines() async {
    var timing = Conversation.Timing()
    timing.progressAfter = .milliseconds(40)
    let rig = Rig(timing: timing) { _, continuation in
      let call = ToolCall(id: "1", name: "open", arguments: [:])
      continuation.yield(.toolStarted(call, summary: "Opening Mail"))
      // The step is over and the brain thinks, with nothing to see.
      continuation.yield(.toolFinished(id: "1", ok: true))
    }
    await rig.conversation.wake()
    rig.say("Open my mail")
    await rig.until("three lines") { rig.voice.all.count == 3 }
    try? await Task.sleep(for: .milliseconds(200))
    #expect(rig.voice.all == Array(repeating: "Still opening Mail.", count: 3))
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Opening Mail")) }
    await rig.close()
  }

  /// A step under way can be seen working: no "Still pressing keys" over it (plan 22).
  @Test func noProgressLineWhileAToolRuns() async {
    var timing = Conversation.Timing()
    timing.progressAfter = .milliseconds(30)
    let rig = Rig(timing: timing) { _, continuation in
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "keys", arguments: [:]), summary: "Pressing keys"))
    }
    await rig.conversation.wake()
    rig.say("Play the game")
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Pressing keys")) }
    try? await Task.sleep(for: .milliseconds(250))
    #expect(rig.voice.all.isEmpty)
    await rig.close()
  }

  /// Steps thrown away one after another are silence, not work: "Speaking" goes, and a progress line comes (plan 100).
  @Test func aRowOfSkippedStepsIsntSpeaking() async {
    var timing = Conversation.Timing()
    timing.hushAfter = .milliseconds(100)
    timing.progressAfter = .milliseconds(400)
    let rig = Rig(timing: timing) { _, continuation in
      continuation.yield(.words("The Three Bears. "))
      let skips = Task {
        for id in 0..<400 {
          continuation.yield(.toolFinished(id: "\(id)", ok: false))
          try? await Task.sleep(for: .milliseconds(10))
        }
      }
      continuation.onTermination = { _ in skips.cancel() }
    }
    await rig.conversation.wake()
    rig.say("Tell me a story")
    await rig.until("speaking") { rig.phases.last == .speaking }
    await rig.until("at work again") { rig.phases.last == .working }
    await rig.until("a progress line") { rig.voice.all.count > 1 }
    await rig.close()
  }

  /// A step that runs past `toolQuiet` gets its progress line after all: it may show nothing (plan 22's review).
  @Test func aLongStepStillGetsAProgressLine() async {
    var timing = Conversation.Timing()
    timing.progressAfter = .milliseconds(30)
    timing.toolQuiet = .milliseconds(60)
    let rig = Rig(timing: timing) { _, continuation in
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "look", arguments: [:]), summary: "Looking"))
    }
    await rig.conversation.wake()
    rig.say("Read the page")
    await rig.until("a progress line") { !rig.voice.all.isEmpty }
    await rig.close()
  }

  /// While Sosia waits for the owner to do a step, it is their turn: the orb waits, and no progress line is said
  /// however long it lasts (plan 26).
  @Test func aWaitForTheOwnerShowsWaitingAndSaysNothing() async {
    var timing = Conversation.Timing()
    timing.progressAfter = .milliseconds(30)
    timing.toolQuiet = .milliseconds(60)
    let (wait, waiting) = AsyncStream.makeStream(of: Void.self)
    let rig = Rig(timing: timing) { input, continuation in
      guard input.text == "Show me how to record" else { return }
      continuation.yield(
        .toolStarted(ToolCall(id: "1", name: SosiaToolHost.waitTool, arguments: [:]), summary: SosiaToolHost.yourTurn))
      Task {
        for await _ in wait {}
        continuation.yield(.toolFinished(id: "1", ok: true))
      }
    }
    await rig.conversation.wake()
    rig.say("Show me how to record")
    await rig.until("the owner's turn") { rig.updates.contains(.phase(.waiting, step: "Your turn", isOwners: true)) }
    // Many times as long as it is quiet for otherwise. The wait ends only after the look, however busy the Mac is.
    try? await Task.sleep(for: .milliseconds(300))
    #expect(rig.voice.all.isEmpty)
    waiting.finish()
    await rig.until("the wait over") { rig.phases.last == .working }
    // Nor does the island go on saying it is their turn (plan 118).
    #expect(rig.updates.last { if case .phase = $0 { true } else { false } } == .phase(.working, step: nil))
    await rig.close()
  }

  /// A call cancelled before it ran finishes without a start; the step still running keeps the quiet.
  @Test func aCancelledCallDoesntEndAnotherStepsQuiet() async {
    var timing = Conversation.Timing()
    timing.progressAfter = .milliseconds(30)
    let rig = Rig(timing: timing) { _, continuation in
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "keys", arguments: [:]), summary: "Pressing keys"))
      continuation.yield(.toolFinished(id: "2", ok: false))
    }
    await rig.conversation.wake()
    rig.say("Play the game")
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Pressing keys")) }
    try? await Task.sleep(for: .milliseconds(250))
    #expect(rig.voice.all.isEmpty)
    await rig.close()
  }

  /// With replies on screen, the orb shows Sosia at work: no progress lines at all (plan 22).
  @Test func noProgressLineWithRepliesOnScreen() async {
    var timing = Conversation.Timing()
    timing.progressAfter = .milliseconds(30)
    let rig = Rig(timing: timing, replies: ReplyModeSetting(.onScreen)) { _, continuation in
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "open", arguments: [:]), summary: "Opening Mail"))
      continuation.yield(.toolFinished(id: "1", ok: true))
    }
    await rig.conversation.wake()
    rig.say("Open my mail")
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Opening Mail")) }
    try? await Task.sleep(for: .milliseconds(250))
    #expect(rig.notices.allSatisfy { !($0 ?? "").hasPrefix("Still") })
    #expect(rig.lineTexts.allSatisfy { !$0.hasPrefix("Still") })
    await rig.close()
  }

  @Test func failuresAndRefusalsAreSpoken() async {
    let rig = Rig { input, continuation in
      continuation.yield(.done(input.text == "One" ? .failed(PlanWords.signedOut) : .refused))
      continuation.finish()
    }
    await rig.conversation.wake()
    rig.say("One")
    await rig.until("the failure words") { rig.voice.text == PlanWords.signedOut }
    rig.say("Two")
    await rig.until("the refusal") { rig.voice.text == PlanWords.signedOut + " " + TalkWords.refused }
    await rig.until("the failure line") { rig.lineTexts.contains(PlanWords.signedOut) }
    await rig.close()
  }

  @Test func slowRetriesAreSaidOnceAndAUsageWarningShownOncePerWindow() async {
    var timing = Conversation.Timing()
    timing.slowAfter = .milliseconds(20)
    let warning = PlanUsage(status: .warning, window: "five_hour", resetsAt: Date(timeIntervalSince1970: 1_000))
    let rig = Rig(timing: timing) { input, continuation in
      continuation.yield(.usage(warning))
      if input.text == "First" {
        continuation.yield(.retrying(attempt: 1))
        continuation.yield(.retrying(attempt: 2))
      } else {
        continuation.yield(.done(.completed))
        continuation.finish()
      }
    }
    await rig.conversation.wake()
    rig.say("First")
    await rig.until("the slow words") { rig.voice.text == TalkWords.slow(rig.brain.maker) }
    rig.say("Second")
    await rig.until("the second turn") { rig.brain.inputs.count == 2 }
    // The notice comes through the update stream, which may lag under load; then nothing more may come.
    await rig.until("the warning") { rig.updates.contains(.notice(TalkWords.usageWarning(warning, rig.brain.maker))) }
    try? await Task.sleep(for: .milliseconds(50))
    #expect(rig.voice.text == TalkWords.slow(rig.brain.maker))
    #expect(rig.updates.filter { $0 == .notice(TalkWords.usageWarning(warning, rig.brain.maker)) }.count == 1)
    await rig.close()
  }

  @Test func talkBetweenToolsIsDroppedAndTheLastWordsAreSaid() async {
    let rig = Rig { _, continuation in
      let call = ToolCall(id: "1", name: "open", arguments: [:])
      continuation.yield(.words("Opening Mail."))
      continuation.yield(.toolStarted(call, summary: "Opening Mail"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.words("The inbox list spans e4 to e9, "))
      continuation.yield(.words("so I'll click the first one."))
      continuation.yield(.toolStarted(call, summary: "Clicking"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.words("Done."))
      continuation.yield(.done(.completed))
      continuation.finish()
    }
    await rig.conversation.wake()
    rig.say("Open my newest mail")
    await rig.until("the last words") { rig.voice.text.contains("Done.") }
    #expect(rig.voice.text == "Opening Mail. Done.")
    await rig.until("the reply line") { rig.lineTexts.last == "Opening Mail. Done." }
    #expect(!rig.lineTexts.contains { $0.contains("e4") })
    await rig.close()
  }

  /// A look, then the step itself: done, or declined at the confirm row.
  @Test(arguments: [true, false])
  func aStepDoneInSilenceEndsWithAKnockAndADeclinedOneDoesNot(done: Bool) async {
    let rig = Rig { _, continuation in
      let look = ToolCall(id: "1", name: "ui_snapshot", arguments: [:])
      continuation.yield(.toolStarted(look, summary: "Looking"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      let send = ToolCall(id: "2", name: "ui_act", arguments: [:])
      continuation.yield(.toolStarted(send, summary: "Sending"))
      continuation.yield(.toolFinished(id: "2", ok: done))
      continuation.yield(.done(.completed))
      continuation.finish()
    }
    await rig.conversation.wake()
    rig.say("Send it")
    await rig.until("the turn to end") { rig.phases.last == .listening && rig.phases.contains(.working) }
    if done { await rig.until("the knock") { rig.playback.queued == Cue.done.samples.count } }
    try? await Task.sleep(for: .milliseconds(50))
    #expect(rig.playback.queued == (done ? Cue.done.samples.count : 0))
    #expect(rig.voice.all.isEmpty)
    await rig.close()
  }

  @Test func aSpokenAnswerGetsNoKnock() async {
    let rig = Rig { _, continuation in
      let call = ToolCall(id: "1", name: "read", arguments: [:])
      continuation.yield(.toolStarted(call, summary: "Reading"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.words("It's ten past four."))
      continuation.yield(.done(.completed))
      continuation.finish()
    }
    await rig.conversation.wake()
    rig.say("What time is it?")
    await rig.until("the answer") { rig.voice.text == "It's ten past four." }
    // The answer's audio and nothing after it.
    let spoken = rig.voice.all.reduce(0) { $0 + ToneVoice.samples(for: $1) }
    await rig.until("the answer's audio") { rig.playback.queued == spoken }
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.playback.queued == spoken)
    await rig.close()
  }

  @Test func aLongAnswerAfterAToolIsSaidAsItComes() async {
    let answer = String(repeating: "This page lists the week's train times and prices. ", count: 4)
    let rig = Rig { _, continuation in
      let call = ToolCall(id: "1", name: "ui_snapshot", arguments: [:])
      continuation.yield(.toolStarted(call, summary: "Looking"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.words(answer))
    }
    await rig.conversation.wake()
    rig.say("What's on this page?")
    // The brain hasn't finished, but the answer is too long to be talk between steps.
    await rig.until("the answer") { rig.voice.text.contains("train times") }
    await rig.until("the answer line") { rig.lineTexts.last?.hasPrefix("This page lists") == true }
    await rig.close()
  }

  @Test func aCutInWhileWordsAreHeldSaysTheyWereNotHeard() async {
    let rig = Rig { input, continuation in
      guard input.text == "What's on this page?" else {
        continuation.yield(.done(.completed))
        continuation.finish()
        return
      }
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "ui_snapshot", arguments: [:]), summary: "Looking"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.words("A short answer, still held."))
    }
    await rig.conversation.wake()
    rig.say("What's on this page?")
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Looking")) }
    try? await Task.sleep(for: .milliseconds(30))
    rig.say("Never mind")
    await rig.until("the second turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.inputs[1].note?.contains("cut in before hearing any of your last reply") == true)
    #expect(!rig.voice.text.contains("held"))
    await rig.close()
  }

  @Test func aRefusalDropsHeldWords() async {
    let rig = Rig { _, continuation in
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "open", arguments: [:]), summary: "Opening"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.words("Half a thought"))
      continuation.yield(.done(.refused))
      continuation.finish()
    }
    await rig.conversation.wake()
    rig.say("Do the thing")
    await rig.until("the refusal") { rig.voice.text == TalkWords.refused }
    await rig.until("the refusal line") { rig.lineTexts.last == TalkWords.refused }
    await rig.close()
  }

  @Test func sleepStopsSpeechAndTheBrainAtOnce() async {
    let rig = Rig { _, continuation in
      continuation.yield(.words("A long answer that keeps going and going. It has a second sentence that "))
    }
    await rig.conversation.wake()
    rig.say("Talk to me")
    await rig.until("speaking") { rig.phases.last == .speaking }
    await rig.conversation.sleep()
    await rig.until("idle") { rig.phases.last == .idle }
    #expect(!rig.playback.isPlaying)
    await rig.until("the interrupt") { rig.brain.interrupts == 1 }

    // Nothing heard while asleep reaches the brain.
    rig.say("Hello?")
    try? await Task.sleep(for: .milliseconds(50))
    #expect(rig.brain.inputs.count == 1)
    await rig.close()
  }

  @Test func anIdleSessionAsksToSleep() async {
    var timing = Conversation.Timing()
    timing.idleAfter = .milliseconds(30)
    let rig = Rig(timing: timing, script: FakeBrain.replying("Hi."))
    await rig.conversation.wake()
    rig.say("Hello")
    // The idle that counts is the one after the reply: under load, the one from the wake can come first.
    await rig.until("idle after the reply") {
      let updates = rig.updates
      let reply = updates.firstIndex {
        if case .line(let line) = $0 { line.source == .sosia && line.text == "Hi." } else { false }
      }
      guard let reply else { return false }
      return updates[reply...].contains(.idle)
    }
    #expect(rig.phases.last == .listening)
    await rig.close()
  }

  @Test func speechThatIsIgnoredGoesBackToListening() async {
    let rig = Rig(script: FakeBrain.replying("Hi."))
    await rig.conversation.wake()
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.speechIgnored(atMs: 0))
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.turnEnded(atMs: 0, text: "  ", reason: .silence))
    await rig.until("two hearing spells") { rig.phases.count == 5 }
    #expect(rig.phases == [.listening, .hearing, .listening, .hearing, .listening])
    #expect(rig.brain.inputs.isEmpty)
    await rig.close()
  }

  @Test func theUsersLineUpdatesInPlaceAndTheReplyHasItsOwn() async {
    let rig = Rig(script: FakeBrain.replying("It's ", "noon."))
    await rig.conversation.wake()
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "What time", ms: 1))
    rig.listen.yield(.words(atMs: 0, text: "What time is it", ms: 1))
    rig.listen.yield(.turnEnded(atMs: 0, text: "What time is it", reason: .smartTurn))
    await rig.until("the reply to play out") { rig.phases.last == .listening && rig.phases.contains(.speaking) }

    let mine = rig.lines.filter { $0.source == .you }
    #expect(Set(mine.map(\.id)).count == 1)
    #expect(mine.first?.provisionalWords == 2)
    #expect(mine.last == TranscriptLine(id: mine[0].id, source: .you, text: "What time is it"))
    let replies = rig.lines.filter { $0.source == .sosia }
    #expect(Set(replies.map(\.id)).count == 1)
    #expect(replies.first?.id != mine.first?.id)
    #expect(replies.last?.text == "It's noon.")
    await rig.close()
  }

  @Test func aCoughsLineIsDropped() async {
    let rig = Rig(script: FakeBrain.replying("Hi."))
    await rig.conversation.wake()
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "Hm", ms: 1))
    rig.listen.yield(.speechIgnored(atMs: 0))
    await rig.until("the line to go") { !rig.dropped.isEmpty }
    #expect(rig.dropped == rig.lines.map(\.id))
    #expect(rig.brain.inputs.isEmpty)
    await rig.close()
  }
}

// MARK: - Steering (plan 17)

@Suite(.timeLimit(.minutes(1)))
struct SteeringTests {
  /// A gate that confirms a turn at once, so speech after a step is mid-task.
  static func quickGate() -> TurnGate { TurnGate(timing: TurnGate.Timing(settle: .zero, poll: .milliseconds(5))) }

  /// A task that runs a step and never finishes.
  static let task: FakeBrain.Script = { input, continuation in
    guard input.text == "Write an email" else { return }
    continuation.yield(.toolStarted(ToolCall(id: "1", name: "type", arguments: [:]), summary: "Typing"))
  }

  static func working(_ rig: Rig) async {
    await rig.conversation.wake()
    rig.say("Write an email")
    await rig.until("the step") { rig.updates.contains(.phase(.working, step: "Typing")) }
  }

  @Test func wordsMidTaskSteerItWithoutStoppingIt() async {
    let rig = Rig(gate: Self.quickGate(), script: Self.task)
    await Self.working(rig)
    rig.say("Actually make the subject Lunch")
    await rig.until("the steer") { rig.brain.steers.count == 1 }
    #expect(rig.brain.steers.first?.text == "Actually make the subject Lunch")
    #expect(rig.brain.steers.first?.note?.contains(TalkWords.steerNote) == true)
    #expect(rig.brain.interrupts == 0)
    #expect(rig.brain.inputs.count == 1)
    await rig.until("back to work") { rig.phases.last == .working }
    #expect(rig.lineTexts.contains("Actually make the subject Lunch"))
    // The turn still stands: its tools may act.
    #expect(rig.gate.isConfirmed)
    await rig.close()
  }

  @Test func speakingEndsAWaitForTheUser() async {
    let spoke = Seen()
    let rig = Rig(gate: Self.quickGate(), onUserSpoke: { spoke.add("spoke") }, script: Self.task)
    await Self.working(rig)
    // The turn's own words count: a wait from an earlier turn ends when a new one starts.
    #expect(spoke.all == ["spoke"])
    rig.say("Actually make the subject Lunch")
    await rig.until("the steer") { rig.brain.steers.count == 1 }
    await rig.until("the wait told") { spoke.all.count == 2 }
    await rig.close()
  }

  @Test func goFasterMidTaskChangesThePaceAndCutsNothing() async {
    let pace = PaceSetting()
    let rig = Rig(gate: Self.quickGate(), pace: pace, script: Self.task)
    await Self.working(rig)
    rig.say("Go faster, please")
    await rig.until("the pace") { pace.current == .quick }
    try? await Task.sleep(for: .milliseconds(50))
    #expect(rig.brain.interrupts == 0)
    #expect(rig.brain.inputs.count == 1)
    #expect(rig.brain.steers.isEmpty)
    #expect(rig.gate.isConfirmed)
    await rig.until("back to work") { rig.phases.last == .working }
    await rig.close()
  }

  @Test func aPacePhraseWithNothingUnderWayKnocks() async {
    let pace = PaceSetting()
    let rig = Rig(pace: pace) { _, _ in }
    await rig.conversation.wake()
    rig.say("Slow down")
    rig.say("Fastest")
    await rig.until("the pace") { pace.current == .fastest }
    await rig.until("the knock") { rig.playback.queued >= Cue.done.samples.count }
    #expect(rig.brain.inputs.isEmpty)
    await rig.close()
  }

  @Test(arguments: ["Stop.", "Stop, please", "never mind", "Hold on!"])
  func aStopMidTaskStillStopsIt(said: String) async {
    let rig = Rig(gate: Self.quickGate(), script: Self.task)
    await Self.working(rig)
    rig.say(said)
    await rig.until("the interrupt") { rig.brain.interrupts == 1 }
    await rig.until("the new turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.steers.isEmpty)
    await rig.close()
  }

  @Test func wordsBeforeTheTurnIsConfirmedStillSupersedeIt() async {
    let rig = Rig(gate: ConversationTests.slowGate(), script: Self.task)
    await Self.working(rig)
    rig.say("and copy Sam")
    await rig.until("the new turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.steers.isEmpty)
    await rig.close()
  }

  @Test func wordsBeforeAnyStepStillSupersede() async {
    let rig = Rig(gate: Self.quickGate()) { _, _ in }
    await rig.conversation.wake()
    rig.say("Write an email")
    await rig.until("working") { rig.phases.last == .working }
    try? await Task.sleep(for: .milliseconds(20))
    rig.say("to Sam")
    await rig.until("the new turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.steers.isEmpty)
    await rig.close()
  }

  @Test func aSteerTheBrainCantTakeStartsATurn() async {
    let rig = Rig(gate: Self.quickGate(), takesSteers: false, script: Self.task)
    await Self.working(rig)
    rig.say("Make it blue")
    await rig.until("the new turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.inputs.last?.text == "Make it blue")
    await rig.close()
  }

  @Test func speechWhileAConfirmWaitsIsStillNotAnAnswerOrASteer() async {
    let rig = Rig(gate: Self.quickGate(), script: Self.task)
    await Self.working(rig)
    await rig.conversation.confirm(pending: "Send the email")
    rig.say("Yes, send it")
    await rig.until("the reminder") { rig.voice.text.contains("Press Return") }
    #expect(rig.brain.steers.isEmpty)
    #expect(rig.brain.inputs.count == 1)
    #expect(rig.brain.interrupts == 0)
    await rig.close()
  }

  @Test func talkingOverSpeechMidTaskStopsTheSpeechButNotTheWork() async {
    let long =
      "First, here is a sentence you will hear. Second, here is another one that goes on for a while longer. "
      + "Third, this one is never heard at all because you cut in."
    let rig = Rig(gate: Self.quickGate(), speakerPause: .milliseconds(40)) { input, continuation in
      guard input.text == "Write an email" else { return }
      continuation.yield(.words(long))
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "type", arguments: [:]), summary: "Typing"))
    }
    await rig.conversation.wake()
    rig.say("Write an email")
    await rig.until("the first chunk to play") { rig.voice.all.count >= 2 && rig.playback.played > 2_400 * 9 }
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.interrupted(atMs: 0))
    await rig.until("the speech to stop") { !rig.playback.isPlaying }
    #expect(rig.brain.interrupts == 0)
    rig.listen.yield(.turnEnded(atMs: 0, text: "Make the subject Lunch", reason: .smartTurn))
    await rig.until("the steer") { rig.brain.steers.count == 1 }
    let note = rig.brain.steers.first?.note ?? ""
    #expect(note.contains("The user cut in. They heard your last reply up to: \"First, here is a sentence"))
    #expect(!note.contains("Third"))
    #expect(rig.brain.interrupts == 0)
    #expect(rig.brain.inputs.count == 1)
    await rig.close()
  }
}

@Suite struct SteerWordsTests {
  @Test(arguments: [
    "stop", "Stop!", "Stop, please.", "um, stop", "no, stop", "Stop stop", "Never mind", "Wait.", "hold on",
    "Cancel that", "Sosia, stop.", "Soja stop", "Hey Sosia, please stop", "Can you stop?", "Okay, that’s enough.",
    "Stop the story.", "stop talking", "Stop it! Stop it!", "just a second", "No. Stop. Please stop.",
  ])
  func stopsAreStops(said: String) {
    #expect(SteerWords.isStop(said))
  }

  @Test(arguments: [
    "", "Actually make it blue", "wait, make it blue", "stop at the second one", "don't stop", "please",
    "stop the music", "second", "can you", "Sosia", "the bus stop", "stop the story there and draw a cat",
  ])
  func anythingElseSteers(said: String) {
    #expect(!SteerWords.isStop(said))
  }

  @Test(arguments: [
    ("faster", Pace.Change.up), ("Go faster, please!", .up), ("um speed up", .up), ("Fastest.", .to(.fastest)),
    ("as fast as you can", .to(.fastest)), ("slow down", .down), ("Slower", .down), ("normal speed", .to(.steady)),
  ])
  func pacePhrasesSaidAloneChangeThePace(said: String, change: Pace.Change) {
    #expect(SteerWords.pace(said) == change)
  }

  @Test(arguments: [
    "Can you go faster on the second part?", "faster than that car", "slow down the video", "make it faster",
    "type faster", "",
  ])
  func lookAlikesAreNotPacePhrases(said: String) {
    #expect(SteerWords.pace(said) == nil)
  }
}

@Suite struct TalkWordsTests {
  @Test func progressKeepsNamesAndAcronyms() {
    #expect(TalkWords.progress(step: "Opening Mail") == "Still opening Mail.")
    #expect(TalkWords.progress(step: "PDF export") == "Still PDF export.")
    #expect(TalkWords.progress(step: nil) == "Still working on it.")
  }

  @Test func theCutOffNoteQuotesTheLastWordsHeard() {
    let heard = (1...30).map { "w\($0)" }.joined(separator: " ")
    let note = TalkWords.cutOff(heard: heard, unheard: true)
    #expect(
      note
        == "The user cut in. They heard your last reply up to: \"…w11 w12 w13 w14 w15 w16 w17 w18 w19 w20 w21 w22 w23 w24 w25 w26 w27 w28 w29 w30\". They didn't hear the rest."
    )
    #expect(TalkWords.cutOff(heard: heard, unheard: false) == nil)
  }

  @Test func theTranscriptDropsOldLinesFirst() {
    var transcript = Transcript()
    transcript.user(String(repeating: "a", count: Transcript.limit - 1_000))
    transcript.sosia("short")
    transcript.user(String(repeating: "b", count: 2_000))
    #expect(transcript.recap?.hasPrefix("You: short") == true)
    transcript.sosia("")
    #expect(transcript.recap?.hasSuffix("b") == true)
  }

  @Test func aReplyIsHeardChunkByChunk() {
    var reply = HeardReply()
    reply.queued("One.", mark: 100)
    reply.queued("Two.", mark: 200)
    #expect(reply.heard(played: 150) == "One.")
    #expect(reply.unheard(played: 250))
    reply.finished(mark: 200)
    #expect(!reply.unheard(played: 200))
    #expect(reply.heard(played: 200) == "One. Two.")
  }
}

struct NarrationTests {
  @Test func wordsBeforeAnyToolGoOutAtOnce() {
    var narration = Narration()
    #expect(narration.words("Opening Notes.", after: "") == "Opening Notes.")
  }

  @Test func theNextToolDropsWhatWasHeldAndTheEndLetsItGo() {
    var narration = Narration()
    narration.toolStarted()
    #expect(narration.words("The list spans e4 to e9.", after: "Opening.") == nil)
    narration.toolStarted()
    #expect(narration.held.isEmpty)
    #expect(narration.words("Done.", after: "Opening.") == nil)
    #expect(narration.end() == " Done.")
    #expect(narration.end().isEmpty)
  }

  @Test func afterASteerTheAnswerIsSaidAndTheNextToolHoldsAgain() {
    var narration = Narration()
    narration.toolStarted()
    #expect(narration.words("Typing the body.", after: "") == nil)
    narration.steered()
    #expect(narration.held.isEmpty)
    #expect(narration.words("It's three o'clock.", after: "") == "It's three o'clock.")
    narration.toolStarted()
    #expect(narration.words("Now the subject.", after: "") == nil)
  }

  @Test func heldWordsPastTheLimitGoOutAndTheRestFollowsAtOnce() {
    var narration = Narration()
    narration.toolStarted()
    let part = String(repeating: "word ", count: 20)
    #expect(narration.words(part, after: "") == nil)
    #expect(narration.words(part, after: "") == part + part)
    #expect(narration.words("more", after: part + part) == "more")
  }

  @Test func aSpaceFollowsSosiasOwnWordsOnlyWhenNeeded() {
    var narration = Narration()
    narration.sosiaSpoke()
    #expect(narration.words("Sure.", after: "Still working on it.") == " Sure.")
    #expect(narration.words("Next", after: "Still working on it. Sure.") == "Next")
    narration.sosiaSpoke()
    #expect(narration.words(" Already spaced", after: "Done.") == " Already spaced")
  }
}

/// Quiet replies (docs/research/quiet-replies.md §1): a turn that did something and said nothing ends with a knock.
@Suite struct QuietReplyTests {
  @Test func onlyAFinishedSilentTurnWhoseLastStepWasDoneKnocks() {
    #expect(Conversation.knocks(.completed, brainSpoke: false, lastStepDone: true))
    #expect(!Conversation.knocks(.completed, brainSpoke: true, lastStepDone: true))
    #expect(!Conversation.knocks(.completed, brainSpoke: false, lastStepDone: false))
    #expect(!Conversation.knocks(.interrupted, brainSpoke: false, lastStepDone: true))
    #expect(!Conversation.knocks(.refused, brainSpoke: false, lastStepDone: true))
  }
}

/// ReplyMode shown on screen instead of spoken (plan 19).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OnScreenReplyTests {
  @Test func anAnswerIsShownNotSaidAndTheNoteSaysSo() async {
    let rig = Rig(replies: ReplyModeSetting(.onScreen), script: FakeBrain.replying("It's ", "noon."))
    await rig.conversation.wake()
    rig.say("What time is it")
    await rig.until("the reply to end") { rig.phases.last == .listening && rig.phases.contains(.working) }
    #expect(rig.reply == "It's noon.")
    #expect(rig.lineTexts.last == "It's noon.")
    #expect(rig.brain.inputs.first?.note == TalkWords.screenNote)
    try? await Task.sleep(for: .milliseconds(50))
    #expect(rig.voice.all.isEmpty)
    #expect(rig.playback.queued == 0)
    // Shown, never "Speaking".
    #expect(!rig.phases.contains(.speaking))
    await rig.close()
  }

  @Test func aStepDoneInSilenceStillKnocks() async {
    let rig = Rig(replies: ReplyModeSetting(.onScreen)) { _, continuation in
      let call = ToolCall(id: "1", name: "open", arguments: [:])
      continuation.yield(.toolStarted(call, summary: "Opening Notes"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.done(.completed))
      continuation.finish()
    }
    await rig.conversation.wake()
    rig.say("Open Notes")
    await rig.until("the knock") { rig.playback.queued == Cue.done.samples.count }
    #expect(rig.voice.all.isEmpty)
    await rig.close()
  }

  @Test func aFailureIsShown() async {
    let rig = Rig(replies: ReplyModeSetting(.onScreen)) { _, continuation in
      continuation.yield(.done(.failed("I can't reach Claude.")))
      continuation.finish()
    }
    await rig.conversation.wake()
    rig.say("Hello")
    await rig.until("the failure") { rig.reply == "I can't reach Claude." }
    #expect(rig.voice.all.isEmpty)
    await rig.close()
  }

  @Test func theReplyStaysForItsReadingTimeThenGoes() async {
    var timing = Conversation.Timing()
    timing.readingTime = { _ in .milliseconds(600) }
    let rig = Rig(timing: timing, replies: ReplyModeSetting(.onScreen), script: FakeBrain.replying("Noon."))
    await rig.conversation.wake()
    rig.say("What time is it")
    await rig.until("the reply to end") { rig.phases.last == .listening && rig.phases.contains(.working) }
    #expect(rig.reply == "Noon.")
    await rig.until("the reply to go") { rig.replies.last == .some(nil) }
    await rig.close()
  }

  /// A question waits on screen for the answer: it isn't timed out (plan 22).
  @Test func aQuestionStaysUntilTheUserSpeaks() async {
    var timing = Conversation.Timing()
    timing.readingTime = { _ in .milliseconds(50) }
    let rig = Rig(timing: timing, replies: ReplyModeSetting(.onScreen), script: FakeBrain.replying("Start a new one?"))
    await rig.conversation.wake()
    rig.say("Is the game over")
    await rig.until("the reply to end") { rig.phases.last == .listening && rig.phases.contains(.working) }
    try? await Task.sleep(for: .milliseconds(250))
    #expect(rig.reply == "Start a new one?")
    await rig.close()
  }

  /// Noise that cut in over a question doesn't answer it: the question comes back (plan 22's review).
  @Test func aQuestionComesBackWhenTheSpeechCameToNothing() async {
    let rig = Rig(replies: ReplyModeSetting(.onScreen), script: FakeBrain.replying("Start a new one?"))
    await rig.conversation.wake()
    rig.say("Is the game over")
    await rig.until("the reply to end") { rig.phases.last == .listening && rig.phases.contains(.working) }
    await rig.until("the question") { rig.reply == "Start a new one?" }
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "um", ms: 1))
    rig.listen.yield(.speechIgnored(atMs: 0))
    await rig.until("the question again") {
      rig.replies.filter { $0?.asks == true }.count == 2
    }
    await rig.close()
  }

  /// Plan 56: a notice has its own place, so it neither hides the reply nor brings it back.
  @Test func aNoticeLeavesTheReplyAlone() async {
    var timing = Conversation.Timing()
    timing.readingTime = { _ in .milliseconds(1500) }
    let rig = Rig(timing: timing, replies: ReplyModeSetting(.onScreen), script: FakeBrain.replying("Noon."))
    await rig.conversation.wake()
    rig.say("What time is it")
    await rig.until("the reply to end") { rig.phases.last == .listening && rig.phases.contains(.working) }
    let before = rig.replies.count
    await rig.conversation.notice("Audio stopped.")
    await rig.until("the notice") { rig.notices.last == "Audio stopped." }
    #expect(rig.reply == "Noon.")
    await rig.until("the reply to go") { rig.replies.last == .some(nil) }
    // It goes once; the notice stays.
    #expect(rig.replies.count == before + 1)
    #expect(rig.notices.last == "Audio stopped.")
    await rig.close()
  }

  /// The owner's report: a message said early in a long job came back with every step that used the pointer.
  @Test func aMessageShowsOnceHoweverManyStepsFollow() async {
    var timing = Conversation.Timing()
    timing.readingTime = { _ in .milliseconds(60) }
    let go = AsyncStream.makeStream(of: Void.self)
    let rig = Rig(timing: timing, replies: ReplyModeSetting(.onScreen)) { _, continuation in
      continuation.yield(.words("I'll draw it now."))
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "click", arguments: [:]), summary: "Drawing"))
      Task {
        for await _ in go.stream {}
        continuation.yield(.toolFinished(id: "1", ok: true))
        continuation.yield(.done(.completed))
        continuation.finish()
      }
    }
    await rig.conversation.wake()
    rig.say("Draw a house")
    await rig.until("the message") { rig.replies.contains { $0?.isDone == true } }
    // It has its reading time and goes while Sosia still works.
    await rig.until("the message to go") { rig.replies.last == .some(nil) }
    #expect(rig.phases.last == .working)
    for _ in 0..<4 {
      await rig.conversation.usingPointer()
      try? await Task.sleep(for: .milliseconds(90))
    }
    // The pointer's notice is said once a turn, and goes by itself.
    #expect(rig.notices.filter { $0 == TalkWords.usingPointer }.count == 1)
    #expect(rig.notices.last == .some(nil))
    go.continuation.finish()
    await rig.until("the end") { rig.phases.last == .listening }
    #expect(rig.replies.last == .some(nil))
    #expect(Set(rig.replies.compactMap { $0?.id }).count == 1)
    #expect(rig.updates.filter { $0 == .announce("I'll draw it now.") }.count == 1)
    await rig.close()
  }

  /// Words said before a mark and two waits stay up through both, however short their reading time.
  @Test func wordsStayThroughAMarkAndEveryWaitAfterIt() async {
    var timing = Conversation.Timing()
    timing.readingTime = { _ in .milliseconds(80) }
    let go = AsyncStream.makeStream(of: Void.self)
    let rig = Rig(timing: timing, replies: ReplyModeSetting(.onScreen)) { _, continuation in
      func wait(_ id: String) {
        continuation.yield(
          .toolStarted(ToolCall(id: id, name: SosiaToolHost.waitTool, arguments: [:]), summary: "Your turn"))
      }
      continuation.yield(.words("Open the File menu."))
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "highlight", arguments: [:]), summary: "Pointing"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      wait("2")
      Task {
        try? await Task.sleep(for: .milliseconds(200))
        continuation.yield(.toolFinished(id: "2", ok: true))
        wait("3")
        for await _ in go.stream {}
        continuation.yield(.toolFinished(id: "3", ok: true))
      }
    }
    await rig.conversation.wake()
    rig.say("Show me")
    await rig.until("the words") { rig.replies.contains { $0?.isDone == true } }
    try? await Task.sleep(for: .milliseconds(500))
    #expect(rig.reply == "Open the File menu.")
    go.continuation.finish()
    await rig.until("the words to go") { rig.replies.last == .some(nil) }
    await rig.close()
  }

  /// A notice that goes by itself gives way to the one it covered.
  @Test func aStandingNoticeComesBackAfterThePointers() async {
    var timing = Conversation.Timing()
    timing.readingTime = { _ in .milliseconds(40) }
    let rig = Rig(timing: timing, replies: ReplyModeSetting(.onScreen), script: FakeBrain.replying("Noon."))
    await rig.conversation.wake()
    await rig.conversation.notice("Audio stopped.")
    await rig.conversation.usingPointer()
    // Read from the record: the pointer's notice is up too briefly to be sure of seeing it.
    let shown = ["Audio stopped.", TalkWords.usingPointer, "Audio stopped."]
    await rig.until("the first notice again") { rig.notices.compactMap(\.self).suffix(3) == shown[...] }
    // With no turn, a second step soon after says nothing.
    await rig.conversation.usingPointer()
    try? await Task.sleep(for: .milliseconds(60))
    #expect(rig.notices.filter { $0 == TalkWords.usingPointer }.count == 1)
    await rig.close()
  }

  /// Words that go with the owner's own step stay until the step is over.
  @Test func wordsBeforeAWaitStayUntilItEnds() async {
    var timing = Conversation.Timing()
    timing.readingTime = { _ in .milliseconds(50) }
    let go = AsyncStream.makeStream(of: Void.self)
    let rig = Rig(timing: timing, replies: ReplyModeSetting(.onScreen)) { _, continuation in
      continuation.yield(.words("Click New."))
      continuation.yield(
        .toolStarted(ToolCall(id: "1", name: SosiaToolHost.waitTool, arguments: [:]), summary: "Your turn"))
      Task {
        for await _ in go.stream {}
        continuation.yield(.toolFinished(id: "1", ok: true))
      }
    }
    await rig.conversation.wake()
    rig.say("Show me")
    await rig.until("the words") { rig.replies.contains { $0?.isDone == true } }
    try? await Task.sleep(for: .milliseconds(200))
    #expect(rig.reply == "Click New.")
    go.continuation.finish()
    await rig.until("the words to go") { rig.replies.last == .some(nil) }
    await rig.close()
  }

  @Test func theWordsStreamIntoTheNote() async {
    let rig = Rig(replies: ReplyModeSetting(.onScreen), script: FakeBrain.replying("It's ", "noon."))
    await rig.conversation.wake()
    rig.say("What time is it")
    await rig.until("the whole answer") { rig.reply == "It's noon." }
    #expect(rig.replies.contains { $0?.text == "It's" })
    await rig.close()
  }

  @Test func eachMessageIsItsOwn() async {
    let rig = Rig(replies: ReplyModeSetting(.onScreen)) { _, continuation in
      continuation.yield(.words("Opening Notes."))
      let call = ToolCall(id: "1", name: "open", arguments: [:])
      continuation.yield(.toolStarted(call, summary: "Opening Notes"))
      continuation.yield(.toolFinished(id: "1", ok: true))
      continuation.yield(.words("It's open."))
      continuation.yield(.done(.completed))
      continuation.finish()
    }
    await rig.conversation.wake()
    rig.say("Open Notes")
    await rig.until("the last message") { rig.reply == "It's open." }
    let first = rig.replies.first { $0?.text == "Opening Notes." }
    #expect(first??.id != rig.replies.last??.id)
    await rig.close()
  }

  @Test func theConfirmLineIsShownNotSaid() async {
    let rig = Rig(replies: ReplyModeSetting(.onScreen)) { _, continuation in
      continuation.yield(.words("Ready to send."))  // Never completes: waiting at the confirm row.
    }
    await rig.conversation.wake()
    rig.say("Send it")
    await rig.until("the words") { rig.reply == "Ready to send." }
    await rig.conversation.confirm(pending: "Send the reply")
    await rig.until("the confirm line") { rig.reply == TalkWords.confirmByKey }
    #expect(rig.voice.all.isEmpty)
    await rig.close()
  }

  @Test func aWordSaidWhileTheAnswerShowsIsLetGo() async {
    let rig = Rig(replies: ReplyModeSetting(.onScreen)) { input, continuation in
      if input.text == "Tell me" { continuation.yield(.words("Here is the answer.")) }
    }
    await rig.conversation.wake()
    rig.say("Tell me")
    await rig.until("the answer") { rig.reply == "Here is the answer." }
    rig.say("ok")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.inputs.count == 1)
    #expect(rig.brain.interrupts == 0)
    // Two words are a turn, as over the voice.
    rig.say("Thanks, stop")
    await rig.until("the new turn") { rig.brain.inputs.count == 2 }
    await rig.close()
  }

  @Test func switchingBackSpeaksAgainFromTheNextWords() async {
    let replies = ReplyModeSetting(.onScreen)
    let rig = Rig(replies: replies, script: FakeBrain.replying("Hello."))
    await rig.conversation.wake()
    rig.say("Hi")
    await rig.until("the first reply") { rig.reply == "Hello." && rig.phases.last == .listening }
    #expect(rig.voice.all.isEmpty)
    replies.set(.spoken)
    rig.say("Hi again")
    await rig.until("the spoken reply") { rig.voice.all == ["Hello."] }
    #expect(rig.brain.inputs.last?.note == TalkWords.voiceNote)
    await rig.close()
  }
}

@Suite struct ReplyModeTests {
  @Test func theReadingTimeGrowsWithTheWordsUpToACap() {
    #expect(ReplyMode.readingTime("") == .seconds(4))
    #expect(ReplyMode.readingTime(String(repeating: "a", count: 50)) == .seconds(7))
    #expect(ReplyMode.readingTime(String(repeating: "a", count: 1_000)) == .seconds(30))
  }

  @Test func eachModeAskedForIsSavedAndAResetIsNot() {
    let saved = Mutex<[ReplyMode]>([])
    let replies = ReplyModeSetting { mode in saved.withLock { $0.append(mode) } }
    replies.set(.onScreen)
    // Asked for again: saved again, as the settings window may have saved another mode meanwhile.
    replies.set(.onScreen)
    #expect(replies.current == .onScreen)
    replies.reset(to: .spoken)
    #expect(replies.current == .spoken)
    #expect(saved.withLock { $0 } == [.onScreen, .onScreen])
  }

  @Test func aTypedQuestionIsAnsweredOnScreenUntilTheOwnerSpeaks() {
    let saved = Mutex<[ReplyMode]>([])
    let shown = Mutex<[ReplyMode]>([])
    let replies = ReplyModeSetting(
      saved: { mode in saved.withLock { $0.append(mode) } }, shown: { mode in shown.withLock { $0.append(mode) } })
    replies.answer(typed: true)
    replies.answer(typed: true)
    #expect(replies.current == .onScreen)
    replies.answer(typed: false)
    #expect(replies.current == .spoken)
    #expect(shown.withLock { $0 } == [.onScreen, .spoken])
    #expect(saved.withLock { $0 }.isEmpty)
  }
}
