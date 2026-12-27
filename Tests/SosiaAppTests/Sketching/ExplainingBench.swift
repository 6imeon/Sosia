import AudioIO
import Brain
import Foundation
import Listener
import Speaker
import Synchronization
import Testing

@testable import SosiaApp

/// How well a drawing and its voice keep together (plan 99, docs/research/explaining-as-it-draws.md): Sosia's own voice,
/// conversation and tools in real time, without a model or any sound. A piece takes the model as long as the owner's own
/// drawings did, and a part as long as a paste does. Run by hand:
///   SOSIA_EXPLAIN_BENCH=1 swift test --filter ExplainingBench
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_EXPLAIN_BENCH"] == "1"), .serialized)
@MainActor
struct ExplainingBench {
  enum Way: String, CaseIterable {
    case free = "each at its own pace"
    case waits = "in step, model waits"
    case ahead = "in step, model ahead"
  }

  static let sentences = [
    "This is the Earth, with the sea all the way around it.", "Over here is the Moon, and it pulls on the sea.",
    "The sea nearest the Moon is pulled hardest, so it bulges towards it.",
    "On the far side the pull is weakest, so the sea is left behind in a second bulge.",
    "In between, the water is drawn away, and that is low tide.",
    "As the Earth turns, you pass through both bulges, so most coasts get two high tides a day.",
  ]
  /// How many parts a piece has, and how long each takes to go on: a paste with its pauses. Before plan 100 that was 925 ms,
  /// from the owner's logs.
  nonisolated struct Pace: Sendable, CustomStringConvertible {
    var piece: Int
    var part: Int
    var parts: [Int]
    var description: String { "a piece every \(piece) ms, a part in \(part) ms, \(parts.reduce(0, +)) parts" }
  }
  nonisolated static let paces = [
    Pace(piece: 4_200, part: 925, parts: [3, 3, 4, 3, 4, 3]), Pace(piece: 4_200, part: 250, parts: [3, 3, 4, 3, 4, 3]),
  ]
  /// What the gate and the pointer take before the first, from the same logs.
  static let gate: Duration = .milliseconds(200)

  private struct Log {
    var heard: [Int: Duration] = [:]
    var drawn: [Int: Duration] = [:]
  }

  @Test(.timeLimit(.minutes(4)), arguments: paces)
  func keepTogether(_ pace: Pace) async throws {
    let voice = VoiceChoice.standard.make()
    try await voice.prepare()
    for try await _ in voice.speak("Ready.") {}
    let lines = await withTaskGroup(of: String.self) { group in
      for way in Way.allCases { group.addTask { await Self.run(way, voice, pace) } }
      var lines: [String] = []
      for await line in group { lines.append(line) }
      return lines.sorted()
    }
    print("BENCH \(pace), voice \(voice.name)\n" + lines.joined(separator: "\n"))
  }

  private static func run(_ way: Way, _ voice: any TextToSpeech, _ pace: Pace) async -> String {
    let playback = Playback()
    let log = Mutex(Log())
    let brain = FakeBrain { _, continuation in
      continuation.yield(.toolStarted(ToolCall(id: "1", name: "sketch", arguments: ["say": "x"]), summary: "Drawing"))
    }
    let conversation = Conversation(
      brain: brain, speaker: SpeakQueue(voice: voice, playback: playback), playback: playback,
      gate: SteeringTests.quickGate())
    let (events, listen) = AsyncStream.makeStream(of: ListenEvent.self)
    let running = Task { await conversation.run(listening: events) }
    await conversation.wake()
    listen.yield(.speechStarted(atMs: 0))
    listen.yield(.turnEnded(atMs: 0, text: "Draw me how tides work", reason: .smartTurn))
    while brain.inputs.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
    try? await Task.sleep(for: .milliseconds(50))
    let start = ContinuousClock.now
    let sound = Mutex<[Duration]>([])
    let speakers = Task.detached {
      var block = [Float](repeating: 0, count: Playback.sampleRate / 100)
      var due = start
      while !Task.isCancelled {
        block.withUnsafeMutableBufferPointer { playback.render(into: $0) }
        let heard = due - start
        if block.contains(where: { abs($0) > 0.01 }) { sound.withLock { $0.append(heard) } }
        due += .milliseconds(10)
        try? await Task.sleep(until: due, tolerance: .milliseconds(1))
      }
    }
    @Sendable func explain(_ words: String) async -> Told {
      let index = Self.sentences.firstIndex(of: words) ?? 0
      let hear: @Sendable () async -> Told = {
        let told = await conversation.tell(words)
        log.withLock { $0.heard[index] = .now - start }
        return told
      }
      if way == .free { Task { await hear() } } else { _ = await hear() }
      try? await Task.sleep(for: Self.gate)
      log.withLock { $0.drawn[index] = .now - start }
      try? await Task.sleep(for: .milliseconds(pace.part * pace.parts[index]))
      return .begun
    }
    let rig = HostRig(answer: .confirmed, tell: explain)
    for (index, sentence) in sentences.enumerated() {
      try? await Task.sleep(for: .milliseconds(pace.piece))
      let order = index == 0 ? "first" : index == sentences.count - 1 ? "last" : "more"
      _ = await rig.call(
        "sketch",
        [
          "piece": .string(order), "say": .string(sentence), "how": "screen", "because": "user",
          "parts": [["path": "M0 0L9 9"]],
        ])
      if way != .ahead { _ = await rig.host.drawingEnds() }
    }
    while playback.isPlaying || log.withLock({ $0.heard.count }) < sentences.count {
      try? await Task.sleep(for: .milliseconds(20))
    }
    speakers.cancel()
    listen.finish()
    await conversation.sleep()
    running.cancel()
    return report(way, log.withLock { $0 }, sound.withLock { $0 })
  }

  private static func report(_ way: Way, _ log: Log, _ sound: [Duration]) -> String {
    func seconds(_ time: Duration) -> Double { (time / .milliseconds(10)).rounded() / 100 }
    let apart = sentences.indices.map { abs(seconds((log.drawn[$0] ?? .zero) - (log.heard[$0] ?? .zero))) }
    // Pauses longer than the breath between two sentences.
    let pauses = zip(sound, sound.dropFirst()).map { seconds($1 - $0) }.filter { $0 > 0.6 }
    return "BENCH \(way.rawValue): first word \(seconds(sound.first ?? .zero)) s, first line "
      + "\(seconds(log.drawn[0] ?? .zero)) s; drawing and sentence apart by at most \(apart.max() ?? 0) s; pauses "
      + "\(pauses), \((pauses.reduce(0, +) * 100).rounded() / 100) s in all; over at \(seconds(sound.last ?? .zero)) s"
  }
}
