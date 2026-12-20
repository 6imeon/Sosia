import CoreGraphics
import Testing

@testable import Overlay

/// The dozing island (plan 37): small, "Asleep", Stop alone; and a task's end opens its card.
@Suite @MainActor
struct DozingIslandTests {
  @Test func dozingIsTheSmallIslandWithStopAlone() {
    let model = IslandModel()
    model.dozing = true
    #expect(model.label == IslandModel.asleepLabel)
    #expect(model.showsPill)
    #expect(model.width == IslandMetrics.pillWidth(IslandModel.asleepLabel, withMute: false))
    #expect(
      IslandMetrics.pillWidth(IslandModel.asleepLabel, withMute: false)
        < IslandMetrics.pillWidth(IslandModel.asleepLabel))
  }

  @Test func dozingTheOrbTakesClicks() {
    let model = IslandModel()
    let group = CGRect(x: 0, y: 0, width: 400, height: 300)
    model.quiet = true
    // Quiet and awake, the orb above the pill lets clicks through.
    let quiet = model.hitRects(in: group, withJobs: false)
    #expect(quiet.count == 1)
    #expect(!quiet.contains { $0.contains(CGPoint(x: group.midX, y: group.maxY - 20)) })
    model.quiet = false
    model.dozing = true
    let dozing = model.hitRects(in: group, withJobs: false)
    #expect(dozing.count == 2)
    #expect(dozing.contains { $0.contains(CGPoint(x: group.midX, y: group.maxY - 20)) })
  }

  private func card(_ id: Int, _ state: JobLook, _ line: String = "") -> JobCard {
    JobCard(id: id, title: "T", app: "A", bundleID: nil, state: state, line: line, answers: [])
  }

  @Test func dozingATaskThatEndsOpensItsCard() {
    let before = [card(1, .working), card(2, .working)]
    let after = [card(1, .done, "Saved"), card(2, .working)]
    #expect(JobLayout.opensByItself(before: before, after: after, open: nil, ended: true) == 1)
    // Quiet but awake, only a question opens a card.
    #expect(JobLayout.opensByItself(before: before, after: after, open: nil) == nil)
    let failed = [card(1, .working), card(2, .failed, "Crashed")]
    #expect(JobLayout.opensByItself(before: before, after: failed, open: nil, ended: true) == 2)
    // One already done doesn't open again.
    #expect(JobLayout.opensByItself(before: after, after: after, open: nil, ended: true) == nil)
  }
}
