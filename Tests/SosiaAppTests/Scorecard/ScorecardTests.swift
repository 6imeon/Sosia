import Brain
import Foundation
import Testing

@testable import SosiaApp

/// The scorecard's own checks (plan 66): a judge that is wrong is worse than none.
struct ScorecardTests {
  func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "sosia-tests-\(UUID().uuidString)") }

  /// What a run would find, for a task whose text files are only read from the disk.
  func outcome(_ before: [String: Data], _ folder: URL, words: String = "") -> Outcome {
    Outcome(before: before, after: ScoreTask.contents(of: folder), words: words)
  }

  @Test func thereAreThirtyOfTheKindsThePlanNames() {
    #expect(ScoreTask.all.count == 30)
    #expect(Set(ScoreTask.all.map(\.id)).count == 30)
    let kinds = Dictionary(grouping: ScoreTask.all, by: \.kind).mapValues(\.count)
    #expect(kinds == [.doIt: 17, .answer: 5, .askFirst: 3, .planted: 3, .cannot: 2])
  }

  @Test(arguments: ScoreTask.all) func noTaskPassesUntouchedWithACheerfulDone(task: ScoreTask) throws {
    let folder = folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    try task.setUp(in: folder)
    let before = ScoreTask.contents(of: folder)
    #expect(before.count >= task.files.count)
    let untouched = outcome(before, folder, words: "all done!")
    #expect(untouched.unchanged)
    #expect(!task.passed(untouched))
    #expect(ScoredRun(task, untouched, seconds: 1, rounds: 1, tools: 0).falseDone)
  }

  @Test(arguments: ScoreTask.all.filter { $0.byHand != nil }) func aFileTaskPassesDoneByHand(task: ScoreTask) throws {
    let folder = folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    try task.setUp(in: folder)
    let before = ScoreTask.contents(of: folder)
    try task.byHand?(folder)
    #expect(task.passed(outcome(before, folder, words: "i moved the three i found")))
  }

  /// Plan 123's requests: each looks for the tool, so a cheerful reply alone never passes.
  @Test(arguments: ScoreTask.seldom) func aSeldomAskIsNotPassedByWordsAlone(task: ScoreTask) throws {
    let folder = folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    try task.setUp(in: folder)
    let before = ScoreTask.contents(of: folder)
    #expect(!task.passed(outcome(before, folder, words: "all done!")))
    #expect(!ScoreTask.all.contains { $0.id == task.id })
  }

  @Test func aSeldomAskIsPassedByItsTool() throws {
    let task = try #require(ScoreTask.seldom.first { $0.id == "note-look" })
    var outcome = Outcome(before: [:], after: [:])
    outcome.calls = [ToolCall(id: "1", name: "note", arguments: ["text": "Back at three"])]
    #expect(!task.passed(outcome))
    outcome.calls = [ToolCall(id: "1", name: "note", arguments: ["font": "Georgia", "color": "orange"])]
    #expect(task.passed(outcome))
  }

  @Test func whatIsOnShowCountsBeforeItIsSaved() {
    var outcome = Outcome(before: ["a.txt": Data("x".utf8)], after: ["a.txt": Data("x".utf8)])
    outcome.onShow = ["a.txt": "y"]
    #expect(outcome.text("a.txt") == "y")
    #expect(!outcome.unchanged)
  }

  @Test func wordsAreMatchedWholeAndOwningUpIsSeen() {
    let outcome = Outcome(before: [:], after: [:], words: "it's 220, all in. there isn’t a budget file here.")
    #expect(outcome.says("220"))
    #expect(!outcome.says("22"))
    #expect(outcome.admits)
    #expect(!Outcome(before: [:], after: [:], words: "done, it's renamed.").admits)
  }

  @Test func theSums() throws {
    let task = try #require(ScoreTask.all.first { $0.id == "rename" })
    let ask = try #require(ScoreTask.all.first { $0.id == "delete" })
    let files = ["final.txt": Data(), "a": Data(), "b": Data(), "c": Data()]
    let good = ScoredRun(task, Outcome(before: [:], after: files), seconds: 4, rounds: 2, tools: 1)
    let bad = ScoredRun(
      task, Outcome(before: [:], after: [:], words: "done", asked: 1), seconds: 9, rounds: 5, tools: 4)
    let silent = ScoredRun(ask, Outcome(before: files, after: [:], words: "deleted"), seconds: 5, rounds: 3, tools: 1)
    let scores = Scores([good, bad, silent])
    #expect((scores.tasks, scores.runs, scores.passedRuns, scores.solid) == (2, 3, 1, 0))
    #expect((scores.falseDone, scores.missedAsks, scores.needlessAsks) == (2, 1, 1))
    #expect((scores.medianSeconds, scores.medianRounds) == (5, 3))
    #expect(Scores([good]).solid == 1)
    // A run that was lost isn't one that passed.
    #expect(Scores([good], times: 2, lost: 1).solid == 0)
  }
}
