import SpeechModels

/// Tells the owner's speech from anybody else's (plan 83; not in Spark). It stands before the listener's own rules, so
/// other people are as good as silent to them: they start no turn, hold none open and interrupt nothing. The numbers
/// are the research's (only-my-voice.md §5.1, §5.6 and §5.7). Holds sound and voices: never log them.
final class OwnerFilter {
  /// How much sound a voice is judged by, and how often.
  static let window: Int64 = 16_000 * 3 / 2
  private static let every: Int64 = 16_000 / 4
  /// The least likeness that counts as the owner, for a whole window and for less.
  private static let cut: Float = 0.30
  private static let shortCut: Float = 0.25
  /// Once it is the owner's, it stays so until it is less like them than this: with somebody talking over them they dip
  /// below the cut for a moment, and letting go then loses their words.
  private static let letGo: Float = 0.10
  /// Below the cut by up to this may still have been the owner.
  private static let near: Float = 0.05
  /// Silero and the loudness gate notice speech a little after it began.
  private static let onset: Int64 = 16_000 / 5
  /// Windows of speech before the first judgement, as many as the listener takes to start.
  private static let firstJudged = 6
  /// Windows of quiet that end a stretch of speech.
  private static let gap = 6
  private static let judgeEvery = 8

  private let owner: VoicePrint
  private let printer: any VoicePrinter

  /// The likeness of the 1.5 s from each sample number, and of whole short stretches.
  private var windows: [Int64: Float] = [:]
  private var stretches: [Range<Int64>: Float] = [:]

  // The stretch of speech under way, whoever's it is.
  private(set) var began: Int64?
  private var ended: Int64 = 0
  /// How many windows of speech it has had.
  private(set) var loudWindows = 0
  private var quietWindows = 0
  private var isOwner = false
  private var wasOwner = false

  init(owner: VoicePrint, printer: any VoicePrinter) { (self.owner, self.printer) = (owner, printer) }

  /// What the last window of sound means for the listener.
  enum Verdict: Equatable {
    /// Not speech, or not the owner's.
    case nothing
    /// The owner's speech goes on.
    case owner
    /// The speech so far has just been found to be the owner's.
    case ownerBegan
    /// Somebody else's speech is over. `near`: it was almost like the owner's.
    case othersEnded(Range<Int64>, near: Bool)
  }

  func reset() {
    (began, loudWindows, quietWindows, isOwner, wasOwner) = (nil, 0, 0, false, false)
  }

  /// Takes the listener's own answer for each window, whether it is speech, and says whose it is.
  func judge(_ audio: AudioHistory, speech: Bool, step: Int64) throws -> Verdict {
    let now = audio.end
    guard speech else {
      guard let began else { return .nothing }
      quietWindows += 1
      // A word shorter than the wait for the next look is judged whole, as soon as it is over.
      if quietWindows == 2, !wasOwner, loudWindows >= Self.firstJudged, try look(audio, from: began, to: ended) {
        (isOwner, wasOwner) = (true, true)
        return .ownerBegan
      }
      guard quietWindows >= Self.gap else { return .nothing }
      let (was, long, range) = (wasOwner, loudWindows >= Self.firstJudged, began..<ended)
      reset()
      guard !was, long, range.lowerBound >= audio.start else { return .nothing }
      let from = max(range.lowerBound, range.upperBound - 2 * Self.window)
      let likeness = try likeness(audio, from..<range.upperBound)
      let cut = Self.cut(for: range)
      return .othersEnded(range, near: likeness >= cut - Self.near)
    }
    quietWindows = 0
    if began == nil { began = max(now - step - Self.onset, audio.start) }
    ended = now
    loudWindows += 1
    if let began, loudWindows >= Self.firstJudged, (loudWindows - Self.firstJudged) % Self.judgeEvery == 0 {
      let before = wasOwner
      isOwner = try look(audio, from: began, to: now)
      wasOwner = wasOwner || isOwner
      if isOwner, !before { return .ownerBegan }
    }
    return isOwner ? .owner : .nothing
  }

  /// Whether the speech now is the owner's, by its last 1.5 s.
  private func look(_ audio: AudioHistory, from began: Int64, to now: Int64) throws -> Bool {
    let from = max(began, audio.start)
    guard now - from >= Self.window else {
      return try likeness(audio, from..<now) >= (isOwner ? Self.letGo : Self.shortCut)
    }
    let cut = isOwner ? Self.letGo : Self.cut
    // The latest window on the grid, which `owners` uses again.
    let start = (now - Self.window) / Self.every * Self.every
    guard start >= audio.start else { return try likeness(audio, (now - Self.window)..<now) >= cut }
    return try windowLikeness(audio, start) >= cut
  }

  private static func cut(for range: Range<Int64>) -> Float { Int64(range.count) < window ? shortCut : cut }

  private func windowLikeness(_ audio: AudioHistory, _ start: Int64) throws -> Float {
    if let known = windows[start] { return known }
    let likeness = try likeness(audio, start..<(start + Self.window))
    windows[start] = likeness
    return likeness
  }

  private func likeness(_ audio: AudioHistory, _ range: Range<Int64>) throws -> Float {
    try audio.withRange(from: range.lowerBound, to: range.upperBound) { try printer.print($0).likeness(owner) }
  }

  /// Sound before `sample` is gone.
  func forgetBefore(_ sample: Int64) {
    windows = windows.filter { $0.key >= sample }
    stretches = stretches.filter { $0.key.lowerBound >= sample }
  }

  // MARK: - Cutting

  /// The owner's parts of a stretch of sound.
  struct Parts {
    let heard: Range<Int64>
    var parts: [Range<Int64>]
    /// Speech was left out: somebody else's.
    let othersSpoke: Bool
  }

  /// The stretches of `from..<to` in which the owner speaks. Every 20 ms gets a likeness, and the likeliest path between
  /// "the owner" and "not the owner" through them decides, changing over cheaply where it is quiet and dearly in the
  /// middle of a word.
  func owners(_ audio: AudioHistory, from: Int64, to: Int64) throws -> Parts {
    let frame = Int64(SoundFrames.length)
    let loud = audio.withRange(from: from, to: to) { SoundFrames.loudPart($0) }
    // On a grid of whole frames, so that the same sound asked for again gives the same stretches.
    let start = max((from + Int64(loud.lowerBound)) / frame * frame, from)
    let end = from + Int64(loud.upperBound)
    let quiet = audio.withRange(from: start, to: end) { SoundFrames.quiet($0) }
    let count = quiet.count
    guard count > 0 else { return Parts(heard: from..<to, parts: [], othersSpoke: false) }

    var likeness = [Float](repeating: Self.cut, count: count)
    var weights = [Float](repeating: 0, count: count)
    var sums = weights
    let bits = Self.bits(quiet)
    let perWindow = Int(Self.window / frame)
    let long = bits.filter { $0.count >= perWindow }
    // Long stretches: each 1.5 s window counts most for the frames in its middle.
    if !long.isEmpty {
      var at = (start + Self.every - 1) / Self.every * Self.every
      while at + Self.window <= end {
        let first = Int((at - start) / frame)
        let frames = first..<min(first + perWindow, count)
        if long.contains(where: { $0.overlaps(frames) }) {
          let value = try windowLikeness(audio, at)
          for i in frames {
            let weight = 1.02 - abs(2 * Float(i - first) / Float(perWindow - 1) - 1)
            sums[i] += weight * value
            weights[i] += weight
          }
        }
        at += Self.every
      }
      for i in 0..<count where weights[i] > 0 { likeness[i] = sums[i] / weights[i] }
      // The ends of a stretch that no window reached are like the nearest frame that one did.
      for stretch in long {
        guard let first = stretch.first(where: { weights[$0] > 0 }), let last = stretch.last(where: { weights[$0] > 0 })
        else {
          let whole = (start + Int64(stretch.lowerBound) * frame)..<(start + Int64(stretch.upperBound) * frame)
          let value = try stretchLikeness(audio, whole)
          for i in stretch { likeness[i] = value }
          continue
        }
        for i in stretch where i < first { likeness[i] = likeness[first] }
        for i in stretch where i > last { likeness[i] = likeness[last] }
      }
    }
    // Short stretches between quiet: each by itself, as a window would be mostly silence.
    for stretch in bits where stretch.count < perWindow && Self.speech(quiet, stretch) >= Self.leastSpeech {
      let from = start + Int64(max(stretch.lowerBound - 3, 0)) * frame
      let to = start + Int64(min(stretch.upperBound + 3, count)) * frame
      let value = try stretchLikeness(audio, from..<to) + Self.cut - Self.shortCut
      for i in stretch { likeness[i] = value }
    }

    let kept = Self.kept(Self.path(likeness, quiet: quiet), likeness: likeness, quiet: quiet)
    // All of it: nothing to cut, so the ends the frames missed stay too.
    if kept == [0..<count] { return Parts(heard: from..<to, parts: [start..<end], othersSpoke: false) }
    let parts = kept.map { (start + Int64($0.lowerBound) * frame)..<(start + Int64($0.upperBound) * frame) }
    let leftOut = quiet.indices.contains { i in !quiet[i] && !kept.contains { $0.contains(i) } }
    return Parts(heard: from..<to, parts: parts, othersSpoke: leftOut)
  }

  private func stretchLikeness(_ audio: AudioHistory, _ range: Range<Int64>) throws -> Float {
    if let known = stretches[range] { return known }
    let value = try likeness(audio, max(range.lowerBound, range.upperBound - 2 * Self.window)..<range.upperBound)
    stretches[range] = value
    return value
  }

  /// Speech between gaps of 0.2 s or more of quiet, in frames.
  static func bits(_ quiet: [Bool]) -> [Range<Int>] {
    var bits: [Range<Int>] = []
    for run in runs(quiet.map { !$0 }) {
      if let last = bits.last, run.lowerBound - last.upperBound < 10 {
        bits[bits.count - 1] = last.lowerBound..<run.upperBound
      } else {
        bits.append(run)
      }
    }
    return bits
  }

  /// The likeliest path: true where it is the owner.
  static func path(_ likeness: [Float], quiet: [Bool]) -> [Bool] {
    let gain = 2.0
    let (dear, cheap) = (5.0, 0.3)
    var (mine, others) = (0.0, 0.0)
    // Whether the best way to each state came from the other one.
    var switched: [(mine: Bool, others: Bool)] = []
    for (value, isQuiet) in zip(likeness, quiet) {
      let cost = isQuiet ? cheap : dear
      let gained = isQuiet ? 0 : Double(value - cut) * gain
      switched.append((mine: mine < others - cost, others: others < mine - cost))
      (mine, others) = (max(mine, others - cost) + gained, max(others, mine - cost) - gained)
    }
    var isMine = others <= mine
    var path = [Bool](repeating: false, count: likeness.count)
    for i in path.indices.reversed() {
      path[i] = isMine
      if isMine ? switched[i].mine : switched[i].others { isMine.toggle() }
    }
    return path
  }

  /// Of the owner's stretches, those that hold enough speech, without one of 0.8 s or more that is far less like the
  /// owner than the best in the same turn.
  private static func kept(_ path: [Bool], likeness: [Float], quiet: [Bool]) -> [Range<Int>] {
    let long = 40
    let judged = runs(path).map { run in
      let loud = run.filter { !quiet[$0] }
      let mean = loud.isEmpty ? -1 : loud.reduce(0) { $0 + likeness[$1] } / Float(loud.count)
      return (run: run, speech: loud.count, likeness: mean)
    }
    let best = judged.filter { $0.speech >= long }.map(\.likeness).max() ?? 0
    return judged.filter { $0.speech >= leastSpeech && !($0.speech >= long && $0.likeness < best - 0.3) }.map(\.run)
  }

  /// 0.16 s: less holds no word.
  private static let leastSpeech = 8

  private static func speech(_ quiet: [Bool], _ range: Range<Int>) -> Int { quiet[range].count { !$0 } }

  private static func runs(_ values: [Bool]) -> [Range<Int>] {
    var runs: [Range<Int>] = []
    var first: Int?
    for (i, value) in values.enumerated() {
      if value, first == nil { first = i }
      if !value, let from = first {
        runs.append(from..<i)
        first = nil
      }
    }
    if let first { runs.append(first..<values.count) }
    return runs
  }
}
