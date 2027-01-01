/// Whose words the microphone heard: the owner's, or the video's own out of the loudspeakers (plan 119). "Sosia, delete this file"
/// in a video is nobody's wish. One turn can hold both, so what counts is what comes after Sosia's name.
nonisolated enum WatchEcho {
  enum Whose: Sendable, Equatable {
    /// The owner's part alone, with the name: what the video said around it is left out.
    case owners(String)
    case videos
    /// It could be either, so it is nobody's until they say it again.
    case unsure
  }

  /// How much of what was heard has to be in the video's words, in their order.
  static let share = 0.7
  /// This much of it leaves a doubt, when the video said the name too.
  static let doubt = 0.55
  /// This much of five words or more is the video's, even when its own words show no name.
  static let sure = 0.8
  /// Less of it than this, and somebody else said it.
  static let other = 0.35
  /// A longer part is compared by runs of words instead: quick, however long the turn was.
  private static let long = 40

  /// `said` is what the microphone heard, split at its spaces, and `names` where Sosia's name is in it. `video` is what the
  /// video said meanwhile, as words, and `videoNames` where something in it sounds like the name.
  static func whose(_ said: [String], names: [Range<Int>], video: [String], videoNames: [Range<Int>]) -> Whose {
    let video = Video(video, names: videoNames)
    var end = said.count
    var isUnsure = false
    // From the last name back: the video may have said it after the owner did.
    for (place, name) in names.enumerated().reversed() {
      let first = place > 0 ? names[place - 1].upperBound : 0
      var part = name.upperBound..<max(name.upperBound, end)
      // "Is that true, Sosia?"
      let isLast = flat(said[part]).isEmpty
      if isLast {
        part = first..<name.lowerBound
        // The video's words before theirs.
        let words = flat(said[part])
        if let count = cut(video.covers(words.map(\.word)).reversed()) {
          part = words[words.count - count].token..<part.upperBound
        }
      }
      let words = flat(said[part])
      switch judge(words.map(\.word), video) {
      case .theirs(let count):
        // Up to where the video goes on after them.
        let to = count == words.count ? part.upperBound : words[count].token
        let start = isLast ? part.lowerBound : name.lowerBound
        let from = isClear(said[..<start], video) ? 0 : start
        return .owners(said[from..<(isLast ? name.upperBound : to)].joined(separator: " "))
      case .unsure: isUnsure = true
      case .videos: break
      }
      end = name.lowerBound
    }
    return isUnsure ? .unsure : .videos
  }

  /// All of these words are the video's.
  static func has(_ words: [String], in video: [String]) -> Bool {
    isMatch(words, Video(video, names: []))
  }

  /// Clearly not the video's: three words or more, and few of them in what it said.
  static func isOther(_ words: [String], than video: [String]) -> Bool {
    words.count > 2 && share(words, Video(video, names: [])) < other
  }

  /// What was said, as words to compare, each with its place in `said`.
  private static func flat(_ said: ArraySlice<String>) -> [(word: String, token: Int)] {
    said.indices.flatMap { token in WatchSieve.words(said[token]).map { ($0, token) } }
  }

  /// Nothing of the video's is in it.
  private static func isClear(_ said: ArraySlice<String>, _ video: Video) -> Bool {
    let words = flat(said).map(\.word)
    if words.count < 3 { return !video.hasInARow(words) }
    return !video.covers(words).contains(true) && !isMatch(words, video)
  }

  private enum Judged {
    /// The first so many words are the owner's.
    case theirs(Int)
    case videos, unsure
  }

  private static func judge(_ words: [String], _ video: Video) -> Judged {
    let (count, named) = (words.count, !video.names.isEmpty)
    // The name alone, or with a word or two: most videos have those.
    guard count > 2 else {
      guard count == 0 || video.hasInARow(words) else { return .theirs(count) }
      return named ? .videos : count == 2 ? .unsure : .theirs(count)
    }
    let share = Self.share(words, video)
    let isMatch = isMatch(count, share)
    let covered = video.covers(words)
    if let cut = cut(covered) {
      let head = Array(words[..<cut])
      // The owner asked, and the video went on. A few words between the name and the video's own may be its own, misheard, if it
      // said the name there too.
      if !Self.isMatch(head, video) {
        let isTheirs = cut > 4 || cut > 2 && !video.isNamed(before: words[cut...], within: cut)
        return isTheirs ? .theirs(cut) : .unsure
      }
      return isMatch && (named || share >= sure) ? .videos : .unsure
    }
    if isMatch { return named || count > 4 && share >= sure ? .videos : .unsure }
    return named && count > 4 && share >= doubt ? .unsure : .theirs(count)
  }

  /// Where the video's own words begin and go on to the end; nil when they don't. Four words can be the same by chance.
  private static func cut(_ covered: [Bool]) -> Int? {
    var found: Int?
    var count = 0
    for place in covered.indices.reversed() {
      if covered[place] { count += 1 }
      let length = covered.count - place
      if covered[place], place > 0, length >= 5, Double(count) >= share * Double(length) { found = place }
    }
    return found
  }

  private static func isMatch(_ words: [String], _ video: Video) -> Bool {
    words.count > 2 ? isMatch(words.count, share(words, video)) : video.hasInARow(words)
  }

  /// Of three or four words one may be misheard.
  private static func isMatch(_ count: Int, _ share: Double) -> Bool {
    share >= (count < 5 ? Double(count - 1) / Double(count) - 0.001 : Self.share)
  }

  private static func share(_ words: [String], _ video: Video) -> Double {
    guard words.count <= long else { return Double(video.covers(words).count { $0 }) / Double(words.count) }
    let room = words.count + max(3, words.count / 2)
    var best = 0
    for start in video.words.indices {
      best = max(best, common(words, video.words[start..<min(video.words.count, start + room)]))
      if best == words.count || video.words.count - start <= room { break }
    }
    return Double(best) / Double(words.count)
  }

  /// The most words both have in the same order.
  private static func common(_ a: [String], _ b: ArraySlice<String>) -> Int {
    var last = [Int](repeating: 0, count: b.count + 1)
    for word in a {
      var row = [0]
      for (place, other) in b.enumerated() {
        row.append(word == other ? last[place] + 1 : max(last[place + 1], row[place]))
      }
      last = row
    }
    return last[b.count]
  }

  /// The video's words, and the short runs in them.
  private struct Video {
    let words: [String]
    let names: [Range<Int>]
    private var runs: Set<[String]> = []

    init(_ words: [String], names: [Range<Int>]) {
      (self.words, self.names) = (words, names)
      for start in words.indices { runs.formUnion(Self.runs(words, start)) }
    }

    /// Three words in a row, or four with one of the middle ones left open.
    private static func runs(_ words: [String], _ start: Int) -> [[String]] {
      guard start + 3 <= words.count else { return [] }
      let (a, b, c) = (words[start], words[start + 1], words[start + 2])
      guard start + 4 <= words.count else { return [[a, b, c]] }
      let d = words[start + 3]
      return [[a, b, c], [a, "", c, d], [a, b, "", d]]
    }

    /// Which of these are in a run that the video has too.
    func covers(_ said: [String]) -> [Bool] {
      var out = [Bool](repeating: false, count: said.count)
      for start in said.indices {
        for run in Self.runs(said, start) where runs.contains(run) {
          for place in start..<(start + run.count) { out[place] = true }
        }
      }
      return out
    }

    /// The video said the name about `count` words before where `said` begins in it.
    func isNamed(before said: ArraySlice<String>, within count: Int) -> Bool {
      let first = Array(said.prefix(3))
      let starts = words.indices.filter { words[$0...].starts(with: first) }
      // Begun with a word of its own misheard, it can't be found: then any name will do.
      guard !starts.isEmpty else { return !names.isEmpty }
      return starts.contains { start in
        names.contains { $0.upperBound <= start && start - $0.upperBound <= count + 2 }
      }
    }

    func hasInARow(_ said: [String]) -> Bool {
      guard !said.isEmpty, words.count >= said.count else { return false }
      return (0...(words.count - said.count)).contains { words[$0..<($0 + said.count)].elementsEqual(said) }
    }
  }
}
