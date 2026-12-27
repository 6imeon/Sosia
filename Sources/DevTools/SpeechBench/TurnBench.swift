// Development only: Smart Turn on one thread and on more (plan 100). See main.swift.
import Foundation
import SpeechModels

enum TurnBench {
  static func run(folder: URL) throws {
    let clips = try load(folder: folder)
    // Cut short, a clip is a turn that isn't over: the answers near the line matter most.
    let turns = clips.flatMap { clip in
      [0.35, 0.6, 0.8, 1].map { Array(clip.samples[..<Int(Double(clip.samples.count) * $0)]) }
    }
    var first: [Float] = []
    for threads in [1, 4] {
      let models = try SpeechModelSet.load(store: ModelStore.standard(), turnThreads: threads)
      var times: [Double] = []
      var answers: [Float] = []
      for _ in 0..<3 {
        answers = try turns.map { turn in
          let started = ContinuousClock.now
          let answer = try turn.withUnsafeBufferPointer { try models.turnFinished($0) }
          times.append(ms(since: started))
          return answer
        }
      }
      if first.isEmpty { first = answers }
      times.sort()
      let apart = zip(first, answers).map { abs($0 - $1) }.max() ?? 0
      let changed = zip(first, answers).count { ($0 > 0.5) != ($1 > 0.5) }
      print(
        String(
          format:
            "%d threads: %.1f ms, %.1f at p90; %d turns, %d finished; answers apart by at most %.7f, %d decisions changed; print %08x",
          threads, times[times.count / 2], times[times.count * 9 / 10], turns.count, answers.count { $0 > 0.5 }, apart,
          changed,
          answers.reduce(UInt32(17)) { ($0 &* 31) ^ $1.bitPattern }))
    }
  }
}
