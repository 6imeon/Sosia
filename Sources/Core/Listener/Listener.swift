// Ported from Spark: backend/src/Spark.Speech/Listening/Listener.cs, line by line. Same settings (SPEC §6.1).
// Not from Spark, and marked where they are: hold-to-talk (plan 69), "Only my voice" (plan 83), a stop
// phrase that cuts in however short it is (plan 100), a name that does the same (plan 111), and Silero left alone while it is
// quiet (plan 123), which changes no decision.
import AudioIO
import Foundation
import SpeechModels

/// One stream of listening, with the values speechy's `fast` profile measured on Pipecat 1.12.0:
///
/// - Silero on every 32 ms window; speech is confidence 0.7 (0.85 while the assistant speaks) and loudness 0.6, for
///   0.2 s to start and 0.2 s of silence to stop;
/// - at each pause, Parakeet's words for the turn so far, from 1 s before its speech started, taken on the second
///   window of the pause (64 ms in, 128 ms before the stop) and used at the stop unless speech resumed;
/// - Smart Turn at each stop, on the turn from 0.7 s before its speech started, at most its last 8 s;
/// - if it says unfinished, the turn ends 0.3 s after the stop when the words end a sentence, else after 3 s of silence;
/// - speech that starts while the assistant speaks interrupts only once it has lasted 0.4 s and has two words;
///   otherwise it's dropped. A stop phrase said alone is enough by itself (plan 100, not in Spark).
///
/// Parakeet hears the whole turn rather than each stretch of speech alone: the words before a pause mid-sentence are a
/// fragment, which it gets wrong without what follows. A turn past 10 s keeps its words at the next pause and goes on
/// from there, so each pass stays short. Time is counted in samples heard, not on the clock, so the decisions follow the
/// audio exactly however it arrives. Not for concurrent use: one owner feeds it.
public final class Listener {
  /// 16 kHz: AudioIO's frames, and what every model here takes.
  public static let sampleRate = listeningSampleRate
  private static let window = 512
  private static let confidence: Float = 0.7
  private static let confidenceWhileAssistantSpeaks: Float = 0.85
  private static let minVolume = 0.6
  private static let volumeSmoothing = 0.2
  // Pipecat rounds 0.2 s to whole windows: round(0.2 / 0.032) = 6.
  private static let startWindows = 6
  private static let stopWindows = 6
  private static let sileroResetEvery: Int64 = 5 * 16_000
  private static let turnPreRoll: Int64 = 16_000 * 7 / 10
  private static let turnWindow: Int64 = 8 * 16_000
  private static let finishedAbove: Float = 0.5
  // Pipecat's 1 s: over the assistant's voice the raised threshold can start Listening a second after the first word.
  private static let wordsPreRoll: Int64 = 16_000
  private static let earlyWordsAfter: Int64 = 16_000 * 5 / 100
  private static let keepWordsAfter: Int64 = 10 * 16_000
  private static let maxWords: Int64 = 30 * 16_000
  private static let finishedSentenceWait: Int64 = 16_000 * 3 / 10
  private static let hardEnd: Int64 = 3 * 16_000
  // 0.4 s of speech in all, of which the 0.2 s before Listening began already count.
  private static let interruptAfter: Int64 = 16_000 * 2 / 10
  private static let interruptMinWords = 2
  // Not in Spark: "stop" is one word, and shorter than that. Said alone it cuts in too (plan 100).
  private static func cutsIn(_ text: String, longEnough: Bool = true) -> Bool {
    StopWords.isStop(text) || longEnough && countWords(text) >= interruptMinWords
  }
  // Speech this short over the assistant's voice is heard once more from just before it began: the second before that holds
  // the assistant's own words, when some of them reach the microphone, and a "stop" is lost among them.
  private static let shortSpeech: Int64 = 2 * 16_000
  private static let beforeStop: Int64 = 16_000 * 2 / 10
  // A quick "stop" can be over before speech counts as begun: from three windows of it, it is heard this much later.
  private static let quickWindows = 3
  private static let afterQuick: Int64 = 16_000 * 15 / 100
  // Not in Spark: a name called over the assistant's voice (plan 111). Said alone it may be written wrong and be dropped; what
  // follows within this much is heard again together with it, as Parakeet gets a name right in a sentence.
  private static let nameWaits: Int64 = 16_000 * 5 / 2
  private static let longestCall: Int64 = 10 * 16_000
  // Not in Spark: hold-to-talk. People often start on the word as they press, and less than this holds no word.
  private static let holdPreRoll: Int64 = 16_000 * 3 / 10
  private static let shortestHold: Int64 = 16_000 * 3 / 10
  // Not in Spark: "Only my voice". How far back the owner can have begun, in speech that somebody else started.
  private static let ownerPreRoll: Int64 = 3 * 16_000
  // Somebody else's stop is no longer than this, with the quiet at its ends.
  private static let longestStop = 2 * 16_000
  // The quiet Smart Turn hears after the owner's last word when somebody else goes on.
  private static let quietAfterOwner: Int64 = 16_000 * 2 / 10

  private enum Vad { case quiet, starting, speaking, stopping }

  /// A turn from its first speech to its end; `gated` while it began over the assistant's voice and hasn't yet
  /// interrupted.
  private final class Turn {
    let start: Int64
    var gated: Bool
    /// Where its first speech began, or the short sound before it that may have been the name (plan 111).
    var from: Int64
    /// The words of the turn's earlier stretches, kept once it passed 10 s.
    var kept: [String] = []
    /// The words of the stretch since then, at its last pause.
    var latest = ""
    /// When speech last stopped, while the turn waits for more; nil while speaking.
    var stoppedAt: Int64?
    var wait: Int64 = 0
    /// With "Only my voice", the owner's parts of the sound the latest words were taken from.
    var owners: OwnerFilter.Parts?

    init(start: Int64, gated: Bool, from: Int64) {
      self.start = start
      self.from = from
      self.gated = gated
    }

    var text: String { (kept + [latest]).filter { !$0.isEmpty }.joined(separator: " ") }
  }

  private let models: any ListeningModels
  private let detector: QuietWindows
  private let vocabulary: Vocabulary
  /// "Only my voice" (plan 83; not in Spark); nil hears everybody.
  private var filter: OwnerFilter?
  /// Whether words hold the name somebody calls it by; nil when no name is waited for (plan 111; not in Spark).
  private var isCalled: ((String) -> Bool)?
  /// A sound over the assistant's voice that was dropped, and when: it may have been the name.
  private var dropped: (from: Int64, at: Int64)?
  private let emit: (ListenEvent) -> Void
  private var audio = AudioHistory()
  private var window = [Float](repeating: 0, count: Listener.window)
  private var windowFill = 0

  private var vad = Vad.quiet
  private var startCount = 0
  private var stopCount = 0
  private var volume = 0.0
  private var sileroSince: Int64 = 0

  private var assistantSpeaking = false
  private var muted = false
  /// The hold-to-talk key is down (plan 69; not in Spark).
  private var held = false
  /// From here on the key says who is speaking.
  private var heldFrom: Int64 = 0

  private var turn: Turn?
  // Where the audio for the turn's next words begins; nil between turns, and after words were kept until speech resumes.
  private var wordsFrom: Int64?
  // No words are taken from before here: the end of the last turn, or of words already kept.
  private var wordsDone: Int64 = 0
  private var pauseAt: Int64?
  private var early: (text: String, ms: Double)?
  private var longEnoughAt: Int64?
  private var longEnough = false
  /// Where the speech under way began, from its first window.
  private var speechFrom: Int64 = 0
  /// Sound over the assistant's voice too short to be speech, and when to hear whether it was a stop.
  private var quick: (from: Int64, at: Int64)?

  /// The models' weights may have left memory while nobody spoke: they come back now, not at the first words.
  func getReady() throws { try models.getReady() }

  public init(models: any ListeningModels, vocabulary: Vocabulary, emit: @escaping (ListenEvent) -> Void) throws {
    self.models = models
    detector = QuietWindows(try models.newVoiceDetector())
    self.vocabulary = vocabulary
    self.emit = emit
  }

  /// Samples heard, not counting any while muted.
  public var heard: Int64 { audio.end }

  public private(set) var turns = 0
  public private(set) var interruptions = 0

  /// PCM16 at 16 kHz, in frames of any length.
  public func hear(_ pcm: UnsafeBufferPointer<Int16>) throws {
    try hear(count: pcm.count) { Float(pcm[$0]) / 32768 }
  }

  /// Float samples at 16 kHz in −1…1, in frames of any length.
  public func hear(_ samples: UnsafeBufferPointer<Float>) throws {
    try hear(count: samples.count) { samples[$0] }
  }

  /// A model that fails drops the turn in progress (`speechIgnored`), and listening goes on: the rest of the frame is
  /// still heard, so time stays exact. The first failure is thrown once the frame is done. (Spark let the exception end
  /// the call; Sosia keeps listening.)
  private func hear(count: Int, sample: (Int) -> Float) throws {
    if muted { return }
    var failure: (any Error)?
    var next = 0
    while next < count {
      let take = min(count - next, Self.window - windowFill)
      for i in 0..<take { window[windowFill + i] = sample(next + i) }
      windowFill += take
      next += take
      if windowFill < Self.window { break }
      windowFill = 0
      window.withUnsafeBufferPointer { audio.append($0) }
      do {
        try step()
      } catch {
        failure = failure ?? error
        dropTurn(audio.end)
      }
    }
    if let failure { throw failure }
  }

  /// After a failed model call: the turn so far is dropped, so nothing waits on a turn that can't end and its audio is
  /// let go.
  private func dropTurn(_ now: Int64) {
    held = false
    if turn != nil || wordsFrom != nil { emit(.speechIgnored(atMs: Self.msOfAudio(now))) }
    forget(now)
    (early, pauseAt, longEnoughAt, quick) = (nil, nil, nil, nil)
    audio.forgetBefore(max(0, now - Self.turnPreRoll))
  }

  /// Whether the assistant's voice is playing to the person: speech then has to interrupt it.
  public func assistantSpeaking(_ speaking: Bool) {
    assistantSpeaking = speaking
    if speaking { longEnough = false }
  }

  /// From here only this voice counts (plan 83; not in Spark), or everybody's with nil. The turn under way goes on.
  public func onlyVoice(_ voice: VoicePrint?) {
    filter = nil
    guard let voice else { return }
    do { filter = OwnerFilter(owner: voice, printer: try models.newVoicePrinter()) } catch { hearEveryone() }
  }

  /// While others are in the room only a name counts, and then it cuts in by itself, as a stop does (plan 111; not in Spark).
  public func waitForName(_ isCalled: ((String) -> Bool)?) { (self.isCalled, dropped) = (isCalled, nil) }

  /// The voice model failed: hearing somebody else is better than not hearing the owner.
  private func hearEveryone() {
    filter = nil
    emit(.hearsEveryone(atMs: Self.msOfAudio(audio.end)))
  }

  /// Muting the microphone drops what's been heard of the turn, and nothing is heard until it's unmuted.
  public func mute(_ muted: Bool) {
    self.muted = muted
    if !muted { return }
    held = false
    turn = nil
    wordsFrom = nil
    wordsDone = audio.end
    pauseAt = nil
    early = nil
    longEnoughAt = nil
    quick = nil
    windowFill = 0
    (vad, startCount, stopCount) = (.quiet, 0, 0)
    detector.reset()
    filter?.reset()
  }

  /// Hold-to-talk (plan 69; not in Spark). While the key is down everything heard is one turn, however soft and with
  /// any pauses: neither Silero nor Smart Turn is asked. Letting go ends it at once.
  public func hold(_ on: Bool) throws {
    guard on != held, !(on && muted) else { return }
    held = on
    let now = audio.end
    if on {
      emit(.speechStarted(atMs: Self.msOfAudio(now)))
      if assistantSpeaking { emit(.interrupted(atMs: Self.msOfAudio(now))) }
      let turn = turn ?? Turn(start: now, gated: false, from: now)
      (turn.gated, turn.stoppedAt) = (false, nil)
      self.turn = turn
      heldFrom = max(now - Self.holdPreRoll, audio.start)
      if wordsFrom == nil { wordsFrom = max(heldFrom, wordsDone) }
    } else {
      do { try holdWords(now) } catch {
        dropTurn(now)
        throw error
      }
      // A cough or a rustle can come out as a full stop.
      if let turn, !turn.text.contains(where: { $0.isLetter || $0.isNumber }) { (turn.kept, turn.latest) = ([], "") }
      endTurn(now, reason: .released)
    }
    (early, pauseAt, longEnoughAt, longEnough, quick) = (nil, nil, nil, false, nil)
    (vad, startCount, stopCount) = (.quiet, 0, 0)
    detector.reset()
    filter?.reset()
  }

  private func holdWords(_ now: Int64) throws {
    guard let turn, let from = wordsFrom, now - from >= Self.shortestHold else { return }
    let words = try wordsOf(from: from, to: now, anyoneFrom: heldFrom)
    turn.latest = words.text
    keepWords(now)
    wordsFrom = now
    if !turn.text.isEmpty { emit(.words(atMs: Self.msOfAudio(now), text: turn.text, ms: words.ms)) }
  }

  private func step() throws {
    let now = audio.end
    if held {
      if let from = wordsFrom, now - from >= Self.maxWords { try holdWords(now) }
      audio.forgetBefore(max(0, min(wordsFrom ?? now, now - Self.turnPreRoll)))
      return
    }
    // Spark asks Silero first and the loudness after. The other way round, a quiet window needs no answer of Silero's.
    let block = Int64(Loudness.block)
    let level = now - audio.start >= block ? audio.withRange(from: now - block, to: now) { Loudness.level($0) } : 0
    volume += Self.volumeSmoothing * (level - volume)
    let isLoud = volume >= Self.minVolume
    let confidence = try window.withUnsafeBufferPointer { window -> Float in
      if isLoud { return try detector.confidence(window) }
      detector.passOver(window)
      return 0
    }
    if now - sileroSince >= Self.sileroResetEvery {
      detector.reset()
      sileroSince = now
    }
    let anySpeech =
      isLoud && confidence >= (assistantSpeaking ? Self.confidenceWhileAssistantSpeaks : Self.confidence)
    let speech = try afterFilter(anySpeech, now)

    let was = vad
    let startedFor = startCount
    if vad == .quiet, speech { (speechFrom, quick) = (now - Int64(Self.window), nil) }
    switch (vad, speech) {
    case (.quiet, true): vad = .starting
    case (.starting, false): vad = .quiet
    case (.speaking, false): vad = .stopping
    case (.stopping, true): vad = .speaking
    default: break
    }
    startCount = vad == .starting ? startCount + 1 : 0
    stopCount = vad == .stopping ? stopCount + 1 : 0
    if vad == .starting && startCount >= Self.startWindows { vad = .speaking }
    if vad == .stopping && stopCount >= Self.stopWindows { vad = .quiet }

    switch (was, vad) {
    case (.starting, .speaking), (.quiet, .speaking):
      speechStarted(now)
    case (.starting, .quiet) where startedFor >= Self.quickWindows && assistantSpeaking && turn == nil && filter == nil:
      quick = (speechFrom, now + Self.afterQuick)
    case (.speaking, .stopping):
      pauseAt = now - Int64(Self.window)
    case (.stopping, .speaking):
      pauseAt = nil
      early = nil
    case (.stopping, .quiet), (.speaking, .quiet):
      try speechStopped(now)
    default:
      break
    }

    if vad == .stopping, early == nil, let from = wordsFrom, let pauseAt, now - pauseAt >= Self.earlyWordsAfter {
      early = try wordsOf(from: from, to: now)
    }
    if let quick, now >= quick.at { try heardQuick(quick.from, now) }
    if vad == .speaking, let at = longEnoughAt, now >= at {
      longEnough = true
      longEnoughAt = nil
    }
    if vad == .speaking, let start = wordsFrom, now - start >= Self.maxWords,
      try heardWords(now, wordsOf(from: start, to: now))
    {
      keepWords(now)
    }
    if let turn, let stopped = turn.stoppedAt, vad == .quiet || vad == .starting, now - stopped >= turn.wait {
      endTurn(now, reason: turn.wait == Self.hardEnd ? .silence : .finishedSentence)
    }

    // Keep the turn's words audio and its last 8 s for Smart Turn, and enough before speech for the pre-rolls.
    var keep = min(wordsFrom ?? now, now - Self.turnPreRoll)
    if let turn { keep = min(keep, max(turn.start, now - Self.turnWindow)) }
    if let filter {
      let began = max(filter.began ?? now, now - Self.maxWords)
      keep = min(keep, now - OwnerFilter.window - Self.wordsPreRoll, began)
    }
    if isCalled != nil {
      if let dropped, turn == nil, now - dropped.at > Self.nameWaits + Self.turnPreRoll { self.dropped = nil }
      let first = [dropped?.from, turn?.from, quick?.from].compactMap { $0 }.min() ?? now
      keep = min(keep, max(first - Self.beforeStop, now - Self.longestCall))
    }
    audio.forgetBefore(max(0, keep))
    filter?.forgetBefore(audio.start)
  }

  /// What the rules below take this window for. With "Only my voice" it is speech only if it is the owner's, whose turn
  /// may start here; and somebody else's short words, once over, are told.
  private func afterFilter(_ speech: Bool, _ now: Int64) throws -> Bool {
    guard let filter else { return speech }
    let verdict: OwnerFilter.Verdict
    do { verdict = try filter.judge(audio, speech: speech, step: Int64(Self.window)) } catch {
      hearEveryone()
      return speech
    }
    switch verdict {
    case .nothing: return false
    case .owner: return true
    case .ownerBegan:
      // It has been going on for as long as speech must: it starts now, not after as long again.
      if vad == .quiet || vad == .starting { (vad, startCount) = (.starting, Self.startWindows - 1) }
      return true
    case .othersEnded(let range, let near):
      try othersEnded(range, near: near, now)
      return false
    }
  }

  /// Somebody else said something short, and no turn is under way: it may be a stop, or the owner after all. Over the
  /// assistant's voice it takes two words, or a stop, as always.
  private func othersEnded(_ range: Range<Int64>, near: Bool, _ now: Int64) throws {
    guard turn == nil, near || range.count <= Self.longestStop else { return }
    let text = try wordsOf(from: max(range.lowerBound, audio.start), to: range.upperBound, anyoneFrom: 0).text
    guard text.contains(where: \.isLetter), !assistantSpeaking || Self.cutsIn(text)
    else { return }
    emit(.someoneElse(atMs: Self.msOfAudio(now), text: text, mayBeOwner: near))
  }

  /// A sound too short to be speech, over the assistant's voice: a turn if it was a stop, else nothing, as before.
  private func heardQuick(_ from: Int64, _ now: Int64) throws {
    quick = nil
    guard turn == nil, assistantSpeaking else { return }
    let from = max(from - Self.beforeStop, wordsDone, audio.start)
    let words = try wordsOf(from: from, to: now)
    guard StopWords.isPlainStop(words.text) || isCalled?(words.text) == true else { return drop(from, now) }
    let turn = Turn(start: from, gated: false, from: from)
    turn.latest = words.text
    self.turn = turn
    interruptions += 1
    let at = Self.msOfAudio(now)
    emit(.speechStarted(atMs: at))
    emit(.speechStopped(atMs: at))
    emit(.interrupted(atMs: at))
    emit(.words(atMs: at, text: words.text, ms: words.ms))
    endTurn(now, reason: .finishedSentence)
  }

  private func speechStarted(_ now: Int64) {
    emit(.speechStarted(atMs: Self.msOfAudio(now)))
    let turn: Turn
    if let current = self.turn {
      turn = current
    } else {
      if let dropped, now - dropped.at > Self.nameWaits { self.dropped = nil }
      turn = Turn(
        start: max(now - Self.turnPreRoll, audio.start), gated: assistantSpeaking, from: dropped?.from ?? speechFrom)
      self.turn = turn
      longEnough = false
    }
    if wordsFrom == nil {
      var from = now - Self.wordsPreRoll
      // Somebody else may have been speaking already: the owner began at some point in it, and their part is cut out.
      if let began = filter?.began { from = min(from, max(began, now - Self.ownerPreRoll)) }
      wordsFrom = max(max(from, wordsDone), audio.start)
    }
    turn.stoppedAt = nil
    if turn.gated {
      // The owner's voice may have taken longer to know than speech takes to start: that time counts too.
      let known = Int64((filter?.loudWindows ?? Self.startWindows) - Self.startWindows) * Int64(Self.window)
      longEnoughAt = now + max(0, Self.interruptAfter - known)
    }
  }

  private func speechStopped(_ now: Int64) throws {
    emit(.speechStopped(atMs: Self.msOfAudio(now)))
    let early = self.early
    (self.early, pauseAt, longEnoughAt) = (nil, nil, nil)
    // Speech that went on after it was ignored belongs to no turn.
    guard let from = wordsFrom, try heardWords(now, early ?? wordsOf(from: from, to: now)), let turn else { return }

    // None of it was the owner's: there is nothing to wait for.
    if turn.text.isEmpty, let owners = turn.owners, owners.parts.isEmpty {
      endTurn(now, reason: .smartTurn)
      return
    }
    let started = ContinuousClock.now
    let finished = try turnFinished(turn, now)
    emit(
      .turnDecision(
        atMs: Self.msOfAudio(now), finished: finished > Self.finishedAbove, probability: finished,
        ms: Self.milliseconds(since: started)))
    if finished > Self.finishedAbove {
      endTurn(now, reason: .smartTurn)
      return
    }
    turn.stoppedAt = now
    turn.wait = SentenceEnd.readsFinished(turn.text) ? Self.finishedSentenceWait : Self.hardEnd
    if now - from >= Self.keepWordsAfter { keepWords(now) }
  }

  /// Smart Turn on the turn's last 8 s. With "Only my voice", other people are silence in it, and it ends when the owner
  /// did.
  private func turnFinished(_ turn: Turn, _ now: Int64) throws -> Float {
    let from = max(turn.start, now - Self.turnWindow)
    guard let owners = turn.owners, owners.othersSpoke, let last = owners.parts.last else {
      return try audio.withRange(from: from, to: now) { try models.turnFinished($0) }
    }
    let to = max(from + 1, min(now, last.upperBound + Self.quietAfterOwner))
    var sound = audio.withRange(from: from, to: to) { Array($0) }
    for i in sound.indices {
      let at = from + Int64(i)
      if owners.heard.contains(at), !owners.parts.contains(where: { $0.contains(at) }) { sound[i] = 0 }
    }
    return try sound.withUnsafeBufferPointer { try models.turnFinished($0) }
  }

  /// The turn's words at a pause (or 30 s into unbroken speech). Speech that began over the assistant's voice first has
  /// to interrupt it; if it doesn't, the turn is dropped. False when there's no turn.
  private func heardWords(_ now: Int64, _ words: (text: String, ms: Double)) throws -> Bool {
    guard let turn else { return false }
    var words = words
    if turn.gated, filter == nil, !StopWords.isStop(words.text), now - speechFrom <= Self.shortSpeech {
      let again = try wordsOf(from: max(speechFrom - Self.beforeStop, wordsDone, audio.start), to: now)
      if StopWords.isStop(again.text) || isCalled?(again.text) == true { words = (again.text, words.ms + again.ms) }
    }
    // Without the assistant's words before it, and with the short sound that came first, the name may be there after all.
    let isHeardTwice = turn.gated && turn.from == speechFrom && now - speechFrom <= Self.shortSpeech
    if let isCalled, filter == nil, !isHeardTwice, turn.kept.isEmpty, !StopWords.isStop(words.text),
      !isCalled(words.text)
    {
      let again = try wordsOf(
        from: max(turn.from - Self.beforeStop, now - Self.longestCall, audio.start), to: now)
      if isCalled(again.text) { words = (again.text, words.ms + again.ms) }
    }
    if turn.gated {
      if !Self.cutsIn(words.text, longEnough: longEnough), isCalled?(words.text) != true {
        drop(turn.from, now)
        emit(.speechIgnored(atMs: Self.msOfAudio(now)))
        forget(now)
        return false
      }
      turn.gated = false
      interruptions += 1
      emit(.interrupted(atMs: Self.msOfAudio(now)))
    }
    turn.latest = words.text
    if !turn.text.isEmpty { emit(.words(atMs: Self.msOfAudio(now), text: turn.text, ms: words.ms)) }
    return true
  }

  private func drop(_ from: Int64, _ now: Int64) {
    if isCalled != nil { dropped = (from, now) }
  }

  /// Keeps the words so far; the next words begin with the next speech, or here if it's still going.
  private func keepWords(_ now: Int64) {
    guard let turn else { return }
    turn.kept.append(turn.latest)
    turn.latest = ""
    wordsDone = now
    wordsFrom = vad == .speaking ? now : nil
  }

  private func endTurn(_ now: Int64, reason: TurnEndReason) {
    let text = turn?.text ?? ""
    // Short words without the name may have been the name, written wrong: "It could" for "Echo".
    let mayBeName = isCalled?(text) == false && turn.map { now - $0.from <= Self.shortSpeech } == true
    dropped = nil
    if mayBeName, let turn { drop(turn.from, now) }
    forget(now)
    // Not in Spark, which said nothing here: the owner needs to know the speech came to nothing (a cough, a door),
    // or it waits for a turn that never comes.
    if text.isEmpty {
      emit(.speechIgnored(atMs: Self.msOfAudio(now)))
      return
    }
    turns += 1
    emit(.turnEnded(atMs: Self.msOfAudio(now), text: text, reason: reason))
  }

  private func forget(_ now: Int64) {
    turn = nil
    wordsFrom = nil
    wordsDone = now
  }

  /// The words of anybody, or with "Only my voice" the owner's alone up to `anyoneFrom`.
  private func wordsOf(from: Int64, to: Int64, anyoneFrom: Int64 = .max) throws -> (text: String, ms: Double) {
    let started = ContinuousClock.now
    var owners: OwnerFilter.Parts?
    let judged = min(to, anyoneFrom)
    if let filter, judged > from {
      do { owners = try filter.owners(audio, from: from, to: judged) } catch { hearEveryone() }
      if judged < to { owners?.parts.append(judged..<to) }
    }
    if anyoneFrom > 0 { turn?.owners = owners }
    let heard: String
    if let owners {
      let sound = owners.parts.flatMap { part in
        audio.withRange(from: part.lowerBound, to: part.upperBound) { Array($0) }
      }
      heard = sound.isEmpty ? "" : try sound.withUnsafeBufferPointer { try models.transcribe($0) }
    } else {
      heard = try audio.withRange(from: from, to: to) { try models.transcribe($0) }
    }
    let text = vocabulary.restore(heard.trimmingCharacters(in: .whitespacesAndNewlines))
    return (text, Self.milliseconds(since: started))
  }

  private static func countWords(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

  /// The time `sample` is at, in milliseconds of audio heard.
  private static func msOfAudio(_ sample: Int64) -> Int64 { sample * 1000 / Int64(sampleRate) }

  private static func milliseconds(since start: ContinuousClock.Instant) -> Double {
    (ContinuousClock.now - start).milliseconds
  }
}
