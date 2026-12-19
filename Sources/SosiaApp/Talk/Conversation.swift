import AudioIO
import Brain
import Foundation
import Listener
import Overlay
import Speaker
import os

/// The talk loop (docs/plan/05-talk-loop.md): what the listener hears becomes a turn for the brain, the brain's
/// words go to the speaker, and talking over Sosia stops it at once. It drives the overlay through `updates` and
/// holds no audio itself: the listener's events come in through `run`, and the microphone is the app's.
///
/// It lives as long as the app. `wake` and `sleep` start and end a spoken session; the brain keeps the
/// conversation across them.
actor Conversation {
  struct Timing: Sendable {
    /// Quiet while working before a progress line, and the most of them a turn (Spark's voice design).
    var progressAfter: Duration = .seconds(12)
    var progressLimit = 3
    /// Retries with nothing said before the slow words (docs/research/claude-code-brain.md §5.2).
    var slowAfter: Duration = .seconds(4)
    /// Nothing said by either side after the last reply: the session ends.
    var idleAfter: Duration = .seconds(30)
  }

  enum Update: Sendable, Equatable {
    case phase(OverlayPhase, step: String?)
    /// A transcript line, new or updated by its id: the user's words as they are heard, or Sosia's as they are
    /// said (docs/research/draw-write-transcript.md §6). Holds what was said: never log it.
    case line(TranscriptLine)
    /// Speech that came to nothing: its line goes.
    case dropLine(Int)
    /// Shown on the island, not spoken: a plan warning, or audio that stopped. Nil clears it.
    case notice(String?)
    /// The session has been idle for `idleAfter`: the app should sleep.
    case idle
  }

  nonisolated let updates: AsyncStream<Update>
  private let sink: AsyncStream<Update>.Continuation
  private let brain: any Brain
  private let speaker: SpeakQueue
  private let playback: Playback
  private let timing: Timing
  private let heard: SpokenWords
  /// Called as each of the user's turns starts: a halt from the turn before is lifted.
  /// A new turn (not a steer) begins: returns a note for it, if there is one, such as a checklist left open.
  private let onTurn: @Sendable () -> String?
  /// How fast steps go: a spoken "go faster" changes it at once (plan 18).
  private let pace: PaceSetting
  /// Called with the user's words so far as they come, to prepare while they talk. Never log them.
  private let onHearing: @Sendable (String) -> Void
  /// Early start: the turn is sent at once, but its acting tools wait until it is confirmed (SPEC §9).
  private let gate: TurnGate
  /// Where each turn's stage times go; nil writes none.
  private let timingLog: TimingLog?
  private static let log = Logger(subsystem: "app.sosia", category: "conversation")
  private let signposter = OSSignposter(subsystem: "app.sosia", category: "turn")

  private var awake = false
  /// The user is talking: from speech starting until the turn ends, or the speech is ignored.
  private var userSpeaking = false
  private var userWords = ""
  /// The summary of the step waiting for Return or Esc. While it waits, speech can't approve it or start a turn
  /// (SPEC §11: never by voice).
  private var confirming: String?
  /// The listener's last "speech stopped", in its audio milliseconds, to date the end of the user's words.
  private var speechStoppedMs: Int64?
  /// When Sosia last woke (seconds since 1970): the timing lines of one session share it.
  private var session = 0
  /// The current reply's stage times and its signpost interval.
  private var turnTiming: TurnTiming?
  private var interval: OSSignpostIntervalState?

  /// Bumped by every turn and every stop, so work begun for an older one can tell. The brain's events carry it.
  private var turns = 0
  /// The speaker's reply for the current turn; its speaker events carry it. Talking over Sosia mid-task starts a
  /// new one for the same turn (plan 17).
  private var reply = 0
  /// A reply is under way: the brain is working on it or its audio hasn't all played.
  private var replyActive = false
  private var brainDone = true
  /// The reply's audio has started, and no tool has run since.
  private var talking = false
  /// The reply's audio has started or a tool has run: from then on, only an interruption or a new turn stops it.
  private var begun = false
  /// A tool has run this turn: the brain is at work on a task, so the user's words steer it (plan 17).
  private var acting = false
  /// What the reply would have said while it's held: the user spoke again before hearing any of it. A turn with
  /// words drops it; speech that comes to nothing lets it go on.
  private var held: [Voiced]?
  private var step: String?
  private var chunks = HeardReply()
  private var replyWords = ""
  /// The brain's words between tool calls, held until the next tool drops them or the reply's end lets them go.
  private var narration = Narration()
  private var saidAnything = false
  private var progressSaid = 0
  /// The turn's last step was done: it finished and wasn't declined, blocked or halted. A look before a declined
  /// step doesn't count; a retry that worked does.
  private var lastStepDone = false
  /// The done knock was queued for this reply, so audio still to play may be only the knock.
  private var knocked = false
  /// The brain said a word this turn (not just punctuation or markdown). Sosia's own lines don't count.
  private var brainSpoke = false
  private var quietSince = ContinuousClock.now
  private var retrying = false
  private var slowSaid = false

  private enum Voiced {
    case text(String)
    case cue(Cue)
    case endOfMessage
    case endOfReply
  }

  /// Where the user cut in on the last reply, for the next turn.
  private var cutOffNote: String?
  private var transcript = Transcript()
  /// The last transcript line's id; each utterance and each reply takes the next.
  private var lineSerial = 0
  /// The line of what the user is saying now, and of the reply under way.
  private var userLine: Int?
  /// The user's latest line still in the transcript, so Sosia's next words go under it.
  private var newestUserLine: Int?
  private var replyLine: Int?
  /// Where in the reply's words its current line starts, and how far the words went when last put.
  private var replyLineFrom = 0
  private var replyLineShown = 0
  private var warnedWindows: Set<String> = []
  /// The brain's interrupt, which a new turn waits for, so it can't stop the turn after it.
  private var brainStop: Task<Void, Never>?
  private var turnTask: Task<Void, Never>?
  private var progressTask: Task<Void, Never>?
  private var idleTask: Task<Void, Never>?
  private var shown: Update?

  init(
    brain: any Brain, speaker: SpeakQueue, playback: Playback, heard: SpokenWords = SpokenWords(),
    timing: Timing = Timing(), gate: TurnGate = TurnGate(), timingLog: TimingLog? = nil,
    pace: PaceSetting = PaceSetting(), onTurn: @escaping @Sendable () -> String? = { nil },
    onHearing: @escaping @Sendable (String) -> Void = { _ in }
  ) {
    self.onHearing = onHearing
    self.brain = brain
    self.gate = gate
    self.timingLog = timingLog
    self.heard = heard
    self.onTurn = onTurn
    self.pace = pace
    self.speaker = speaker
    self.playback = playback
    self.timing = timing
    (updates, sink) = AsyncStream.makeStream(of: Update.self)
  }

  /// Takes the listener's events and the speaker's until both end. Run it once.
  func run(listening events: AsyncStream<ListenEvent>) async {
    let speaking = speaker.events
    await withTaskGroup(of: Void.self) { group in
      group.addTask { for await event in speaking { await self.spoke(event) } }
      group.addTask { for await event in events { await self.listened(event) } }
    }
  }

  /// Starts a spoken session: the microphone is the caller's to turn on.
  func wake() {
    guard !awake else { return }
    awake = true
    session = Int(Date().timeIntervalSince1970)
    speechStoppedMs = nil
    userSpeaking = false
    userWords = ""
    sink.yield(.notice(nil))
    publish()
    startIdle()
  }

  /// Ends the session: Stop, Esc-Esc, the shortcut or idle. Speech stops at once and the brain is interrupted,
  /// without asking the model (SPEC §11). Returns whether anything was said to the brain, so the caller knows the
  /// conversation needs a fresh one.
  @discardableResult
  func sleep() async -> Bool {
    guard awake else { return false }
    awake = false
    userSpeaking = false
    idleTask?.cancel()
    await cutReply(.stopped)
    // A turn still waiting for the brain to stop belongs to this session, not the next.
    turns += 1
    // The next wake is a new conversation (SPEC §7.2).
    let talked = transcript.recap != nil
    cutOffNote = nil
    confirming = nil
    heard.clear()
    transcript = Transcript()
    finishUserLine("")
    replyLine = nil
    replyLineFrom = 0
    sink.yield(.notice(nil))
    publish()
    return talked
  }

  /// Shows `text` on the island while awake, without saying it.
  func notice(_ text: String) {
    guard awake else { return }
    sink.yield(.notice(text))
  }

  /// A step is waiting for Return or Esc (`summary`), or no longer is (nil). A new question is said once: the
  /// answer is a key, never a word.
  func confirm(pending summary: String?) async {
    let new = confirming == nil && summary != nil
    confirming = summary
    publish()
    if new, awake, replyActive { await say(TalkWords.confirmByKey, reply: reply) }
  }

  /// The microphone or speakers stopped, or came back.
  func audio(running: Bool) {
    guard awake, !running else { return }
    // Speech under way won't end now: it can't hold the turn's steps.
    gate.speechCameToNothing()
    sink.yield(.notice(TalkWords.audioStopped))
  }

  // MARK: - Listening

  private func listened(_ event: ListenEvent) async {
    guard awake else { return }
    switch event {
    case .speechStarted:
      userSpeaking = true
      idleTask?.cancel()
      // The user went on speaking before hearing anything: the reply may answer half a turn, so it waits. If this
      // speech makes a turn, the turn supersedes it; if it comes to nothing (a cough), the reply goes on.
      if replyActive && !begun && held == nil { held = [] }
      // Until the turn is confirmed, this speech holds its acting tools too.
      if replyActive { gate.speechStarted() }
      publish()
    case .words(_, let text, _):
      userWords = userWords.isEmpty ? text : userWords + " " + text
      onHearing(userWords)
      putUserLine(userWords, provisionalWords: 2)
    case .turnEnded(let atMs, let text, _):
      let arrived = ContinuousClock.now
      let speechEnd = TurnTiming.speechEnd(
        turnEndedArrived: arrived, turnEndedMs: atMs, speechStoppedMs: speechStoppedMs)
      speechStoppedMs = nil
      userSpeaking = false
      userWords = ""
      let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
      finishUserLine(said)
      if confirming != nil {
        // A spoken "yes" is not an answer: say how to answer, and drop the words. The turn they came during stands.
        gate.speechCameToNothing()
        publish()
        if !said.isEmpty, replyActive { await say(TalkWords.confirmByKey, reply: reply) }
        return
      }
      if said.isEmpty {
        gate.speechCameToNothing()
        publish()
        if !replyActive { startIdle() }
        await release()
        return
      }
      // "Go faster" or "slow down" said alone changes the pace now, and nothing is cut: the model hears of it
      // with its next step (plan 18).
      if let change = SteerWords.pace(said) {
        await changePace(change)
        return
      }
      var turnTiming = TurnTiming(speechEnd: speechEnd)
      turnTiming.mark(.turnEnd, at: arrived)
      // Mid-task, words that aren't a stop change the task's course instead of starting over (plan 17).
      if steerable, !SteerWords.isStop(said), await steer(said) { return }
      await startTurn(said, timing: turnTiming)
    case .interrupted:
      // While a step waits for Return, talking can't cancel it: only Esc or Stop can.
      if confirming != nil { return }
      // Stop speaking now; the user's turn goes on and ends as usual. Mid-task the work goes on too: what they say
      // may only change its course.
      if steerable {
        await cutSpeech()
      } else {
        await cutReply(.cutIn)
      }
      userSpeaking = true
      if !userWords.isEmpty { putUserLine(userWords, provisionalWords: 2) }
      publish()
    case .speechIgnored:
      gate.speechCameToNothing()
      speechStoppedMs = nil
      userSpeaking = false
      userWords = ""
      finishUserLine("")
      publish()
      if !replyActive { startIdle() }
      await release()
    case .speechStopped(let atMs):
      speechStoppedMs = atMs
    case .turnDecision:
      break
    }
  }

  // MARK: - Transcript lines

  /// The user's words as they come: the last two may still change, so they show fainter (edge-look.md §1.3).
  private func putUserLine(_ words: String, provisionalWords: Int) {
    let id = userLine ?? nextLine()
    userLine = id
    newestUserLine = id
    sink.yield(.line(TranscriptLine(id: id, source: .you, text: words, provisionalWords: provisionalWords)))
  }

  /// The utterance is over: its line keeps what was said, or goes if nothing was.
  private func finishUserLine(_ said: String) {
    defer { userLine = nil }
    if said.isEmpty {
      if let userLine { sink.yield(.dropLine(userLine)) }
      if newestUserLine == userLine { newestUserLine = nil }
    } else {
      putUserLine(said, provisionalWords: 0)
    }
  }

  /// Sosia's words so far in this reply, all of them. What Sosia says after the user spoke goes on a new line under
  /// theirs, starting where the line above stopped; `inPlace` rewrites the current line instead, as cutting it short
  /// does.
  private func putReplyLine(_ words: String, inPlace: Bool = false) {
    if !inPlace, let reply = replyLine, let mine = newestUserLine, mine > reply {
      replyLine = nil
      replyLineFrom = replyLineShown
    }
    let id = replyLine ?? nextLine()
    replyLine = id
    replyLineShown = words.count
    let own = words.dropFirst(min(replyLineFrom, words.count)).trimmingCharacters(in: .whitespaces)
    // Empty (a cut that kept nothing of this line) drops it.
    sink.yield(.line(TranscriptLine(id: id, source: .sosia, text: own)))
  }

  private func nextLine() -> Int {
    lineSerial += 1
    return lineSerial
  }

  // MARK: - Turns

  private func startTurn(_ text: String, timing turnTiming: TurnTiming) async {
    // A turn while a reply is under way supersedes it, as talking over it would.
    await cutReply(.superseded)
    pace.turnStarted()
    turns += 1
    let mine = turns
    await brainStop?.value
    guard mine == turns, awake else { return }
    let left = onTurn()
    let note = [TalkWords.voiceNote, cutOffNote, left].compactMap { $0 }.joined(separator: "\n")
    cutOffNote = nil
    let recap = transcript.recap
    transcript.user(text)
    heard.add(text)
    let reply = await speaker.beginReply()
    guard mine == turns, awake else { return }
    self.reply = reply
    replyActive = true
    brainDone = false
    talking = false
    begun = false
    acting = false
    step = nil
    chunks = HeardReply()
    replyWords = ""
    narration = Narration()
    saidAnything = false
    progressSaid = 0
    lastStepDone = false
    knocked = false
    brainSpoke = false
    quietSince = .now
    retrying = false
    slowSaid = false
    idleTask?.cancel()
    replyLine = nil
    replyLineFrom = 0
    publish()
    gate.begin()
    self.turnTiming = turnTiming
    mark(.sent)
    interval = signposter.beginInterval("turn", id: signposter.makeSignpostID())
    let events = brain.send(TurnInput(text: text, note: note, recap: recap))
    turnTask = Task { for await event in events { await self.brainSaid(event, turn: mine) } }
    startProgress(reply: reply)
  }

  // MARK: - Steering

  /// Words now would steer the task under way rather than start a new turn: a tool has run, the brain isn't done,
  /// and the turn was confirmed before the user spoke (plan 17). Before that, new words still supersede it, as early
  /// start needs.
  private var steerable: Bool { replyActive && !brainDone && acting && gate.isConfirmed }

  /// Sends the user's words to the brain for its next tool boundary, without stopping the turn. Returns false if
  /// the turn ended meanwhile: the words then start a new one.
  private func steer(_ text: String) async -> Bool {
    let mine = turns
    let note = [TalkWords.voiceNote, TalkWords.steerNote, cutOffNote].compactMap { $0 }.joined(separator: "\n")
    // A takeover's pause isn't lifted here: a step on its way stays checked against it (SPEC §11). The user's next
    // turn lifts it, as before.
    guard await brain.steer(TurnInput(text: text, note: note)), mine == turns, awake, replyActive else { return false }
    Self.log.info("steered")
    cutOffNote = nil
    narration.steered()
    transcript.user(text)
    heard.add(text)
    // The turn stands: its waiting tools go on, and a reply held while the user spoke goes on too.
    gate.speechCameToNothing()
    quietSince = .now
    publish()
    await release()
    return true
  }

  /// A spoken change of pace: the pace changes at once, and a turn under way goes on. With nothing under way, a
  /// knock says it was heard.
  private func changePace(_ change: Pace.Change) async {
    let now = pace.change(change)
    Self.log.info("pace \(now.rawValue, privacy: .public)")
    gate.speechCameToNothing()
    quietSince = .now
    publish()
    if replyActive {
      await release()
      return
    }
    let knock = await speaker.beginReply()
    // Stop, sleep or a new turn may have come while the speaker was asked: then no knock.
    guard awake, !replyActive else { return }
    await speaker.cue(.done, reply: knock)
    await speaker.endOfReply(reply: knock)
    startIdle()
  }

  /// The user talked over Sosia mid-task: the speech stops and the work goes on. What they heard goes with their
  /// words, and what Sosia says next is a new reply for the speaker (plan 17).
  private func cutSpeech() async {
    let (heardWords, unheard) = heardSoFar()
    cutOffNote = TalkWords.cutOff(heard: heardWords, unheard: unheard) ?? cutOffNote
    transcript.sosia(heardWords)
    keepHeardLine(heardWords, unheard: unheard)
    let reply = await speaker.beginReply()
    guard replyActive else { return }
    self.reply = reply
    chunks = HeardReply()
    replyWords = ""
    replyLine = nil
    replyLineFrom = 0
    replyLineShown = 0
    talking = false
    knocked = false
    held = nil
    // The brain finished while the speaker turned over: its end went to the old reply, so the new one ends here.
    if brainDone {
      await voice(.endOfReply, reply: reply)
    } else {
      startProgress(reply: reply)
    }
  }

  /// What of the reply the user has heard, and whether any of it went unsaid. Words still held were never said
  /// either; a knock still playing is not words, so a silent turn wasn't cut off.
  private func heardSoFar() -> (heard: String, unheard: Bool) {
    let played = playback.played
    let heardWords = chunks.heard(played: played)
    let onlyTheKnockLeft = knocked && heardWords == chunks.all
    let unheard = (chunks.unheard(played: played) && !onlyTheKnockLeft) || !narration.held.isEmpty
    return (heardWords, unheard)
  }

  /// The box keeps what the user heard of the reply, not what was never said.
  private func keepHeardLine(_ heardWords: String, unheard: Bool) {
    guard let replyLine else { return }
    if heardWords.isEmpty {
      sink.yield(.dropLine(replyLine))
    } else {
      putReplyLine(heardWords + (unheard ? "…" : ""), inPlace: true)
    }
  }

  // MARK: - The brain's events

  private func brainSaid(_ event: BrainEvent, turn: Int) async {
    guard turn == turns, replyActive else { return }
    let reply = self.reply
    switch event {
    case .words(let text):
      guard let now = narration.words(text, after: replyWords) else { return }
      await sayWords(now, reply: reply)
    case .toolStarted(_, let summary):
      turnTiming?.tools += 1
      acting = true
      mark(.firstTool)
      // Words before the first tool are said now, while it runs (SPEC §9.5); words between tools are not.
      narration.toolStarted()
      await voice(.endOfMessage, reply: reply)
      step = summary
      talking = false
      begun = true
      publish()
    case .toolFinished(_, let ok):
      lastStepDone = ok
    case .usage(let usage):
      guard usage.status == .warning else { return }
      let window = "\(usage.window ?? "")@\(usage.resetsAt?.timeIntervalSince1970 ?? 0)"
      if warnedWindows.insert(window).inserted { sink.yield(.notice(TalkWords.usageWarning(usage))) }
    case .retrying:
      guard !retrying else { return }
      retrying = true
      let wait = timing.slowAfter
      Task {
        try? await Task.sleep(for: wait)
        await self.slowCheck(reply: reply)
      }
    case .done(let end):
      markFirstSeen()
      mark(.done)
      turnTiming?.end = TurnTiming.End(end)
      brainDone = true
      progressTask?.cancel()
      // Held words go out only when the reply finished: a failure or refusal may have cut them short.
      let last = narration.end()
      if end == .completed, !last.isEmpty {
        await sayWords(last, reply: reply)
        guard reply == self.reply, replyActive else { return }
      }
      // Something was done and there is nothing to say: a soft knock says it is done (quiet-replies.md §1).
      if Self.knocks(end, brainSpoke: brainSpoke, lastStepDone: lastStepDone) {
        knocked = true
        await voice(.cue(.done), reply: reply)
        guard reply == self.reply, replyActive else { return }
      }
      switch end {
      case .completed, .interrupted: break
      case .refused: await say(TalkWords.refused, reply: reply)
      case .failed(let words): await say(words, reply: reply)
      }
      await voice(.endOfReply, reply: reply)
    }
  }

  /// Whether a finished turn ends with the done sound: it finished, its last step was done, and the brain said
  /// nothing (docs/research/quiet-replies.md §1.3).
  static func knocks(_ end: TurnEnd, brainSpoke: Bool, lastStepDone: Bool) -> Bool {
    end == .completed && !brainSpoke && lastStepDone
  }

  /// The brain's words, shown and said.
  private func sayWords(_ text: String, reply: Int) async {
    mark(.firstWord)
    saidAnything = true
    if !brainSpoke { brainSpoke = Speakable.from(text).contains { $0.isLetter || $0.isNumber } }
    replyWords += text
    quietSince = .now
    if held == nil { putReplyLine(replyWords) }
    await voice(.text(text), reply: reply)
  }

  /// Sosia's own words in the reply, said and shown as if the brain had said them.
  private func say(_ words: String, reply: Int) async {
    replyWords += replyWords.isEmpty ? words : " " + words
    narration.sosiaSpoke()
    if held == nil { putReplyLine(replyWords) }
    await voice(.text(words + " "), reply: reply)
    await voice(.endOfMessage, reply: reply)
  }

  /// Passes the reply's words to the speaker, or keeps them while the reply is held.
  private func voice(_ item: Voiced, reply: Int) async {
    if held != nil {
      held?.append(item)
    } else {
      await deliver(item, reply: reply)
    }
  }

  private func deliver(_ item: Voiced, reply: Int) async {
    switch item {
    case .text(let text): await speaker.text(text, reply: reply)
    case .cue(let cue): await speaker.cue(cue, reply: reply)
    case .endOfMessage: await speaker.endOfMessage(reply: reply)
    case .endOfReply: await speaker.endOfReply(reply: reply)
    }
  }

  /// Lets a held reply go on, in order: whatever arrives meanwhile queues behind what was kept.
  private func release() async {
    let reply = reply
    while let items = held, replyActive, reply == self.reply {
      if items.isEmpty {
        held = nil
        if !replyWords.isEmpty { putReplyLine(replyWords) }
        return
      }
      held = []
      for item in items { await deliver(item, reply: reply) }
    }
  }

  private func slowCheck(reply: Int) async {
    guard reply == self.reply, replyActive, !brainDone, !saidAnything, !slowSaid else { return }
    slowSaid = true
    await say(TalkWords.slow, reply: reply)
  }

  /// Stops the reply under way, if any: the speaker fades out, the brain is interrupted and the next turn is told
  /// where the user cut in. `why` goes in the timing line.
  private func cutReply(_ why: TurnTiming.End) async {
    guard replyActive else { return }
    turnTiming?.end = why
    pace.turnCut()
    markFirstSeen()
    gate.end()
    let (heardWords, unheard) = heardSoFar()
    // A note from talking over the speech earlier in this turn stands if nothing more was cut.
    cutOffNote = TalkWords.cutOff(heard: heardWords, unheard: unheard) ?? cutOffNote
    transcript.sosia(heardWords)
    keepHeardLine(heardWords, unheard: unheard)
    let brainWasDone = brainDone
    endReply()
    turns += 1
    await speaker.interrupt()
    if !brainWasDone {
      let previous = brainStop
      brainStop = Task { [brain] in
        await previous?.value
        await brain.interrupt()
      }
    }
  }

  private func endReply() {
    finishTiming()
    replyActive = false
    talking = false
    held = nil
    step = nil
    progressTask?.cancel()
    turnTask?.cancel()
    turnTask = nil
  }

  // MARK: - Speaking

  private func spoke(_ event: SpeakQueue.Event) async {
    switch event {
    case .firstAudio(let reply):
      guard reply == self.reply, replyActive else { return }
      mark(.firstAudio)
      talking = true
      begun = true
      quietSince = .now
      publish()
    case .chunkQueued(let reply, let text, let mark):
      guard reply == self.reply, replyActive else { return }
      chunks.queued(text, mark: mark)
      talking = true
      quietSince = .now
      publish()
    case .replyQueued(let reply, let mark):
      guard reply == self.reply, replyActive else { return }
      chunks.finished(mark: mark)
      let playback = playback
      Task {
        await playback.waitUntilPlayed(mark)
        self.played(reply: reply)
      }
    case .voiceFailed:
      Self.log.error("The voice failed on a chunk; it was skipped.")
    }
  }

  /// The reply has been heard to the end.
  private func played(reply: Int) {
    guard reply == self.reply, replyActive, brainDone else { return }
    transcript.sosia(chunks.all)
    endReply()
    publish()
    startIdle()
  }

  // MARK: - Timing

  private func mark(_ stage: TurnTiming.Stage, at time: ContinuousClock.Instant = .now) {
    guard turnTiming?.mark(stage, at: time) == true, let name = stage.signpostName else { return }
    signposter.emitEvent(name)
  }

  /// The first visible action is noted by the tools, when a step gets past the gate (docs/research/feel.md §1).
  private func markFirstSeen() {
    if let seen = gate.firstSeen { mark(.firstAction, at: seen) }
  }

  /// The reply is over, heard or cut: its line goes to the timing file.
  private func finishTiming() {
    if let interval { signposter.endInterval("turn", interval) }
    interval = nil
    guard var finished = turnTiming else { return }
    turnTiming = nil
    finished.pace = pace.current
    if finished.wasted { Self.log.info("wasted start: superseded before any audio") }
    guard let timingLog else { return }
    let line = finished.line(at: Date(), session: session)
    Task { await timingLog.write(line) }
  }

  // MARK: - Timers

  private func startProgress(reply: Int) {
    progressTask?.cancel()
    progressTask = Task {
      while let wait = await self.progressTick(reply: reply) {
        try? await Task.sleep(for: wait)
        if Task.isCancelled { return }
      }
    }
  }

  /// Says a progress line if the turn has been quiet for `progressAfter`. Returns how long to wait before looking
  /// again, or nil once the turn is over or has had its lines.
  private func progressTick(reply: Int) async -> Duration? {
    guard reply == self.reply, replyActive, !brainDone, progressSaid < timing.progressLimit else { return nil }
    let now = ContinuousClock.now
    if playback.isPlaying || userSpeaking || confirming != nil {
      quietSince = now
      return .milliseconds(500)
    }
    let due = quietSince + timing.progressAfter
    if now < due { return due - now }
    progressSaid += 1
    quietSince = now
    // Said like any of Sosia's words, so the transcript has it too.
    await say(TalkWords.progress(step: step), reply: reply)
    return timing.progressAfter
  }

  private func startIdle() {
    idleTask?.cancel()
    let wait = timing.idleAfter
    idleTask = Task {
      try? await Task.sleep(for: wait)
      if Task.isCancelled { return }
      self.idleDue()
    }
  }

  private func idleDue() {
    guard awake, !replyActive, !userSpeaking else { return }
    sink.yield(.idle)
  }

  // MARK: - State

  private func publish() {
    let update: Update
    if !awake {
      update = .phase(.idle, step: nil)
    } else if let confirming, !userSpeaking {
      update = .phase(.waiting, step: confirming)
    } else if replyActive && talking {
      update = .phase(.speaking, step: nil)
    } else if userSpeaking {
      update = .phase(.hearing, step: nil)
    } else if replyActive {
      update = .phase(.working, step: step)
    } else {
      update = .phase(.listening, step: nil)
    }
    guard update != shown else { return }
    shown = update
    sink.yield(update)
  }
}
