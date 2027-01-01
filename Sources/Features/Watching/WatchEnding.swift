/// "Stop watching", said of the video that is followed, with Sosia's name or without (plan 119). It ends at once, on this Mac. A
/// whole wish only: "did they say people should stop watching TV?" is a question. Pure.
nonisolated enum WatchEnding {
  private static let asks = [
    ["stop", "watching"], ["finish", "watching"], ["finished", "watching"], ["done", "watching"], ["stop", "checking"],
    ["stop", "commentating"], ["stop", "following"],
  ]
  /// What may come before it, and after it, and change nothing.
  private static let before: Set<String> = [
    "hey", "hi", "ok", "okay", "right", "alright", "all", "and", "now", "so", "please", "just", "can", "could", "would",
    "will", "you", "i", "i'm", "im", "am", "we", "we're", "are", "um", "uh", "oh", "no", "thanks", "said",
  ]
  private static let after: Set<String> = [
    "it", "this", "that", "the", "video", "film", "movie", "podcast", "stream", "with", "me", "together", "now",
    "please",
    "thanks", "thank", "you", "ok", "okay", "here", "for", "a", "bit", "i", "said", "stop", "watching",
  ]

  /// `said` is split at its spaces, and `names` where Sosia's name is in it. `video`: what the video said meanwhile, as words; none
  /// while it is paused. One turn of the microphone can hold both, so what is round the wish may be the video's.
  static func isMeant(_ said: [String], names: [Range<Int>], video: [String]) -> Bool {
    // A name stands as an empty word.
    let words = said.indices.flatMap { place in
      names.contains { $0.contains(place) } ? [""] : WatchSieve.words(said[place])
    }
    return asks.contains { ask in
      guard words.count >= ask.count, !WatchEcho.has(ask, in: video) else { return false }
      return (0...(words.count - ask.count)).contains { start in
        guard words[start..<(start + ask.count)].elementsEqual(ask) else { return false }
        return isNothing(words[..<start].reversed(), before, video, isBackwards: true)
          && isNothing(Array(words[(start + ask.count)...]), after, video, isBackwards: false)
      }
    }
  }

  /// Small words, or Sosia's name and whatever is beyond it, or the video's own.
  private static func isNothing(
    _ words: [String], _ small: Set<String>, _ video: [String], isBackwards: Bool
  ) -> Bool {
    let rest = Array(words.drop { small.contains($0) })
    if rest.isEmpty || rest.first == "" { return true }
    return WatchEcho.has(isBackwards ? rest.reversed() : rest, in: video)
  }
}
