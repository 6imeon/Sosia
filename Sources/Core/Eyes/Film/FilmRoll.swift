/// The last seconds of film, and which of it may be used (plan 108). Pure: times are seconds on the Mac's own clock, and a
/// frame is whatever the caller keeps.
///
/// Film is kept in short runs. Each begins with a whole frame, and the rest of it can't be read without that one, so runs
/// come and go as one.
struct FilmRoll<Frame> {
  struct Shown {
    var frame: Frame
    var at: Double
  }

  private(set) var runs: [[Shown]] = []
  /// Since when nothing secret has been on show without a break. Nil while something is, or nobody can tell: nothing is kept.
  private var clearSince: Double?
  /// Up to here it was looked at again and found clear.
  private var clearUntil: Double?
  /// The newest look. Two can overlap, and an older one says nothing of what a newer one found.
  private var lastLook = -Double.infinity
  let seconds: Double

  init(seconds: Double) { self.seconds = seconds }

  /// The first frame's time to the last one's.
  var length: Double {
    guard let first = runs.first?.first, let last = runs.last?.last else { return 0 }
    return last.at - first.at
  }

  mutating func add(_ frame: Frame, at time: Double, isWhole: Bool) {
    trim(at: time)
    guard let clearSince else { return }
    if isWhole {
      // A run that began before it was clear is not kept, nor is what hangs on it.
      guard time >= clearSince else { return }
      runs.append([Shown(frame: frame, at: time)])
    } else if let run = runs.last, let first = run.first, first.at >= clearSince, let last = run.last, time > last.at,
      time - last.at <= Self.longestRun
    {
      runs[runs.count - 1].append(Shown(frame: frame, at: time))
    }
  }

  /// The window was looked at, at `time`, for anything secret on show. What came since the last clear look may be used only
  /// once the next one is clear too.
  mutating func looked(at time: Double, isClear: Bool) {
    trim(at: time)
    guard time >= lastLook || !isClear else { return }
    lastLook = max(lastLook, time)
    if isClear {
      clearSince = clearSince ?? time
      clearUntil = time
    } else {
      let until = clearUntil ?? -.infinity
      runs.removeAll { ($0.last?.at ?? .infinity) > until }
      (clearSince, clearUntil) = (nil, nil)
    }
  }

  mutating func clear() { self = FilmRoll(seconds: seconds) }

  /// Nothing older than `seconds` stays, whether frames come or not.
  mutating func trim(at now: Double) { runs.removeAll { ($0.first?.at ?? 0) < now - seconds } }

  /// The runs that show from `start` to `end`, as far as they may be used.
  func clip(from start: Double, to end: Double) -> [[Shown]] {
    guard let clearUntil else { return [] }
    let end = min(end, clearUntil)
    guard start < end else { return [] }
    // What was on the screen at `start` came before it.
    let first = runs.lastIndex { ($0.first?.at ?? .infinity) <= start } ?? 0
    return runs.dropFirst(first).compactMap { run in
      let part = run.filter { $0.at <= end }
      return part.isEmpty ? nil : part
    }
  }

  /// A new run at least this often.
  static var longestRun: Double { 1.5 }
}

extension FilmRoll: Sendable where Frame: Sendable {}
extension FilmRoll.Shown: Sendable where Frame: Sendable {}
