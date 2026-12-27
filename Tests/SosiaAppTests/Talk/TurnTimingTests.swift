import Brain
import Foundation
import Testing

@testable import SosiaApp

struct TurnTimingTests {
  @Test func speechEndComesFromTheListenersOwnTimes() {
    let arrived = ContinuousClock.now
    // The turn ended 700 ms of audio after speech stopped; speech stops 200 ms after the last word.
    let end = TurnTiming.speechEnd(turnEndedArrived: arrived, turnEndedMs: 5_700, speechStoppedMs: 5_000)
    // 700 + 200
    #expect(arrived - end == .milliseconds(900))
    // Without a stop time, or with one after the end, the arrival is all there is.
    #expect(TurnTiming.speechEnd(turnEndedArrived: arrived, turnEndedMs: 5_700, speechStoppedMs: nil) == arrived)
    #expect(TurnTiming.speechEnd(turnEndedArrived: arrived, turnEndedMs: 5_700, speechStoppedMs: 6_000) == arrived)
  }

  @Test func onlyTheFirstMarkOfEachStageCounts() {
    let start = ContinuousClock.now
    var timing = TurnTiming(speechEnd: start)
    timing.mark(.firstWord, at: start + .milliseconds(640))
    timing.mark(.firstWord, at: start + .milliseconds(900))
    timing.mark(.done, at: start + .milliseconds(2_500))
    timing.tools = 2
    let line = timing.line(at: Date(timeIntervalSince1970: 1_000), session: 900)
    #expect(line.firstWordMs == 640)
    #expect(line.doneMs == 2_500)
    #expect(line.sentMs == nil)
    #expect(line.tools == 2)
    #expect(line.end == "completed")
    #expect(line.at == 1_000)
    #expect(line.session == 900)
  }

  @Test func toolTimeCountsOverlappingToolsOnceAndTheFirstTextIsInTheLine() {
    let start = ContinuousClock.now
    var timing = TurnTiming(speechEnd: start)
    timing.mark(.firstText, at: start + .milliseconds(1_200))
    // Two tools overlap from 1,000 to 1,500 ms, then a third runs 300 ms; a finish without a start counts nothing.
    timing.toolStarted("a", at: start + .milliseconds(1_000))
    timing.toolStarted("b", at: start + .milliseconds(1_200))
    timing.toolFinished("a", at: start + .milliseconds(1_400))
    timing.toolFinished("b", at: start + .milliseconds(1_500))
    timing.toolFinished("never", at: start + .milliseconds(1_600))
    timing.toolStarted("c", at: start + .milliseconds(2_000))
    timing.toolFinished("c", at: start + .milliseconds(2_300))
    let line = timing.line(at: Date(), session: 1)
    #expect(line.toolMs == 800)
    #expect(line.firstTextMs == 1_200)
    // A tool still running when the turn ends isn't counted.
    timing.toolStarted("d", at: start + .milliseconds(3_000))
    #expect(timing.line(at: Date(), session: 1).toolMs == 800)
  }

  @Test func theLineSaysWhatHearingTheEndTook() {
    var timing = TurnTiming(speechEnd: .now)
    #expect(timing.line(at: Date(), session: 1).decisionMs == nil)
    timing.hearing = TurnTiming.Hearing(words: 63.6, decision: 14.2, sureness: 0.876)
    let line = timing.line(at: Date(), session: 1)
    #expect(line.wordsMs == 64 && line.decisionMs == 14 && line.sureness == 88)
  }

  @Test func looksAndClearingMarksAreNotTheFirstThingSeen() {
    #expect(!TurnTiming.isSeen("ui_snapshot"))
    #expect(!TurnTiming.isSeen("screenshot"))
    #expect(!TurnTiming.isSeen("clear_marks"))
    #expect(TurnTiming.isSeen("point"))
    #expect(TurnTiming.isSeen("highlight"))
    #expect(TurnTiming.isSeen("click"))
  }

  @Test func aTurnSupersededBeforeItsAudioIsAWastedStart() {
    let start = ContinuousClock.now
    var timing = TurnTiming(speechEnd: start)
    timing.end = .superseded
    #expect(timing.wasted)
    timing.mark(.firstAudio, at: start + .milliseconds(800))
    #expect(!timing.wasted)
    timing.end = .cutIn
    #expect(!timing.wasted)
  }

  @Test func theTimingFileHoldsNumbersOnly() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sosia-timing-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let log = TimingLog(folder: folder)
    var timing = TurnTiming(speechEnd: .now)
    timing.mark(.sent)
    timing.end = .failed
    await log.write(timing.line(at: Date(), session: 1))
    await log.write(timing.line(at: Date(), session: 1))
    let url = folder.appending(path: "timings.jsonl")
    let text = try String(contentsOf: url, encoding: .utf8)
    let lines = text.split(separator: "\n")
    #expect(lines.count == 2)
    let object = try #require(
      try JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any])
    // The only string is how the turn ended, from a fixed list.
    let strings = object.filter { $0.value is String }
    #expect(strings.keys.sorted() == ["end"])
    #expect(object["end"] as? String == "failed")
    let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    #expect(permissions == 0o600)
  }

  @Test func aFullTimingFileIsMovedAside() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sosia-timing-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let log = TimingLog(folder: folder, limit: 10)
    let line = TurnTiming(speechEnd: .now).line(at: Date(), session: 1)
    await log.write(line)
    await log.write(line)
    let old = try String(contentsOf: folder.appending(path: "timings.old.jsonl"), encoding: .utf8)
    let new = try String(contentsOf: folder.appending(path: "timings.jsonl"), encoding: .utf8)
    #expect(old.split(separator: "\n").count == 1)
    #expect(new.split(separator: "\n").count == 1)
  }

  @Test func eachRoundIsTimedFromWhenTheModelWasAsked() throws {
    let start = ContinuousClock.now
    var timing = TurnTiming(speechEnd: start)
    timing.mark(.sent, at: start + .milliseconds(100))
    timing.round(
      ModelRound(
        began: start + .milliseconds(900), acted: start + .milliseconds(1_200), ended: start + .milliseconds(1_500),
        input: 9_000, cached: 8_000, output: 60, calls: 1))
    timing.toolStarted("a", at: start + .milliseconds(1_400))
    timing.toolFinished("a", at: start + .milliseconds(2_000))
    timing.round(ModelRound(began: start + .milliseconds(2_600), ended: start + .milliseconds(3_000)))
    let rounds = try #require(timing.line(at: .now, session: 0).rounds)
    #expect(
      rounds == [
        .init(
          askedMs: 100, beganMs: 900, actedMs: 1_200, endedMs: 1_500, inputTokens: 9_000, cachedTokens: 8_000,
          outputTokens: 60, calls: 1),
        .init(askedMs: 2_000, beganMs: 2_600, endedMs: 3_000, calls: 0),
      ])
  }

  @Test func aRoundAfterTheOwnersOwnStepWaitedFromItsEnd() {
    let start = ContinuousClock.now
    var timing = TurnTiming(speechEnd: start)
    timing.mark(.sent, at: start)
    timing.ownerFinished(at: start + .seconds(30))
    timing.round(ModelRound(began: start + .seconds(31), ended: start + .seconds(32)))
    #expect(timing.rounds.first?.askedMs == 30_000)
  }
}
