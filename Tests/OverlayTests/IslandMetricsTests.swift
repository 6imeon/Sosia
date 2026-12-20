import CoreGraphics
import Testing

@testable import Overlay

@Suite struct IslandMetricsTests {
  @Test func narrowUnlessThereAreWordsOrAQuestion() {
    // The mockup's 268 clips the timer even for "Listening"; natively the island grows just enough to show it.
    #expect(IslandMetrics.width(label: "", wide: false) == 268)
    let listening = IslandMetrics.width(label: "Listening", wide: false)
    #expect(listening >= 268 && listening < 300)
    #expect(IslandMetrics.width(label: "Listening", wide: true) == 500)
  }

  @Test func aLongStepLabelWidensTheIslandInsteadOfBeingClipped() {
    let label = "Drafting a reply to the invoice"
    let width = IslandMetrics.width(label: label, wide: false)
    #expect(width > 268)
    #expect(width <= 500)
    #expect(IslandMetrics.fit(label, in: width) == label)
  }

  @Test func aLabelTooLongForTheWidestIslandLosesWholeWords() {
    let label = Array(repeating: "Searching", count: 30).joined(separator: " ")
    let fitted = IslandMetrics.fit(label, in: 500)
    #expect(fitted.hasSuffix("Searching…"))
    #expect(IslandMetrics.textWidth(fitted, IslandMetrics.stateFont) <= 500 - IslandMetrics.rowChrome)
  }

  @Test func heightGrowsForWordsAndTheAskRow() {
    let plain = IslandMetrics.height(caption: false, asking: false)
    #expect(plain == 48)
    #expect(IslandMetrics.height(caption: true, asking: false) > plain)
    #expect(IslandMetrics.height(caption: false, asking: true) == plain + 44)
  }

  @Test func theTimerReadsMinutesAndSeconds() {
    #expect(IslandMetrics.timer(0) == "0:00")
    #expect(IslandMetrics.timer(75) == "1:15")
    #expect(IslandMetrics.timer(-3) == "0:00")
  }

  @Test func theUsersWordsStartWithYouAndEndProvisionally() {
    let runs = IslandMetrics.runs(Caption(.you, "Find the Q3 invoice from Northwind", provisionalWords: 2))
    #expect(runs.prefix == "You")
    #expect(runs.settled == "Find the Q3 invoice")
    #expect(runs.provisional == "from Northwind")
    let sosia = IslandMetrics.runs(Caption(.sosia, "Sent."))
    #expect(sosia.prefix == nil)
    #expect(sosia.settled == "Sent.")
    #expect(sosia.provisional.isEmpty)
    #expect(IslandMetrics.runs(Caption(.you, "Hi", provisionalWords: 5)).provisional == "Hi")
  }
}

@MainActor
@Suite struct TaskListTests {
  static let list = TaskList(
    items: [
      TaskList.Item(text: "Open Mail", mark: .done),
      TaskList.Item(text: "Write the subject", mark: .now),
      TaskList.Item(text: "Send", mark: .todo),
    ], progress: "2/3")

  @Test func theIslandNamesTheCurrentItemWhileWorking() {
    let model = IslandModel()
    model.phase = .working
    model.step = "Typing"
    #expect(model.label == "Typing")
    model.plan = Self.list
    #expect(Self.list.current == "Write the subject")
    #expect(model.label == "2/3 · Write the subject")
    model.phase = .listening
    #expect(model.label == OverlayPhase.listening.word)
  }

  @Test func aFinishedListHasNoLabelAndTheBoxGrowsForAList() {
    let finished = TaskList(items: [TaskList.Item(text: "Send", mark: .done)], progress: nil)
    #expect(finished.label == nil)
    #expect(TranscriptView.height(plan: nil) == TranscriptView.captionsHeight)
    #expect(TranscriptView.height(plan: Self.list) > TranscriptView.captionsHeight)
  }
}

/// The pace (plan 18): the pointer's travel scales, and at the fastest it jumps; the island names a pace that
/// isn't the usual one.
@MainActor
@Suite struct PacePointerTests {
  @Test(arguments: [1.0, 0.5, 0.0])
  func thePointersTravelFollowsThePace(scale: Double) {
    let pointer = GhostPointer()
    pointer.place(at: .zero)
    let duration = pointer.move(to: CGPoint(x: 400, y: 0), reduceMotion: false, scale: scale)
    #expect(abs(duration - Tokens.Pointer.duration(distance: 400) * scale) < 0.0001)
    #expect(pointer.position == CGPoint(x: 400, y: 0))
  }

  @Test func theIslandNamesAPaceThatIsntTheUsualOne() {
    let model = IslandModel()
    model.phase = .working
    model.step = "Typing"
    #expect(model.label == "Typing")
    model.paceTag = "Quick"
    #expect(model.label == "Quick · Typing")
    model.phase = .listening
    #expect(model.label == "Quick · Listening")
    model.phase = .idle
    #expect(model.label.isEmpty)
  }

  /// "Screen 2 only" comes first, then the pace (plan 28).
  @Test func theIslandNamesTheScreenLimit() {
    let model = IslandModel()
    model.phase = .working
    model.step = "Typing"
    model.fenceTag = "Screen 2 only"
    #expect(model.label == "Screen 2 only · Typing")
    model.paceTag = "Quick"
    #expect(model.label == "Screen 2 only · Quick · Typing")
    model.phase = .idle
    #expect(model.label.isEmpty)
  }
}
