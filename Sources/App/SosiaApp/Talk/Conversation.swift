import AudioIO
import Brain
import Foundation
import Listener
import Overlay
import Speaker
import WidgetFacts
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
    /// A running tool keeps progress lines away for this long; past it, a slow step that shows nothing gets its line
    /// (plan 22's review).
    var toolQuiet: Duration = .seconds(30)
    /// Retries with nothing said before the slow words (docs/research/claude-code-brain.md §5.2).
    var slowAfter: Duration = .seconds(4)
    /// Nothing heard for this long while the model goes on writing: "Speaking" gives way to work (plan 100). A story's own
    /// gaps are shorter.
    var hushAfter: Duration = .seconds(4)
    /// Nothing said by either side after the last reply: the session ends.
    var idleAfter: Duration = .seconds(30)
    /// How big a talk may get, in tokens, before it is started afresh, and how long it must have been quiet (plan 100). At
    /// about 300,000 the model's program shrinks it itself, and the owner waits 20 to 29 s.
    var longTalk = 150_000
    var freshAfter: Duration = .seconds(15)
    /// How long a finished message shown on screen stays (plan 19).
    var readingTime: @Sendable (String) -> Duration = ReplyMode.readingTime
    /// How long a piece of a drawing waits for its sentence to be heard, and for the owner to finish speaking (plan 99).
    var sentenceWait: Duration = .seconds(30)
    var ownerWait: Duration = .seconds(20)
    /// With replies on screen, how long a sentence of an explanation is up before the next takes its place (plan 99).
    var captionTime: @Sendable (String) -> Duration = { .seconds(1) + .milliseconds(45 * $0.count) }
  }

  enum Update: Sendable, Equatable {
    /// `isOwners`: the step is one for the owner to do (plan 26).
    case phase(OverlayPhase, step: String?, isOwners: Bool = false)
    /// A transcript line, new or updated by its id: the user's words as they are heard, or Sosia's as they are
    /// said (docs/research/draw-write-transcript.md §6). Holds what was said: never log it.
    case line(TranscriptLine)
    /// Speech that came to nothing: its line goes.
    case dropLine(Int)
    /// Shown on the island, not spoken: a plan warning, audio that stopped. Nil clears it.
    case notice(String?)
    /// With replies on screen (plan 19), the reply's message as it is written. Nil takes it away. Notices never
    /// replace it, so it never has to come back (plan 56).
    case reply(ShownReply?)
    /// The session has been idle for `idleAfter`: the app should sleep.
    case idle
    /// Words that were almost in the owner's voice (plan 83): a click says they were theirs. Nil takes it away.
    case wasThatYou(String?)
    /// For VoiceOver: a reply shown on screen, whole, once it is complete (plan 19).
    case announce(String)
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
  private let onTurn: @Sendable (_ words: String) async -> String?
  /// The turn went to the model with the note `onTurn` made.
  private let onTurnSent: @Sendable () -> Void
  /// Makes the note for words said while Sosia works.
  private let onSteer: @Sendable (_ words: String) async -> String?
  /// How fast steps go: a spoken "go faster" changes it at once (plan 18).
  private let pace: PaceSetting
  /// Spoken or shown on screen (plan 19).
  private let replies: ReplyModeSetting
  /// The owner's name for Sosia, and whether only speech with it reaches the model (plan 35).
  private let calling: CallSetting
  /// Asleep, a turn with the name was heard (plan 35): the app wakes, and the words become the first turn.
  private let onCalled: @Sendable (NameCall) -> Void
  /// Called with the user's words so far as they come, to prepare while they talk. Never log them.
  private let onHearing: @Sendable (String) -> Void
  /// The user spoke to Sosia, as a new turn or to steer this one: a wait for their step ends (plan 26).
  private let onUserSpoke: @Sendable () -> Void
  private let onUserBegan: @Sendable () -> Void
  /// The reply was cut or failed: what it was drawing stops (plan 99).
  private let onCut: @Sendable () -> Void
  /// The brain has finished: returns once what it asked to be drawn is.
  private let onFinish: @Sendable () async -> Void
  /// A reply was heard to its end, and it didn't end with a question (plan 109).
  private let onOver: @Sendable () -> Void
  /// Gets a fresh brain ready for a talk that got long (plan 100). Gives what puts it in use, and what lets it go instead;
  /// nil when the talk can't be started afresh now.
  private let onLong: @Sendable () async -> FreshStart?
  /// A piece of a note the brain writes in its reply (plan 54). Returns whether the note shows.
  private let onNote: @Sendable (TagPiece) async -> Bool
  /// A piece of a widget the brain writes in its reply (plan 57). Returns what became of it.
  private let onCard: @Sendable (TagPiece) async -> WidgetAnswer
  /// Early start: the turn is sent at once, but its acting tools wait until it is confirmed (SPEC §9).
  private let gate: TurnGate
  /// Where each turn's stage times go; nil writes none.
  private let timingLog: TimingLog?
  private static let log = Logger(subsystem: "app.sosia", category: "conversation")
  private let signposter = OSSignposter(subsystem: "app.sosia", category: "turn")

  private var awake = false
  var isAwake: Bool { awake }
  /// The user is talking: from speech starting until the turn ends, or the speech is ignored.
  private var userSpeaking = false {
    didSet { if userSpeaking, !oldValue { onUserBegan() } }
  }
  private var userWords = ""
  /// The summary of the step waiting for Return or Esc. While it waits, speech can't approve it or start a turn
  /// (SPEC §11: never by voice).
  private var confirming: String?
  /// How it is answered.
  private var confirmWords = TalkWords.confirmByKey
  /// The ways to answer that have been said since Sosia opened. The card shows its keys, so once is enough.
  private var toldHow: Set<String> = []
  /// The listener's last "speech stopped", in its audio milliseconds, to date the end of the user's words.
  private var speechStoppedMs: Int64?
  /// When the turn being heard began, for telling its words from a video's (plan 119).
  private var turnBegan: ContinuousClock.Instant?
  /// What the listener's last words and decision took, for the turn's timing (plan 100).
  private var hearing = TurnTiming.Hearing()
  /// Talk over the voice that would cut it, waiting for the name to be heard first (plan 35).
  private var cutWaitsForName = false
  /// Speech has started, but isn't the owner's until the name is heard (plan 35).
  private var startWaitsForName = false
  /// The next turn reaches the model without the name (plan 35): Sosia's last reply asked a question, or the owner
  /// woke it with the name alone.
  private var nextTurnFree = false
  /// This turn is the owner's: the name was heard in it, or none was needed. It stays so when a later guess at the
  /// words drops the name (plan 35).
  private var turnAddressed = false
  /// Asleep, speech started: only a turn begun asleep can wake Sosia, not the end of one begun before it slept.
  private var startedAsleep = false
  /// `turns` when Sosia last woke: what the owner said with the name is the first turn only if none came before.
  private var turnsAtWake = 0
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
  /// The turn only names remarks (plan 106): no knock, no "still working", and a failure isn't said aloud.
  private var isNaming = false
  private let review: ReviewEar
  private let show: ShowEar
  private let watch: WatchEar
  /// When they were told to say the name over this video.
  private var reminders: [ContinuousClock.Instant] = []
  /// The reply under way says a presentation's script: no brain is behind it (plan 111).
  private var isShow = false
  /// What the reply would have said while it's held: the user spoke again before hearing any of it. A turn with
  /// words drops it; speech that comes to nothing lets it go on.
  private var held: [Voiced]?
  private var step: String?
  private var chunks = HeardReply()
  private var replyWords = ""
  /// The brain's words between tool calls, held until the next tool drops them or the reply's end lets them go.
  private var narration = Narration()
  /// Takes notes and widgets out of the brain's words before anything is said or shown as a reply (plan 54).
  private var notes = ReplyTagReader()
  /// A note was begun on screen and not finished. The reader can be past its end before its last words are shown.
  private var noteOut = false
  /// The note or widget being read has something to show.
  private var noteHasWords = false
  /// A widget was begun and not finished.
  private var cardOut = false
  /// A widget's tag has closed and it isn't shown yet: a live one's facts are on their way.
  private var cardFilling = false
  private var saidAnything = false
  private var progressSaid = 0
  /// The tools running now, by call id, with when each started. The user can see them work, so no progress line is
  /// said while one runs, up to `timing.toolQuiet` (plan 22).
  private var runningTools: [String: ContinuousClock.Instant] = [:]
  /// The calls waiting for the owner to do a step (plan 26): it is their turn, so the orb waits and no progress line
  /// is said.
  private var ownersTurn: Set<String> = []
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
  // An explanation with its drawing (plan 99).
  /// The sentences waiting to be heard, by id: each gets where its audio begins, or ends when its reply does.
  private var sentences: [Int: AsyncStream<Int>.Continuation] = [:]
  private var sentenceSerial = 0
  /// The last one said, so a piece sent again isn't explained twice. Never log it.
  private var lastTold: String?
  /// With replies on screen, when the next sentence may take the last one's place.
  private var captionUntil = ContinuousClock.now
  /// Steers on their way to the brain, and how many reached it.
  private var steersComing = 0
  private var steers = 0

  private enum Voiced {
    case text(String)
    case aloud([String])
    case sentence(String, id: Int)
    case cue(Cue)
    case endOfMessage
    case endOfReply
    case note(TagPiece)
    case card(TagPiece)
  }

  /// Where the user cut in on the last reply, for the next turn.
  private var cutOffNote: String?
  private var transcript = Transcript()

  /// The last sleep, while it kept the conversation (plan 36). The next wake turns it into `wakeNote`.
  private var slept: SleepRecord?
  /// What the first turn after a wake tells the model about the sleep (plan 36). It stays until the brain answers a
  /// turn that carried it, so a turn replaced before the brain had it doesn't lose it.
  private var wakeNote: String?
  /// The brain was replaced while the conversation was kept: the next turn carries the recap (plan 36). It stays
  /// as `wakeNote` does.
  private var recapOwed = false
  /// The recap is owed because the talk got long, not because of a sleep (plan 100).
  private var startedAfresh = false
  /// What the model read in its last round, in tokens.
  private var talkSize = 0
  private var freshTask: Task<Void, Never>?
  /// What Sosia did in this turn, by the names the owner saw.
  private var steps: [String] = []
  /// The turn that carries the wake note and the recap, until the brain answers it.
  private var afterWakeTurn: Int?
  /// Background task news not said yet (plan 38): said at the next quiet moment, or given to the next turn to say.
  private var unsaid: [JobNews] = []
  /// Task news being said, and the speaker's reply saying it: one line at a time, told once heard to the end.
  private var saying: [JobNews] = []
  private var newsReply: Int?
  /// Turns on their way, before their replies are: no news starts meanwhile. A count, as a newer turn can start
  /// while an older one is still getting ready.
  private var startingTurns = 0
  /// Task news for the model, in the turn notes until the brain answers a turn that carried it.
  private var newsNotes: [String] = []
  /// The turn that carries `newsNotes`, and how many of them, until the brain answers it.
  private var newsTurn: (turn: Int, count: Int)?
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
  /// The quiet spell before the app is told to sleep, or nil for never (plan 37). Starts as `timing.idleAfter`.
  private var idleAfter: Duration?
  private var shown: Update?
  /// The speaker says words: it follows `replies`, matched before any words go to it.
  private var voiceOn = true
  /// The island's notice as last sent, so only that one is cleared once read.
  private var lastNotice: String?
  /// Clears a notice that goes by itself.
  private var noticeHold: Task<Void, Never>?
  /// What somebody said that may have been the owner (plan 83), while the island asks. Never log it.
  private var maybeWords: String?
  private var maybeHold: Task<Void, Never>?
  /// The owner is reading for "Only my voice" (plan 83).
  private var isReading = false
  /// The voices couldn't be told apart asleep: said at the next wake.
  private var owesHearsEveryone = false
  /// The notice that stays until the user speaks: it comes back after one that goes by itself.
  private var standingNotice: String?
  /// When the pointer's notice last showed, since this turn began (plan 56).
  private var pointerNoticed: ContinuousClock.Instant?
  // Replies on screen (plans 19 and 56).
  /// The reply's message on screen now: from the last tool, or from Sosia's own line.
  private var message: ShownReply?
  private var messageSerial = 0
  /// Something of this turn's reply has been on screen, there still or not.
  private var replyWasShown = false
  /// Where in `replyWords` the next message, or the one being written, starts.
  private var messageFrom = 0
  /// The message is Sosia's own line (a progress or confirm line): the brain's next words start a new one.
  private var messageIsOwnLine = false
  /// Takes a finished message away once it has had time to be read.
  private var messageHold: Task<Void, Never>?
  /// A question the user's speech took away. If that speech comes to nothing, the question comes back (plan 22's
  /// review); a turn or sleep drops it.
  private var questionAnswering: ShownReply?

  /// The field for typing is open (plan 69): nothing acts or goes to sleep under the owner's fingers.
  private var typing = false
  /// What the owner typed while a step waited for Return: it is taken once that is answered.
  private var typedLater: TypedWords?
  /// The owner holds the key to talk, so this turn needs no name.
  private var holding = false
  /// The owner's own input has paused Sosia: their next words start a turn, which lifts it, rather than steer.
  private let isPaused: @Sendable () -> Bool

  init(
    brain: any Brain, speaker: SpeakQueue, playback: Playback, heard: SpokenWords = SpokenWords(),
    timing: Timing = Timing(), gate: TurnGate = TurnGate(), timingLog: TimingLog? = nil,
    pace: PaceSetting = PaceSetting(), replies: ReplyModeSetting = ReplyModeSetting(),
    calling: CallSetting = CallSetting(), onCalled: @escaping @Sendable (NameCall) -> Void = { _ in },
    onTurn: @escaping @Sendable (_ words: String) async -> String? = { _ in nil },
    onTurnSent: @escaping @Sendable () -> Void = {},
    onSteer: @escaping @Sendable (_ words: String) async -> String? = { _ in nil },
    onHearing: @escaping @Sendable (String) -> Void = { _ in },
    onUserSpoke: @escaping @Sendable () -> Void = {}, onUserBegan: @escaping @Sendable () -> Void = {},
    review: ReviewEar = ReviewEar(), show: ShowEar = ShowEar(), watch: WatchEar = WatchEar(),
    isPaused: @escaping @Sendable () -> Bool = { false },
    onCut: @escaping @Sendable () -> Void = {}, onFinish: @escaping @Sendable () async -> Void = {},
    onOver: @escaping @Sendable () -> Void = {},
    onLong: @escaping @Sendable () async -> FreshStart? = { nil },
    onNote: @escaping @Sendable (TagPiece) async -> Bool = { _ in false },
    onCard: @escaping @Sendable (TagPiece) async -> WidgetAnswer = { _ in WidgetAnswer() }
  ) {
    self.onHearing = onHearing
    self.onUserSpoke = onUserSpoke
    self.onUserBegan = onUserBegan
    self.review = review
    self.show = show
    self.watch = watch
    self.isPaused = isPaused
    self.onCut = onCut
    self.onFinish = onFinish
    self.onOver = onOver
    self.onLong = onLong
    self.onNote = onNote
    self.onCard = onCard
    self.brain = brain
    self.gate = gate
    self.timingLog = timingLog
    self.heard = heard
    self.onTurn = onTurn
    self.onTurnSent = onTurnSent
    self.onSteer = onSteer
    self.pace = pace
    self.replies = replies
    self.calling = calling
    self.onCalled = onCalled
    self.speaker = speaker
    self.playback = playback
    self.timing = timing
    idleAfter = timing.idleAfter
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
  /// `tasksAsleep` is the board's line for the background tasks that ran on while Sosia slept (plan 37).
  func wake(tasksAsleep: String? = nil) {
    guard !awake else { return }
    awake = true
    session = Int(Date().timeIntervalSince1970)
    speechStoppedMs = nil
    userSpeaking = false
    userWords = ""
    forgetWaits()
    startedAsleep = false
    turnsAtWake = turns
    pointerNoticed = nil
    standingNotice = nil
    notify(nil)
    publish()
    startIdle()
    // Back within the time the conversation is kept (plan 36): the model hears about the sleep with the next turn,
    // and the owner hears that the work that was stopped can go on.
    if let slept {
      self.slept = nil
      wakeNote = TalkWords.afterSleep(slept, tasks: tasksAsleep)
      if slept.stoppedAnything { showNotice(TalkWords.remembered) }
    } else if let tasksAsleep {
      wakeNote = TalkWords.tasksWhileAsleep(tasksAsleep)
    }
    if owesHearsEveryone {
      owesHearsEveryone = false
      hearsEveryone()
    }
  }

  /// The microphone switched from listening for the name to the full voice (plan 35). A turn the listener had begun
  /// is dropped without an end, so what was kept of it goes.
  func listeningRestarted() {
    guard awake else { return }
    let owned = turnAddressed
    review.cameToNothing()
    speechStoppedMs = nil
    userWords = ""
    forgetWaits()
    finishUserLine("")
    guard userSpeaking || owned else { return }
    userSpeaking = false
    gate.speechCameToNothing()
    publish()
    if !replyActive { startIdle() }
  }

  /// Ends the session: Stop, Esc-Esc, the shortcut or idle. Speech stops at once and the brain is interrupted,
  /// without asking the model (SPEC §11).
  ///
  /// With `remember`, the conversation is kept for the next wake (plan 36). `why` and `stoppedTasks` go in the note
  /// the model gets then. Without it, the next wake is a new conversation. Returns whether anything was said to the
  /// brain, so the caller knows a forgotten conversation needs a fresh one.
  @discardableResult
  func sleep(remember: Bool = false, why: SleepReason = .other, stoppedTasks: [String] = []) async -> Bool {
    guard awake else { return false }
    // Recorded before the first wait, so a quick wake meanwhile still finds it.
    if remember { slept = SleepRecord(at: .now, why: why, stoppedTurn: replyActive, tasks: stoppedTasks) }
    awake = false
    userSpeaking = false
    idleTask?.cancel()
    noticeHold?.cancel()
    dropWasThatYou()
    forgetMessage()
    questionAnswering = nil
    forgetWaits()
    nextTurnFree = false
    (typing, holding, typedLater) = (false, false, nil)
    startedAsleep = false
    speechStoppedMs = nil
    await cutReply(.stopped)
    // News stops with the rest, and what wasn't said would be stale at the next wake: the wake note says where each
    // task is (plan 37).
    await stopNews()
    unsaid = []
    // A turn still waiting for the brain to stop belongs to this session, not the next.
    turns += 1
    let talked = transcript.recap != nil
    confirming = nil
    // Words the owner said count for approvals only in the session they were said in (SPEC §11).
    heard.clear()
    if remember {
      // The transcript stays for the next wake (plan 36). The cut was the sleep, not the owner talking over Sosia:
      // the wake note says what it stopped.
      cutOffNote = nil
    } else {
      // The next wake is a new conversation (SPEC §7.2).
      forgetConversation()
    }
    finishUserLine("")
    replyLine = nil
    replyLineFrom = 0
    notify(nil)
    publish()
    return talked
  }

  /// The time the conversation is kept ran out asleep (plan 36): the next wake is a new conversation. Returns
  /// whether there was anything to forget, so the caller knows the brain needs starting over.
  @discardableResult
  func forget() -> Bool {
    guard !awake else { return false }
    let had = transcript.recap != nil || slept != nil
    forgetConversation()
    return had
  }

  /// The brain was replaced while the conversation was kept (plan 36), so the next turn gives it the recap.
  func oweRecap() {
    recapOwed = transcript.recap != nil
    (startedAfresh, talkSize) = (false, 0)
  }

  /// The talk is big enough to be started afresh when nobody would notice (plan 100).
  var isLong: Bool { talkSize >= timing.longTalk }

  /// Nothing is going on, or about to.
  private var isAtRest: Bool {
    awake && !replyActive && startingTurns == 0 && !userSpeaking && confirming == nil && newsReply == nil && !typing
      && !nextTurnFree
  }

  /// A long talk is started afresh once it has been quiet for a while. The new brain is ready before the old one goes, so
  /// words that come meanwhile are answered by the old one as always.
  private func freshenWhenQuiet() {
    freshTask?.cancel()
    guard isLong else { return }
    freshTask = Task {
      try? await Task.sleep(for: timing.freshAfter)
      guard !Task.isCancelled, isAtRest, let fresh = await onLong() else { return }
      // No turn can begin between this and the swap: both are on this actor, with no wait between.
      guard !Task.isCancelled, isAtRest else { return fresh.letGo() }
      fresh.use()
      oweRecap()
      startedAfresh = true
      Self.log.notice("A long talk was started afresh.")
    }
  }

  /// A reply is over: what was done in it, then what was heard of it.
  private func record(_ words: String) {
    transcript.did(steps)
    steps = []
    transcript.sosia(words)
  }

  private func forgetConversation() {
    transcript = Transcript()
    cutOffNote = nil
    slept = nil
    wakeNote = nil
    recapOwed = false
    talkSize = 0
    afterWakeTurn = nil
    unsaid = []
    saying = []
    newsNotes = []
    newsTurn = nil
  }

  /// A background task finished, failed or needs the owner (plan 38). Sosia tells them at the next quiet moment.
  /// False when it is asleep, so nothing was taken.
  @discardableResult
  func taskNews(_ news: [JobNews]) async -> Bool {
    guard awake else { return false }
    unsaid += news
    await tellNews()
    return true
  }

  /// Whether a news line is playing (plan 38).
  var sayingNews: Bool { newsReply != nil }

  /// Whether news can be said now: nothing else going on, no reply under way or on its way, the owner not
  /// speaking, no step waiting for Return, and no news line still playing.
  private var newsCanStart: Bool {
    awake && !unsaid.isEmpty && !review.isOn() && !watch.isOn() && !replyActive && startingTurns == 0 && !userSpeaking
      && confirming == nil
      && newsReply == nil
  }

  /// Says the news not said yet, in Sosia's own words, at a quiet moment. Shown on the island either way; with
  /// replies spoken, said on a speaker reply of its own, and told to the model once heard to the end.
  private func tellNews() async {
    guard newsCanStart else { return }
    let news = unsaid
    unsaid = []
    let words = news.map(TalkWords.taskNews).joined(separator: " ")
    transcript.sosia(words)
    sink.yield(.line(TranscriptLine(id: nextLine(), source: .sosia, text: words)))
    showNotice(words, goesOnceRead: true)
    guard replies.current == .spoken else {
      // Shown is as good as heard.
      sink.yield(.announce(words))
      newsNotes.append(TalkWords.taskNewsNote(news, told: true))
      return
    }
    saying = news
    let reply = await speaker.beginReply()
    // A turn, the owner's voice or sleep came while the speaker was asked: the news waits again.
    guard awake, !replyActive, startingTurns == 0, !userSpeaking else {
      unsaid = news + unsaid
      saying = []
      return
    }
    newsReply = reply
    await matchVoice()
    await speaker.text(words + " ", reply: reply)
    await speaker.endOfMessage(reply: reply)
    await speaker.endOfReply(reply: reply)
  }

  /// The news line has been heard to the end: the model is told, and the next news, if any, follows.
  private func newsPlayed(_ reply: Int) {
    guard reply == newsReply else { return }
    newsReply = nil
    newsNotes.append(TalkWords.taskNewsNote(saying, told: true))
    saying = []
    guard awake, !replyActive, startingTurns == 0, !userSpeaking else { return }
    startIdle()
  }

  /// The news line stops at once: the owner talked over it, a turn or a knock came, or Sosia slept. What wasn't
  /// heard to the end waits to be said again, or goes to the model to say.
  private func stopNews() async {
    guard let mine = newsReply else { return }
    newsReply = nil
    unsaid = saying + unsaid
    saying = []
    if await speaker.reply == mine { await speaker.interrupt() }
  }

  /// Shows `text` on the island while awake, without saying it.
  func notice(_ text: String) {
    guard awake else { return }
    showNotice(text)
  }

  /// The owner's input paused the job, and this becomes of it (plan 118). "Paused" no longer stands once it is over.
  func paused(_ news: SosiaToolHost.PauseNews) {
    guard awake else { return }
    if news == .carryingOn { standingNotice = nil }
    showNotice(TalkWords.paused(news), goesOnceRead: news == .carryingOn)
  }

  /// How long background tasks can go on using the pointer before it is said again.
  private static let pointerNoticeGap: Duration = .seconds(60)

  /// A step is about to move the user's own pointer: said once a turn, and gone once read, so it doesn't come up again
  /// with every step (plan 56). A background task has no turn, so its steps say it once a minute at most.
  func usingPointer() {
    guard awake else { return }
    if let last = pointerNoticed, replyActive || last + Self.pointerNoticeGap > .now { return }
    pointerNoticed = .now
    showNotice(TalkWords.usingPointer, goesOnceRead: true)
  }

  /// The owner clicked an answer on a task's card (plan 29): `text` says which, for the brain. It steers a task under
  /// way, or starts a turn. A click is the owner's choice, but its words came from the model, so they don't count as
  /// words the owner said: no approval or screen limit is changed by them. While a step waits for Return, it is
  /// dropped, as speech is.
  /// Returns false when Sosia is asleep or waiting for Return, so nothing was sent.
  @discardableResult
  func chose(_ text: String) async -> Bool {
    guard awake, confirming == nil else { return false }
    if steerable, !isPaused(), await steer(text, said: false) { return true }
    await startTurn(text, timing: TurnTiming(speechEnd: .now), said: false)
    return true
  }

  // MARK: - Typing, and holding to talk (plan 69)

  /// The field opened, or closed without a message. The gate, told by the caller, holds the turn's steps meanwhile.
  func typing(_ open: Bool) async {
    guard awake, open != typing else { return }
    typing = open
    if open {
      idleTask?.cancel()
    } else if !replyActive, !userSpeaking, confirming == nil {
      startIdle()
    }
  }

  /// The owner typed this. It counts as said, but for what was pasted into it, and its answer is shown, not spoken.
  func typed(_ words: TypedWords) async {
    typing = false
    dropWasThatYou()
    guard awake, !words.text.isEmpty else { return }
    if confirming != nil {
      typedLater = words
      showNotice(TalkWords.typedLater)
      return
    }
    finishUserLine(words.text)
    publish()
    await take(words.text, timing: TurnTiming(speechEnd: .now), own: words.own, typed: !words.isClicked)
  }

  /// The owner's words, however they came: a change of pace, a change of course for the task, or a turn.
  private func take(
    _ words: String, timing: TurnTiming, own: String? = nil, typed: Bool = false, seen: ReviewWatch? = nil
  ) async {
    // "Go faster" or "slow down" said alone changes the pace now, and nothing is cut: the model hears of it
    // with its next step (plan 18).
    if let change = SteerWords.pace(words) {
      // Said while Sosia waits for them, it ends the wait as any words do.
      onUserSpoke()
      await changePace(change)
      return
    }
    if review.isOn(), !isStop(words), await remark(words, own: own, seen: seen) { return }
    // Mid-task, words that aren't a stop change the task's course instead of starting over (plan 17).
    if steerable, !isPaused(), !isStop(words), await steer(words, own: own, typed: typed) { return }
    await startTurn(words, timing: timing, own: own, typed: typed)
  }

  // MARK: - A review (plan 106)

  /// Keeps what was said, ticks, and has it named: now, or once the turn under way is over. Nothing is cut for it.
  private func remark(_ words: String, own: String?, seen: ReviewWatch?) async -> Bool {
    let kept = await review.keep(words, own, seen)
    guard awake else { return true }
    if kept == .notForIt { return false }
    if kept == .lost { showNotice(TalkWords.remarkLost) }
    gate.speechCameToNothing()
    quietSince = .now
    publish()
    if replyActive {
      if kept == .kept { await speaker.cue(.noted, reply: reply) }
      await release()
    } else if !(await nameRemarks()) {
      startIdle()
    }
    return true
  }

  /// Gives the model the remarks it hasn't had. Returns whether there were any.
  @discardableResult
  private func nameRemarks() async -> Bool {
    guard awake, !replyActive, startingTurns == 0, confirming == nil, let ask = review.next() else { return false }
    await startTurn(ask.text, timing: TurnTiming(speechEnd: .now), naming: ask)
    return true
  }

  /// The owner reads for "Only my voice", or has done (plan 83). A quiet spell doesn't count meanwhile: they aren't
  /// quiet, and sleep would end the reading.
  func reading(_ on: Bool) {
    guard on != isReading else { return }
    isReading = on
    if on {
      listeningRestarted()
      idleTask?.cancel()
    } else if awake, !replyActive, !userSpeaking, confirming == nil {
      startIdle()
    }
  }

  /// The owner pressed the key to talk: the turn is theirs without the name.
  func holdingToTalk() {
    guard awake, confirming == nil else { return }
    holding = true
    nextTurnFree = true
  }

  /// The owner woke Sosia by saying its name (plan 35). What they said with it is the first turn, timed from when
  /// they stopped speaking; with the name alone, the next thing they say needs no name. A turn that began since the
  /// wake, or speech under way, comes first, and the call is dropped.
  func called(_ call: NameCall) async {
    guard awake, confirming == nil, turns == turnsAtWake else { return }
    guard let request = call.request else {
      nextTurnFree = true
      return
    }
    guard !userSpeaking, !request.isEmpty else { return }
    finishUserLine(request)
    publish()
    await startTurn(request, timing: TurnTiming(speechEnd: call.speechEnd))
  }

  /// The owner changed how long a quiet spell lasts before sleep, or turned it off (plan 37). Awake and quiet, the
  /// wait starts again with the new length.
  func sleepWhenQuiet(after wait: Duration?) {
    guard wait != idleAfter else { return }
    idleAfter = wait
    idleTask?.cancel()
    idleTask = nil
    guard awake, !replyActive, !userSpeaking else { return }
    startIdle()
  }

  /// A step is waiting for Return or Esc (`summary`), or no longer is (nil). How to answer is said with the first
  /// question only, and again to somebody who answers by voice: the answer is a key, never a word. A quiet spell doesn't count while a question waits; once it is answered, the
  /// wait starts again (plan 37).
  func confirm(pending summary: String?, isByClick: Bool = false) async {
    let new = confirming == nil && summary != nil
    let answered = confirming != nil && summary == nil
    confirming = summary
    confirmWords = isByClick ? TalkWords.confirmByClick : TalkWords.confirmByKey
    publish()
    if answered, awake, !replyActive, !userSpeaking { startIdle() }
    if new, awake, replyActive, toldHow.insert(confirmWords).inserted { await say(confirmWords, reply: reply) }
    if answered, let words = typedLater {
      typedLater = nil
      await typed(words)
    }
  }

  /// The microphone or speakers stopped, or came back.
  func audio(running: Bool) {
    guard awake, !running else { return }
    // Speech under way won't end now: it can't hold the turn's steps.
    gate.speechCameToNothing()
    showNotice(TalkWords.audioStopped)
  }

  // MARK: - Listening

  private func listened(_ event: ListenEvent) async {
    guard awake else {
      heardAsleep(event)
      return
    }
    if show.isOn() || watch.isOn() { noteHeard(event) }
    switch event {
    case .speechStarted:
      if turnBegan == nil { turnBegan = .now }
      // With the option on, speech is the owner's only once the name is heard (plan 35): until then it doesn't
      // show as hearing or keep Sosia awake, as someone else in the room may be talking. It still holds an early
      // turn's acting steps, as it may yet be the owner's.
      if needsName {
        startWaitsForName = true
        // The room may talk while Sosia presents: that holds nothing up.
        if replyActive, !isShow { gate.speechStarted() }
      } else {
        ownerStartedSpeaking()
      }
    case .words(_, let text, let ms):
      hearing.words = ms
      userWords = userWords.isEmpty ? text : userWords + " " + text
      // With the option on, words without the name aren't for Sosia (yet): nothing shows or changes (plan 35).
      guard turnAddressed || addressed(userWords) else { return }
      if startWaitsForName {
        startWaitsForName = false
        ownerStartedSpeaking()
      }
      if cutWaitsForName {
        cutWaitsForName = false
        await cutIn()
      }
      // A finished reply is done with once the user speaks.
      if !replyActive, let message {
        if message.asks { questionAnswering = message }
        forgetMessage()
      }
      onHearing(userWords)
      // Over a video its words can be among them, so nothing shows until it is known whose they are (plan 119).
      if !watch.isOn() { putUserLine(userWords, provisionalWords: 2) }
    case .turnEnded(let atMs, let text, _):
      let arrived = ContinuousClock.now
      let began = turnBegan ?? arrived
      turnBegan = nil
      let speechEnd = TurnTiming.speechEnd(
        turnEndedArrived: arrived, turnEndedMs: atMs, speechStoppedMs: speechStoppedMs)
      speechStoppedMs = nil
      userSpeaking = false
      userWords = ""
      // What was seen while they spoke, for a remark and nothing else.
      let seen = review.claim()
      defer { if let seen { Task { await seen.drop() } } }
      let owned = turnAddressed || holding || seen != nil
      let isHeld = holding
      // Only this turn was held for: the room's next words aren't the owner's for it.
      if holding { (holding, nextTurnFree) = (false, false) }
      forgetWaits()
      var said = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if watch.isOn(), !isHeld, !said.isEmpty, confirming == nil, await watch.isEnded(said, endsWatch(said), began) {
        // "Stop watching" needs no name and no model (plan 119).
        Self.watchLog.notice("the owner ended it")
        finishUserLine("")
        gate.speechCameToNothing()
        await watch.finish()
        showNotice(TalkWords.stoppedWatching, goesOnceRead: true)
        publish()
        await release()
        return
      }
      if !said.isEmpty, !owned, !addressed(said, since: began) {
        // Not for Sosia (plan 35): let go, unseen. It never kept Sosia awake, so the idle wait just goes on.
        if watch.isOn() { remindOfName(said, since: began) }
        finishUserLine("")
        gate.speechCameToNothing()
        publish()
        await release()
        return
      }
      // The video itself said it, name and all, out of the loudspeakers: nobody's wish (plan 119). Said by both, only the
      // owner's part counts. In doubt nothing is done, and they are asked. A stop stands, whoever says it.
      if watch.isOn(), !watch.isPaused(began), !isHeld, !said.isEmpty, !isStop(said) {
        let whose = await watch.whose(said, began)
        if case .owners(let theirs) = whose {
          said = theirs
        } else {
          finishUserLine("")
          gate.speechCameToNothing()
          publish()
          if whose == .unsure { showNotice(TalkWords.sayAgain, goesOnceRead: true) }
          await release()
          return
        }
      }
      if isBackchannel(said) {
        // A word said while a reply is on screen ("ok", "uh-huh") is let go, as the listener lets it go over the
        // voice: nothing gates speech when there is no voice.
        finishUserLine("")
        gate.speechCameToNothing()
        publish()
        await release()
        return
      }
      finishUserLine(said)
      if show.isOn(), confirming == nil, isOnlyName(said) {
        await calledInShow()
        return
      }
      if confirming != nil {
        // A spoken "yes" is not an answer: say how to answer, and drop the words. The turn they came during stands.
        gate.speechCameToNothing()
        publish()
        if !said.isEmpty, replyActive { await say(confirmWords, reply: reply) }
        return
      }
      if said.isEmpty {
        gate.speechCameToNothing()
        publish()
        if !replyActive, owned { startIdle() }
        await release()
        return
      }
      var turnTiming = TurnTiming(speechEnd: speechEnd)
      turnTiming.mark(.turnEnd, at: arrived)
      turnTiming.hearing = hearing
      hearing = TurnTiming.Hearing()
      await take(said, timing: turnTiming, seen: seen)
    case .interrupted:
      // While a step waits for Return, talking can't cancel it: only Esc or Stop can.
      if confirming != nil { return }
      // With the option on, talk over the voice cuts it only once the name is heard (plan 35).
      guard turnAddressed || addressed(userWords) else {
        cutWaitsForName = true
        return
      }
      await cutIn()
    case .speechIgnored:
      review.cameToNothing()
      let owned = turnAddressed
      // Held and let go without a word: the room's next words aren't the owner's for it.
      if holding { (holding, nextTurnFree) = (false, false) }
      forgetWaits()
      gate.speechCameToNothing()
      speechStoppedMs = nil
      userSpeaking = false
      userWords = ""
      finishUserLine("")
      // Noise, not an answer: the question goes back up.
      if !replyActive, let question = questionAnswering { show(question) }
      questionAnswering = nil
      publish()
      if !replyActive, owned { startIdle() }
      await release()
    case .speechStopped(let atMs):
      speechStoppedMs = atMs
    case .turnDecision(_, _, let sureness, let ms):
      (hearing.sureness, hearing.decision) = (sureness, ms)
    case .someoneElse(_, let text, let mayBeOwner):
      guard confirming == nil else { return }
      if StopWords.isPlainStop(text) {
        await stopForAnyone()
      } else if mayBeOwner, addressed(text) {
        askWasThatYou(text)
      }
    case .hearsEveryone:
      hearsEveryone()
    }
  }

  /// A stop counts from anyone, as stopping by mistake costs little (plan 83). It only stops: their words are no turn, and
  /// a pause the owner made by taking the mouse stays.
  private func stopForAnyone() async {
    guard replyActive || newsReply != nil else { return }
    await stopNews()
    await cutReply(.cutIn)
    showNotice(TalkWords.stoppedForAnyone, goesOnceRead: true)
    publish()
    if !userSpeaking { startIdle() }
  }

  /// "Only my voice" can't tell voices apart: said now, or at the next wake.
  func hearsEveryone() {
    guard awake else {
      owesHearsEveryone = true
      return
    }
    showNotice(TalkWords.hearsEveryone)
  }

  /// Asks whether words that were almost in the owner's voice were theirs (plan 83). It goes by itself once read.
  private func askWasThatYou(_ words: String) {
    maybeWords = words
    // One on its way out would take the question with it.
    noticeHold?.cancel()
    sink.yield(.wasThatYou(words))
    maybeHold?.cancel()
    let wait = max(timing.readingTime(words), Self.leastWasThatYou)
    maybeHold = Task {
      try? await Task.sleep(for: wait)
      if !Task.isCancelled { self.dropWasThatYou() }
    }
  }

  private static let leastWasThatYou: Duration = .seconds(6)

  private func dropWasThatYou() {
    maybeHold?.cancel()
    guard maybeWords != nil else { return }
    maybeWords = nil
    sink.yield(.wasThatYou(nil))
    // The question covered it.
    if let standingNotice { notify(standingNotice) }
  }

  /// The owner clicked: the words on the card were theirs, and are their turn. Not if others have taken their place.
  func thatWasMe(_ words: String) async {
    guard awake, confirming == nil, words == maybeWords else { return }
    dropWasThatYou()
    finishUserLine(words)
    publish()
    await take(words, timing: TurnTiming(speechEnd: .now))
  }

  /// The owner began to speak: Sosia hears, and stays awake for it.
  private func ownerStartedSpeaking() {
    dropWasThatYou()
    turnAddressed = true
    userSpeaking = true
    idleTask?.cancel()
    // The user went on speaking before hearing anything: the reply may answer half a turn, so it waits. If this
    // speech makes a turn, the turn supersedes it; if it comes to nothing (a cough), the reply goes on.
    // So does the question about a remark: it is heard once they have finished the next one (plan 106).
    if replyActive && (!begun || (isNaming && !saidAnything)) && held == nil { held = [] }
    // Until the turn is confirmed, this speech holds its acting tools too.
    if replyActive { gate.speechStarted() }
    publish()
  }

  /// Stop speaking now; the user's turn goes on and ends as usual. Mid-task the work goes on too: what they say may
  /// only change its course.
  private func cutIn() async {
    await stopNews()
    if steerable {
      await cutSpeech()
    } else {
      await cutReply(.cutIn)
    }
    userSpeaking = true
    if !userWords.isEmpty, !watch.isOn() { putUserLine(userWords, provisionalWords: 2) }
    publish()
  }

  /// Speech needs the name before it is the owner's (plan 35): call by name is on, and nothing frees this turn.
  /// Nor in the window of a review, where all they say is about what they see.
  private var needsName: Bool {
    (calling.current.byName || show.isOn() || isOverVideo(since: .now)) && !isFree && !holding && !review.hears()
  }

  /// A video is followed and may be what the microphone hears. Paused since then, it isn't (plan 119).
  private func isOverVideo(since: ContinuousClock.Instant) -> Bool { watch.isOn() && !watch.isPaused(since) }

  /// A plain stop with nothing else to stop is for the watching.
  private func endsWatch(_ said: String) -> Bool {
    !replyActive && StopWords.isPlainStop(calling.current.matcher.removed(from: said))
  }

  /// They talk to Sosia over the video without its name, and would wait for ever: says so, now and then.
  private func remindOfName(_ said: String, since: ContinuousClock.Instant) {
    guard reminders.count < 3, reminders.last.map({ .now - $0 > .seconds(30) }) ?? true else { return }
    Task {
      guard await watch.isOthers(said, since), watch.isOn(), awake, !replyActive, !userSpeaking, confirming == nil,
        reminders.last.map({ .now - $0 > .seconds(30) }) ?? true
      else { return }
      reminders.append(.now)
      showNotice(TalkWords.callMe(calling.current.name), goesOnceRead: true)
    }
  }

  /// What comes next needs no name. While a video is followed that is never so, as the video would answer (plan 119).
  private var isFree: Bool { nextTurnFree && !watch.isOn() }

  /// A stop phrase and nothing more, by the name it is called now.
  private func isStop(_ said: String) -> Bool { SteerWords.isStop(said, name: calling.current.matcher) }

  /// Whether the owner's words are for Sosia. With the option off, all are. With it on, only words with the name, a
  /// stop phrase, or a turn the name isn't needed for (plan 35).
  private func addressed(_ said: String, since: ContinuousClock.Instant? = nil) -> Bool {
    let calling = calling.current
    guard calling.byName || show.isOn() || isOverVideo(since: since ?? turnBegan ?? .now), !review.hears() else {
      return true
    }
    // In a presentation its own name works beside the one the owner gave it: the room only knows Sosia.
    // A video that says "stop" stops only a reply.
    return isFree || holding || isStop(said) && (!watch.isOn() || replyActive) || calling.matcher.contains(said)
      || (show.isOn() || watch.isOn()) && CallName.sosia.contains(said)
  }

  /// A turn ended or came to nothing: nothing waits for the name any more.
  private func forgetWaits() {
    cutWaitsForName = false
    startWaitsForName = false
    turnAddressed = false
  }

  /// Asleep, only a whole turn begun asleep with the name counts (plan 35): it wakes Sosia. Anything else heard asleep
  /// is dropped here, unseen and unkept.
  private func heardAsleep(_ event: ListenEvent) {
    switch event {
    case .speechStarted:
      startedAsleep = true
      speechStoppedMs = nil
    case .speechStopped(let atMs):
      speechStoppedMs = atMs
    case .speechIgnored:
      startedAsleep = false
    case .turnEnded(let atMs, let text, _):
      let arrived = ContinuousClock.now
      defer {
        startedAsleep = false
        speechStoppedMs = nil
      }
      let calling = calling.current
      guard startedAsleep, calling.byName else { return }
      let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
      let request: String?
      switch calling.matcher.heard(in: said) {
      case .none: return
      case .alone: request = nil
      case .request: request = said
      }
      let speechEnd = TurnTiming.speechEnd(
        turnEndedArrived: arrived, turnEndedMs: atMs, speechStoppedMs: speechStoppedMs)
      onCalled(NameCall(request: request, speechEnd: speechEnd))
    case .hearsEveryone:
      hearsEveryone()
    case .words, .interrupted, .turnDecision, .someoneElse:
      break
    }
  }

  // MARK: - Transcript lines

  /// The user's words as they come: the last two may still change, so they show fainter (edge-look.md §1.3).
  private func putUserLine(_ words: String, provisionalWords: Int) {
    // The island clears its notice as the user's words come.
    standingNotice = nil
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

  /// `said`: the owner spoke the words, so they count as theirs for approvals (SPEC §11). `own`: which of them do, when
  /// not all.
  private func startTurn(
    _ text: String, timing turnTiming: TurnTiming, said: Bool = true, own: String? = nil, typed: Bool = false,
    naming: ReviewTalk.Ask? = nil
  ) async {
    if said, naming == nil { replies.answer(typed: typed) }
    startingTurns += 1
    defer { startingTurns -= 1 }
    forgetMessage()
    // A turn while a reply is under way supersedes it, as talking over it would; news being said stops too.
    await cutReply(.superseded)
    await stopNews()
    nextTurnFree = false
    holding = false
    pace.turnStarted()
    turns += 1
    let mine = turns
    pointerNoticed = nil
    replyWasShown = false
    await brainStop?.value
    guard mine == turns, awake else { return }
    // The turn note, with the front window's snapshot (plan 33): a newer turn or sleep meanwhile wins.
    let left: String?
    if let naming {
      review.turnBegins()
      left = TalkWords.today(.now) + "\n" + naming.note
    } else {
      left = await onTurn(text)
    }
    guard mine == turns, awake else { return }
    let recap = transcript.recap
    // After a wake (plan 36): the recap if the brain was replaced, then what the sleep stopped.
    let restarted = recapOwed ? recap.map(startedAfresh ? TalkWords.recapWhenLong : TalkWords.recapAfterSleep) : nil
    // Task news not said yet goes to the model to say (plan 38), but never in the middle of a review.
    if !unsaid.isEmpty, naming == nil {
      newsNotes.append(TalkWords.taskNewsNote(unsaid, told: false))
      unsaid = []
    }
    let news = newsNotes.isEmpty ? nil : newsNotes.joined(separator: "\n")
    // Only the turn note may bring a how-to: the rest can hold an agent's words, or a page's.
    let note = [
      [restarted, wakeNote, news, replies.current.note, calling.current.note, cutOffNote].compactMap { $0 }.map(
        HowTo.disarmed),
      [left].compactMap { $0 },
    ].flatMap { $0 }.joined(separator: "\n")
    cutOffNote = nil
    if wakeNote != nil || restarted != nil { afterWakeTurn = mine }
    if !newsNotes.isEmpty { newsTurn = (mine, newsNotes.count) }
    questionAnswering = nil
    transcript.user(text)
    // A turn the owner didn't speak still moves the "last two turns" window on, so spoken words age out as usual.
    if let naming {
      heard.add(naming.said.first ?? "")
      for words in naming.said.dropFirst() { heard.add(words, newTurn: false) }
    } else {
      heard.add(said ? own ?? text : "")
    }
    let reply = await speaker.beginReply()
    guard mine == turns, awake else { return }
    begin(reply, isNaming: naming != nil)
    // Nobody waits for a remark's name, so it isn't in the timings.
    self.turnTiming = isNaming ? nil : turnTiming
    mark(.sent)
    interval = signposter.beginInterval("turn", id: signposter.makeSignpostID())
    let pictures = naming?.pictures.map { ImageAttachment(data: $0, mimeType: "image/jpeg") } ?? []
    let events = brain.send(
      TurnInput(text: HowTo.disarmed(text), note: note, images: pictures, recap: recap.map(HowTo.disarmed)))
    if naming == nil {
      onTurnSent()
      Task { [speaker] in await speaker.warm() }
    }
    // After the send, so the old turn is already cut when its wait ends: it can't ask the model once more.
    onUserSpoke()
    turnTask = Task { for await event in events { await self.brainSaid(event, turn: mine) } }
    guard isNaming else { return startProgress(reply: reply) }
    // The tick says it is written down. A question waits until they have stopped speaking.
    await speaker.cue(.noted, reply: reply)
    if userSpeaking, reply == self.reply, replyActive { held = held ?? [] }
  }

  /// A reply begins: nothing of the one before is left.
  private func begin(_ reply: Int, isNaming: Bool = false) {
    self.reply = reply
    replyActive = true
    brainDone = false
    talking = false
    begun = false
    acting = false
    self.isNaming = isNaming
    isShow = false
    step = nil
    chunks = HeardReply()
    replyWords = ""
    narration = Narration()
    notes = ReplyTagReader()
    saidAnything = false
    progressSaid = 0
    runningTools = [:]
    steps = []
    freshTask?.cancel()
    ownersTurn = []
    lastStepDone = false
    knocked = false
    brainSpoke = false
    quietSince = .now
    retrying = false
    slowSaid = false
    lastTold = nil
    captionUntil = .now
    idleTask?.cancel()
    replyLine = nil
    replyLineFrom = 0
    // Again: noise while the turn got ready may have brought an old question back.
    forgetMessage()
    messageFrom = 0
    messageIsOwnLine = false
    publish()
    gate.begin()
  }

  // MARK: - A presentation (plan 111)

  /// Begins a reply that says a script, with no brain behind it. It waits for what is going on; with `atOnce`, a click, it
  /// takes its place. False when it can't be had.
  func beginShow(atOnce: Bool = false) async -> Bool {
    let end = ContinuousClock.now + Self.showWait
    if atOnce { await cutReply(.superseded) }
    while awake, replyActive || startingTurns > 0 || userSpeaking || confirming != nil {
      guard .now < end, !Task.isCancelled else { return false }
      try? await Task.sleep(for: .milliseconds(100))
    }
    guard awake, !Task.isCancelled else { return false }
    startingTurns += 1
    defer { startingTurns -= 1 }
    await stopNews()
    await matchVoice()
    turns += 1
    let mine = turns
    let reply = await speaker.beginReply()
    guard mine == turns, awake else { return false }
    nextTurnFree = false
    begin(reply)
    isShow = true
    turnTiming = nil
    captionUntil = .now
    onUserSpoke()
    return true
  }

  private static let showWait: Duration = .seconds(60)

  /// Says a sentence of the script, and returns as it begins to be heard. False: the reply was cut, and nothing of the
  /// script may be said in the one that answers the question.
  func sayOfShow(_ words: String) async -> Bool {
    let mine = turns
    guard isShow, replyActive else { return false }
    // The same words again are said again.
    lastTold = nil
    return await tell(words) == .begun && mine == turns && replyActive
  }

  /// Waits until all that was said has been heard, or read. False, at once, when the reply was cut.
  func toldIsHeard() async -> Bool {
    let mine = turns
    guard isShow, replyActive else { return false }
    if !voiceOn {
      while mine == turns, replyActive, .now < captionUntil, !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(50))
      }
      return mine == turns && replyActive
    }
    // A sentence with no words: it begins where the one before ends.
    if let end = await sentenceBegins("") {
      while mine == turns, replyActive, playback.played < end, playback.isPlaying, !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(20))
      }
    }
    return mine == turns && replyActive
  }

  /// Its script is over, or it was paused: the reply ends once it has been heard.
  func endShow() async {
    guard isShow, replyActive, !brainDone else { return }
    brainDone = true
    await voice(.endOfReply, reply: reply)
  }

  private func isOnlyName(_ said: String) -> Bool {
    calling.current.matcher.heard(in: said) == .alone || CallName.sosia.heard(in: said) == .alone
  }

  /// Somebody called it, and hasn't asked yet: it stops, and what comes next needs no name.
  private func calledInShow() async {
    finishUserLine("")
    gate.speechCameToNothing()
    // Cut already when it was said over the voice, just before.
    let wasSaying = isShow
    if isShow, replyActive { await cutReply(.cutIn) }
    isShow = false
    nextTurnFree = true
    publish()
    if !replyActive { startIdle() }
    show.called(wasSaying)
  }

  /// It asked the people there something: what comes next needs no name. False: something else began meanwhile.
  func giveFloor() async -> Bool {
    await endShow()
    let mine = turns
    while awake, mine == turns, replyActive, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
    guard awake, mine == turns, startingTurns == 0 else { return false }
    isShow = false
    nextTurnFree = true
    publish()
    startIdle()
    return true
  }

  /// It is over: the next words are for Sosia only by the owner's own rules.
  func showEnded() {
    isShow = false
    guard nextTurnFree, !userSpeaking else { return }
    nextTurnFree = false
    publish()
  }

  /// The video is over (plan 119): the owner's own rules hold again, the quiet counts, and news that waited is told.
  func watchEnded() {
    nextTurnFree = false
    reminders = []
    guard awake, !replyActive, startingTurns == 0, !userSpeaking else { return }
    publish()
    startIdle()
  }

  /// Nobody took it: from here on its name is needed again.
  func takeFloor() {
    guard awake, nextTurnFree, !replyActive, startingTurns == 0, !userSpeaking else { return }
    nextTurnFree = false
    publish()
  }

  /// Nothing is being answered or begun.
  var isAnswered: Bool { !awake || !replyActive && startingTurns == 0 }

  enum Asking: Sendable { case waiting, speaking, asked }

  /// Whether the question after the name is still to come.
  func asking() -> Asking {
    guard awake, nextTurnFree, !replyActive, startingTurns == 0 else { return .asked }
    return userSpeaking ? .speaking : .waiting
  }

  /// How the room was heard, to find out why a question wasn't taken. Never the words, only how many.
  private func noteHeard(_ event: ListenEvent) {
    let what: String
    switch event {
    case .speechStarted: what = "speech"
    case .speechStopped: what = "pause"
    case .speechIgnored: what = "came to nothing"
    case .interrupted: what = "over the voice"
    case .words(_, let text, _): what = Self.count(text, isForIt: addressed(text))
    case .turnEnded(_, let text, _): what = "turn: " + Self.count(text, isForIt: addressed(text))
    case .someoneElse(_, let text, let mayBeOwner):
      what = "someone else, near \(mayBeOwner): " + Self.count(text, isForIt: addressed(text))
    case .turnDecision, .hearsEveryone: return
    }
    guard show.isOn() else {
      let isPaused = watch.isPaused(.now)
      return Self.watchLog.notice("heard \(what, privacy: .public); paused \(isPaused), replying \(self.replyActive)")
    }
    Self.showLog.notice("heard \(what, privacy: .public); speaking \(self.replyActive)")
  }

  private static func count(_ text: String, isForIt: Bool) -> String {
    "\(text.split(whereSeparator: \.isWhitespace).count) words, for Sosia \(isForIt)"
  }

  private static let showLog = Logger(subsystem: "app.sosia", category: "show")
  private static let watchLog = Logger(subsystem: "app.sosia", category: "watching")

  /// Stops saying it, at once.
  func hushShow() async {
    guard isShow, replyActive else {
      // While it was on, nothing counted the quiet.
      if awake, !replyActive, startingTurns == 0, !userSpeaking { startIdle() }
      return
    }
    await cutReply(.cutIn)
    publish()
    if !userSpeaking { startIdle() }
  }

  // MARK: - Steering

  /// Words now would steer the task under way rather than start a new turn: a tool has run, the brain isn't done,
  /// and the turn was confirmed before the user spoke (plan 17). Before that, new words still supersede it, as early
  /// start needs.
  private var steerable: Bool { replyActive && !brainDone && acting && gate.isConfirmed }

  /// Sends the user's words to the brain for its next tool boundary, without stopping the turn. Returns false if
  /// the turn ended meanwhile: the words then start a new one.
  private func steer(_ text: String, said: Bool = true, own: String? = nil, typed: Bool = false) async -> Bool {
    if said { replies.answer(typed: typed) }
    let mine = turns
    steersComing += 1
    defer { steersComing -= 1 }
    let pointed = await onSteer(text)
    // The turn may have ended, or another begun, while the screen was read.
    guard mine == turns, awake, replyActive else { return false }
    let note = [replies.current.note, TalkWords.steerNote, cutOffNote, pointed].compactMap { $0 }.joined(
      separator: "\n")
    // A takeover's pause isn't lifted here: a step on its way stays checked against it (SPEC §11). The user's next
    // turn lifts it, as before.
    guard await brain.steer(TurnInput(text: HowTo.disarmed(text), note: HowTo.disarmed(note))), mine == turns, awake,
      replyActive
    else { return false }
    Self.log.info("steered")
    steers += 1
    onUserSpoke()
    cutOffNote = nil
    // The user has spoken past it. One still being written goes on.
    if message?.isDone == true { forgetMessage() }
    narration.steered()
    transcript.user(text)
    if said { heard.add(own ?? text, newTurn: false) }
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
    await stopNews()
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
    cutOffNote = TalkWords.cutOff(heard: heardWords, unheard: unheard, wasReading: chunks.hasPrivate) ?? cutOffNote
    record(heardWords)
    keepHeardLine(heardWords, unheard: unheard)
    endMessage()
    let reply = await speaker.beginReply()
    letGoOfSentences()
    guard replyActive else { return }
    self.reply = reply
    chunks = HeardReply()
    replyWords = ""
    messageFrom = 0
    replyLine = nil
    replyLineFrom = 0
    replyLineShown = 0
    talking = false
    knocked = false
    held = nil
    // A held note half shown lost the rest of its words with the speech.
    if noteOut, !notes.isOpen { await show(.cut) }
    if cardOut, !notes.isOpen { await showCard(.cut) }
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
    // Shown on screen, everything shown was seen; only words held back were not.
    if !voiceOn { return (replyWords, !narration.held.isEmpty) }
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

  /// The event shows the model read the turn: it said or did something, or finished. An interrupted or failed turn
  /// may never have reached it.
  private static func answered(_ event: BrainEvent) -> Bool {
    switch event {
    case .words, .toolStarted, .toolFinished, .done(.completed), .done(.refused): true
    case .usage, .retrying, .restarted, .round, .done(.interrupted), .done(.failed): false
    }
  }

  private func brainSaid(_ event: BrainEvent, turn: Int) async {
    guard turn == turns, replyActive else { return }
    // The brain answered the turn that carried the wake note and the recap (plan 36): they are delivered.
    if afterWakeTurn == turn, Self.answered(event) {
      afterWakeTurn = nil
      wakeNote = nil
      recapOwed = false
    }
    // The same for task news (plan 38): news that came since stays for the next turn.
    if let carried = newsTurn, carried.turn == turn, Self.answered(event) {
      newsTurn = nil
      newsNotes.removeFirst(min(carried.count, newsNotes.count))
    }
    let reply = self.reply
    switch event {
    case .words(let text):
      mark(.firstText)
      guard await take(notes.read(text), turn: turn) else { return }
    case .toolStarted(let call, let summary):
      // A note ends with its message.
      guard await take(notes.end(), turn: turn) else { return }
      turnTiming?.tools += 1
      acting = true
      mark(.firstTool)
      // Words before the first tool are said now, while it runs (SPEC §9.5); words between tools are not.
      narration.toolStarted()
      runningTools[call.id] = .now
      steps.append(summary)
      if call.name == SosiaToolHost.waitTool {
        ownersTurn.insert(call.id)
        // What to do stays up for as long as the user has to do it, even if its reading time had begun.
        messageHold?.cancel()
      } else {
        turnTiming?.toolStarted(call.id)
      }
      endMessage()
      await voice(.endOfMessage, reply: reply)
      step = summary
      // One that explains goes on talking as it draws (plan 99).
      if call.arguments["say"] == nil { talking = false }
      begun = true
      publish()
    case .toolFinished(let id, let ok):
      lastStepDone = ok
      // A call cancelled before it started finishes without a start: it changes nothing that runs.
      let ran = runningTools.removeValue(forKey: id) != nil
      turnTiming?.toolFinished(id)
      if ownersTurn.remove(id) != nil {
        turnTiming?.ownerFinished()
        // Their turn is over: Sosia is at work again, and says so (plan 118).
        if ownersTurn.isEmpty { step = nil }
        publish()
        // The words that went with the wait have been acted on: from now they have their reading time.
        holdMessage()
      }
      // The quiet that counts towards a progress line starts when the step is over (plan 22). One that was skipped never ran:
      // a row of them kept a minute's silence going (plan 100).
      if ran { quietSince = .now }
    case .usage(let usage):
      guard usage.status == .warning else { return }
      let window = "\(usage.window ?? "")@\(usage.resetsAt?.timeIntervalSince1970 ?? 0)"
      if warnedWindows.insert(window).inserted { showNotice(TalkWords.usageWarning(usage, brain.maker)) }
    case .round(let round):
      turnTiming?.round(round)
      if let size = round.input { talkSize = size }
    case .restarted:
      // The rest of a note, or of words still held, isn't coming: what comes now is a new reply's.
      await cutTags(reply: reply)
      narration.toolStarted()
    case .retrying:
      guard !retrying else { return }
      retrying = true
      let wait = timing.slowAfter
      Task {
        try? await Task.sleep(for: wait)
        await self.slowCheck(reply: reply)
      }
    case .done(let end):
      if end == .completed {
        // A last piece still being explained is part of the reply.
        await onFinish()
        guard turn == turns, replyActive else { return }
      } else {
        onCut()
      }
      let reply = self.reply
      markFirstSeen()
      mark(.done)
      turnTiming?.end = TurnTiming.End(end)
      brainDone = true
      progressTask?.cancel()
      // A note ends with its reply; one a failure or refusal cut short goes.
      if end == .completed {
        guard await take(notes.end(), turn: turn) else { return }
      } else {
        await cutTags(reply: reply)
        guard reply == self.reply, replyActive else { return }
      }
      // Held words go out only when the reply finished: a failure or refusal may have cut them short.
      let last = narration.end()
      if end == .completed, !last.isEmpty {
        await sayWords(last, reply: reply)
        guard reply == self.reply, replyActive else { return }
      }
      // Something was done and there is nothing to say: a soft knock says it is done (quiet-replies.md §1).
      // Not over a video: its note has said so.
      if !isNaming, !watch.isOn(), Self.knocks(end, brainSpoke: brainSpoke, lastStepDone: lastStepDone) {
        knocked = true
        await voice(.cue(.done), reply: reply)
        guard reply == self.reply, replyActive else { return }
      }
      switch end {
      case .completed, .interrupted: break
      case .refused: await say(TalkWords.refused, reply: reply)
      // The remark is kept; the next one asks again.
      case .failed(let words) where isNaming: showNotice(words)
      case .failed(let words): await say(words, reply: reply)
      }
      await voice(.endOfReply, reply: reply)
    }
  }

  /// A note or card that is open goes, cut short.
  private func cutTags(reply: Int) async {
    let cut = notes.cut
    notes = ReplyTagReader()
    switch cut {
    case .card(let piece)?: await voice(.card(piece), reply: reply)
    case .note(let piece)?: await voice(.note(piece), reply: reply)
    case .say?, nil: break
    }
  }

  /// Says or shows what came: a note's pieces go to the screen, the rest is the reply. A note waits for nothing but a
  /// held reply: it isn't talk between steps, as it stays to be read. Returns false when the reply was cut meanwhile.
  private func take(_ pieces: [ReplyTagReader.Piece], turn: Int) async -> Bool {
    for piece in pieces {
      switch piece {
      case .say(let text):
        // The empty lines round a note are no words.
        if text.allSatisfy(\.isWhitespace), replyWords.isEmpty, narration.held.isEmpty { continue }
        if let now = narration.words(text, after: replyWords) { await sayWords(now, reply: reply) }
      case .note(let note):
        quietSince = .now
        switch note {
        case .open: noteHasWords = false
        case .words(let words): noteHasWords = noteHasWords || !words.allSatisfy(\.isWhitespace)
        case .close:
          narration.sosiaSpoke()
          // A note counts as a step done, so a turn that only wrote one ends with the knock, held or not.
          if noteHasWords { lastStepDone = true }
        case .cut: break
        }
        await voice(.note(note), reply: reply)
      case .card(let card):
        quietSince = .now
        switch card {
        case .open(let attributes): noteHasWords = WidgetRequest.isLive(attributes)
        case .words(let words): noteHasWords = noteHasWords || !words.allSatisfy(\.isWhitespace)
        case .close:
          narration.sosiaSpoke()
          // As a note's: a turn that only showed one ends with the knock, held or not.
          if noteHasWords { lastStepDone = true }
        case .cut: break
        }
        await voice(.card(card), reply: reply)
      }
      guard turn == turns, replyActive else { return false }
    }
    return true
  }

  /// A note the brain writes as it speaks (plan 54). On screen it is as good as heard: talking now no longer holds
  /// the reply.
  private func show(_ note: TagPiece) async {
    let mine = turns
    switch note {
    case .open: noteOut = true
    case .close, .cut: noteOut = false
    case .words: break
    }
    guard await onNote(note), mine == turns, case .words = note else { return }
    begun = true
    saidAnything = true
  }

  /// A widget the brain writes, or asks Sosia to fill (plan 57). The reply waits for its facts, so the line that goes with
  /// them is part of the reply.
  private func showCard(_ piece: TagPiece) async {
    let mine = turns
    switch piece {
    case .open(let attributes):
      cardOut = true
      if let request = try? WidgetRequest(attributes) {
        step = request.doing
        publish()
      }
    case .close:
      cardOut = false
      cardFilling = true
    case .cut: cardOut = false
    case .words: break
    }
    let answer = await onCard(piece)
    guard mine == turns else { return }
    cardFilling = false
    guard replyActive else { return }
    // The owner may have talked over the speech meanwhile, while the work went on: then it goes with what is said next.
    let reply = reply
    if piece == .close, step != nil {
      step = nil
      publish()
    }
    if let trouble = answer.trouble {
      lastStepDone = false
      return await say(trouble, reply: reply, ahead: true)
    }
    guard answer.isShown else { return }
    mark(.firstWidget)
    begun = true
    saidAnything = true
    // On screen it is there to read; spoken, its facts are said.
    if let line = answer.spoken, replies.current == .spoken {
      brainSpoke = true
      await say(line, reply: reply, ahead: true)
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
    if messageIsOwnLine {
      messageIsOwnLine = false
      endMessage()
    }
    saidAnything = true
    if !brainSpoke { brainSpoke = Speakable.from(text).contains { $0.isLetter || $0.isNumber } }
    replyWords += text
    quietSince = .now
    if held == nil { showWords() }
    await voice(.text(text), reply: reply)
  }

  /// Has Sosia's own voice say something the model isn't told (plan 114): it isn't in the transcript, nor in what the model
  /// hears of a reply that was cut off. False when replies are shown, not spoken, or the turn is over.
  func readAloud(_ sentences: [String]) async -> Bool {
    guard replyActive, replies.current == .spoken else { return false }
    endMessage()
    (saidAnything, brainSpoke, messageIsOwnLine) = (true, true, true)
    quietSince = .now
    chunks.hasPrivate = true
    await voice(.aloud(sentences), reply: reply)
    return true
  }

  /// Says a sentence that goes with a piece of a drawing, after what is being said, and returns as it begins to be heard,
  /// so the piece is drawn as it is explained (plan 99). While the owner speaks it waits: their words may change it.
  func tell(_ words: String) async -> Told {
    let (mine, before) = (turns, steers)
    guard await ownerIsDone(in: mine) else { return .over }
    guard steers == before else { return .spokenOver }
    // The reply ended before its last piece was drawn: it is drawn without a word.
    guard replyActive, words != lastTold else { return .begun }
    if replies.current == .onScreen {
      // It is read, not heard, so the one before has its time.
      try? await Task.sleep(until: captionUntil)
      guard mine == turns, replyActive, !Task.isCancelled else { return .over }
      captionUntil = .now + timing.captionTime(words)
    }
    lastTold = words
    mark(.firstWord)
    endMessage()
    (saidAnything, brainSpoke, messageIsOwnLine) = (true, true, false)
    replyWords += replyWords.isEmpty ? words : " " + words
    narration.sosiaSpoke()
    quietSince = .now
    if held == nil {
      showWords()
      endMessage()
    }
    let reply = reply
    if let start = await sentenceBegins(words) {
      let end = ContinuousClock.now + timing.sentenceWait
      while playback.played < start, reply == self.reply, playback.isPlaying, .now < end, !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(10))
      }
    }
    guard await ownerIsDone(in: mine) else { return .over }
    guard steers == before else {
      lastTold = nil
      return .spokenOver
    }
    return .begun
  }

  /// Has a sentence said after what is being said. Where it begins in what is played; nil when the reply ended first.
  private func sentenceBegins(_ words: String) async -> Int? {
    sentenceSerial += 1
    let (began, sink) = AsyncStream.makeStream(of: Int.self)
    sentences[sentenceSerial] = sink
    let reply = reply
    // A voice that has stopped for some other reason, such as headphones pulled out, doesn't hold the drawing for ever.
    let limit = Task {
      try? await Task.sleep(for: timing.sentenceWait)
      if !Task.isCancelled { sink.finish() }
    }
    await voice(.sentence(words, id: sentenceSerial), reply: reply)
    defer { limit.cancel() }
    return await began.first(where: { _ in true })
  }

  /// Waits while the owner speaks, or while what they said is on its way to the brain. False once the turn is over.
  private func ownerIsDone(in turn: Int) async -> Bool {
    let end = ContinuousClock.now + timing.ownerWait
    while turn == turns, awake, !Task.isCancelled {
      guard replyActive, userSpeaking || steersComing > 0, .now < end else { return true }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return false
  }

  /// The reply they were in is over: nobody waits for them.
  private func letGoOfSentences() {
    sentences.values.forEach { $0.finish() }
    sentences = [:]
  }

  /// Sosia's own words in the reply, said and shown as if the brain had said them.
  /// `ahead`: before what a held reply still keeps, as it belongs to what was just let go.
  private func say(_ words: String, reply: Int, ahead: Bool = false) async {
    endMessage()
    messageIsOwnLine = true
    replyWords += replyWords.isEmpty ? words : " " + words
    narration.sosiaSpoke()
    if held == nil {
      showWords()
      endMessage()
    }
    if ahead, held != nil {
      held?.insert(contentsOf: [.text(words + " "), .endOfMessage], at: 0)
      return
    }
    await voice(.text(words + " "), reply: reply)
    await voice(.endOfMessage, reply: reply)
  }

  /// The reply's words so far, in the transcript and, with replies on screen, its current message on the screen.
  private func showWords() {
    putReplyLine(replyWords)
    guard replies.current == .onScreen else { return }
    let words = String(replyWords.dropFirst(min(messageFrom, replyWords.count)))
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty else { return }
    // Shown is as good as heard: talking now no longer holds the reply.
    begun = true
    replyWasShown = true
    if let message, !message.isDone {
      show(ShownReply(id: message.id, text: words))
    } else {
      messageSerial += 1
      show(ShownReply(id: messageSerial, text: words))
    }
  }

  private func show(_ new: ShownReply) {
    messageHold?.cancel()
    guard new != message else { return }
    message = new
    sink.yield(.reply(new))
  }

  /// The message being written is whole: a tool started, Sosia's own line was said, or the reply is over. What comes
  /// next is a new message, so this one can't be shown again once it has gone (plan 56). VoiceOver hears it once,
  /// whole: the screen is the only way it reaches the user.
  private func endMessage() {
    messageFrom = replyWords.count
    guard var done = message, !done.isDone else { return }
    done.isDone = true
    show(done)
    sink.yield(.announce(done.text))
    holdMessage()
  }

  /// A finished message stays for its reading time, unless the user speaks or the next one replaces it first. A
  /// question stays until then, and one that goes with a wait for the user's own step until the wait is over.
  private func holdMessage() {
    guard let message, message.isDone, ownersTurn.isEmpty, !Caption.looksLikeQuestion(message.text) else { return }
    messageHold?.cancel()
    let wait = timing.readingTime(message.text)
    messageHold = Task {
      try? await Task.sleep(for: wait)
      if Task.isCancelled { return }
      self.messageRead(message.id)
    }
  }

  private func messageRead(_ id: Int) {
    guard message?.id == id else { return }
    forgetMessage()
  }

  /// The turn is over with a question on screen: it waits for the answer, and goes when the user speaks or Sosia
  /// sleeps (plan 22).
  private func waitForAnswer() {
    guard var question = message, Caption.looksLikeQuestion(question.text) else { return }
    question.asks = true
    show(question)
  }

  /// The message is done with: it has been read, the user spoke after it, or a new turn or sleep came.
  private func forgetMessage() {
    messageHold?.cancel()
    guard message != nil else { return }
    message = nil
    sink.yield(.reply(nil))
  }

  /// Shows `text` on the island, or clears it with nil.
  private func notify(_ text: String?) {
    lastNotice = text
    sink.yield(.notice(text))
  }

  /// A notice from outside the reply: the microphone, the user taking over, usage. It stays until the user speaks or
  /// another replaces it. One that goes by itself once read gives way to the one that was up.
  private func showNotice(_ text: String, goesOnceRead: Bool = false) {
    noticeHold?.cancel()
    notify(text)
    guard goesOnceRead else {
      standingNotice = text
      return
    }
    let wait = timing.readingTime(text)
    noticeHold = Task {
      try? await Task.sleep(for: wait)
      if Task.isCancelled { return }
      if self.lastNotice == text { self.notify(self.standingNotice) }
    }
  }

  /// A word or so said while a reply is on screen and no task runs: talk back ("ok"), not a turn. A stop phrase or a
  /// pace phrase still counts. Two words, or a stop phrase, is what the listener needs to cut in over the voice (SPEC §6).
  private func isBackchannel(_ said: String) -> Bool {
    guard replyActive, !acting, replyWasShown, !said.isEmpty else { return false }
    guard !isStop(said), SteerWords.pace(said) == nil else { return false }
    return said.split(whereSeparator: \.isWhitespace).count < 2
  }

  /// The speaker says words only with replies spoken. Matched before each piece of text, so a change takes effect
  /// from the next words.
  private func matchVoice() async {
    let on = replies.current == .spoken
    guard on != voiceOn else { return }
    voiceOn = on
    await speaker.speakWords(on)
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
    case .text(let text):
      await matchVoice()
      await speaker.text(text, reply: reply)
    case .aloud(let sentences):
      await matchVoice()
      await speaker.aloud(sentences, reply: reply)
    case .sentence(let words, let id):
      await matchVoice()
      await speaker.sentence(words, id: id, reply: reply)
    case .cue(let cue): await speaker.cue(cue, reply: reply)
    case .endOfMessage: await speaker.endOfMessage(reply: reply)
    case .endOfReply: await speaker.endOfReply(reply: reply)
    case .note(let note): await show(note)
    case .card(let card): await showCard(card)
    }
  }

  /// Lets a held reply go on, in order: whatever arrives meanwhile queues behind what was kept.
  private func release() async {
    let reply = reply
    // The speaker drops an old reply's words by its number; a note has none.
    while held != nil, replyActive, reply == self.reply {
      guard let item = held?.first else {
        held = nil
        if !replyWords.isEmpty { showWords() }
        if messageIsOwnLine || brainDone { endMessage() }
        return
      }
      held?.removeFirst()
      await deliver(item, reply: reply)
    }
  }

  private func slowCheck(reply: Int) async {
    guard reply == self.reply, replyActive, !brainDone, !saidAnything, !slowSaid, !isNaming else { return }
    slowSaid = true
    await say(TalkWords.slow(brain.maker), reply: reply)
  }

  /// Stops the reply under way, if any: the speaker fades out, the brain is interrupted and the next turn is told
  /// where the user cut in. `why` goes in the timing line.
  private func cutReply(_ why: TurnTiming.End) async {
    guard replyActive else { return }
    onCut()
    turnTiming?.end = why
    pace.turnCut()
    markFirstSeen()
    gate.end()
    let (heardWords, unheard) = heardSoFar()
    // A note from talking over the speech earlier in this turn stands if nothing more was cut, or nothing more was said.
    if cutOffNote == nil || !chunks.isEmpty {
      cutOffNote = TalkWords.cutOff(heard: heardWords, unheard: unheard, wasReading: chunks.hasPrivate) ?? cutOffNote
    }
    record(heardWords)
    keepHeardLine(heardWords, unheard: unheard)
    let brainWasDone = brainDone || isShow
    if isShow { show.cut() }
    endMessage()
    endReply()
    turns += 1
    notes = ReplyTagReader()
    await speaker.interrupt()
    if !brainWasDone {
      let previous = brainStop
      brainStop = Task { [brain] in
        await previous?.value
        await brain.interrupt()
      }
    }
    // A note half written goes with its reply.
    if noteOut { await show(.cut) }
    if cardOut || cardFilling {
      cardOut = false
      cardFilling = false
      _ = await onCard(.cut)
    }
  }

  private func endReply() {
    finishTiming()
    letGoOfSentences()
    replyActive = false
    talking = false
    held = nil
    step = nil
    if !ownersTurn.isEmpty {
      ownersTurn = []
      holdMessage()
    }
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
      // Shown, not said: Sosia is still at work until the reply ends. The timing line's first audio is then the
      // first words out, so a superseded turn whose words were shown isn't counted as a wasted start.
      if voiceOn { talking = true } else { self.mark(.firstAudio) }
      quietSince = .now
      publish()
    case .sentenceBegan(_, let id, let mark): sentences.removeValue(forKey: id)?.yield(mark)
    case .replyQueued(let reply, let mark) where reply == newsReply:
      let playback = playback
      Task {
        await playback.waitUntilPlayed(mark)
        self.newsPlayed(reply)
      }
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
    // Shown on screen, the record is what was shown: the chunker's spoken limit doesn't apply.
    record(voiceOn ? chunks.all : replyWords)
    nextTurnFree = Caption.looksLikeQuestion(replyWords)
    endMessage()
    waitForAnswer()
    endReply()
    if !nextTurnFree { onOver() }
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
  /// again, or nil once the turn is over or has had its lines. Only with replies spoken, and not while a tool runs:
  /// then the user can see Sosia working (docs/research/quiet-island.md §1). With replies on screen it waits, so a
  /// switch back to speech mid-turn brings the lines back.
  private func progressTick(reply: Int) async -> Duration? {
    guard reply == self.reply, replyActive, !brainDone, progressSaid < timing.progressLimit else { return nil }
    let now = ContinuousClock.now
    let toolShowing = runningTools.values.contains { now - $0 < timing.toolQuiet } || !ownersTurn.isEmpty
    if replies.current != .spoken || playback.isPlaying || userSpeaking || confirming != nil || toolShowing
      || isPaused()
    {
      quietSince = now
      return .milliseconds(500)
    }
    let hush = quietSince + timing.hushAfter
    if talking, now >= hush {
      talking = false
      publish()
    }
    let due = quietSince + timing.progressAfter
    if now < due { return (talking ? min(hush, due) : due) - now }
    progressSaid += 1
    quietSince = now
    // Said like any of Sosia's words, so the transcript has it too.
    await say(TalkWords.progress(step: step), reply: reply)
    return timing.progressAfter
  }

  private func startIdle() {
    // Sosia came to rest: task news waiting is said now (plan 38).
    // Not over a review: it is told in the first turn after.
    let isReviewing = review.isOn()
    if isReviewing { Task { await nameRemarks() } } else if !unsaid.isEmpty { Task { await tellNews() } }
    freshenWhenQuiet()
    idleTask?.cancel()
    // A presentation stays until its owner ends it, however long the room is quiet. So does a video.
    guard let wait = isReviewing ? review.quiet : show.isOn() || watch.isOn() ? nil : idleAfter, !typing, !isReading
    else {
      return
    }
    idleTask = Task {
      try? await Task.sleep(for: wait)
      if Task.isCancelled { return }
      self.idleDue()
    }
  }

  private func idleDue() {
    guard awake, !replyActive, !userSpeaking, !typing, !isReading, confirming == nil, !watch.isOn() else { return }
    // Looking takes time, so a review pauses first, and only then may Sosia go to sleep (plan 106).
    if review.isOn() {
      review.pause()
      showNotice(TalkWords.reviewPaused)
      return startIdle()
    }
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
    } else if replyActive && !ownersTurn.isEmpty {
      update = .phase(.waiting, step: step, isOwners: true)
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
