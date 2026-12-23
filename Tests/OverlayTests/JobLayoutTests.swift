import CoreGraphics
import Testing

@testable import Overlay

/// Task icons beside the island and their cards (plan 29, design 1).
@MainActor
@Suite struct JobLayoutTests {
  static func job(_ id: Int, _ state: JobLook = .working, answers: [String] = []) -> JobCard {
    JobCard(
      id: id, title: "Task \(id)", app: "Claude", bundleID: nil, state: state, line: "Running the tests",
      answers: answers)
  }

  @Test func iconsAlternateLeftAndRightWithNeedsYouNearest() {
    let jobs = [Self.job(1), Self.job(2), Self.job(3, .needsYou, answers: ["Yes"]), Self.job(4)]
    let layout = JobLayout.make(jobs: jobs, open: nil, small: false, island: 300, row: 24, clear: .zero)
    let x = Dictionary(uniqueKeysWithValues: layout.spots.map { ($0.id, $0.centre.x) })
    // The task that needs the owner is nearest the island, on the left.
    let x3 = x[3] ?? 0
    #expect(x3 < 0 && abs(x3) == 150 + Tokens.Job.gap + layout.outer / 2)
    #expect((x[1] ?? 0) > 0)
    #expect((x[2] ?? 0) < x3)
    #expect((x[4] ?? 0) > (x[1] ?? 0))
    #expect(layout.spots.allSatisfy { $0.centre.y == 24 })
    // Two each side: the group reaches the same distance both ways.
    #expect(abs(x[2] ?? 0) == abs(x[4] ?? 0))
  }

  /// Beside the widest island twelve stay on a 1,024 pt screen; what waits its turn is what goes without (plan 55).
  @Test func twelveFitBesideTheWidestIsland() {
    let layout = JobLayout.make(
      jobs: (1...14).map { Self.job($0, .queued) } + [Self.job(15)], open: nil, small: false,
      island: Tokens.Island.wideWidth, row: 24,
      clear: .zero)
    #expect(layout.spots.count == 12 && layout.spots.first?.id == 15 && layout.reach.width <= 512)
  }

  @Test func aQueuedOneCanBeStopped() {
    #expect(JobCardMetrics.buttons(Self.job(1, .queued)).map(\.action) == [.show, .stop])
  }

  @Test func speechOffUsesSmallerIcons() {
    let small = JobLayout.make(jobs: [Self.job(1)], open: nil, small: true, island: 100, row: 60, clear: .zero)
    let large = JobLayout.make(jobs: [Self.job(1)], open: nil, small: false, island: 100, row: 24, clear: .zero)
    #expect(small.size == Tokens.Job.smallIcon)
    #expect(large.size == Tokens.Job.icon)
  }

  @Test func theCardHangsUnderItsIconAndClearsTheIsland() throws {
    let jobs = [Self.job(1), Self.job(2)]
    let layout = JobLayout.make(
      jobs: jobs, open: 2, small: false, island: 300, row: 24, clear: CGSize(width: 300, height: 120))
    let card = try #require(layout.card)
    let spot = try #require(layout.spots.first { $0.id == 2 })
    #expect(card.midX == spot.centre.x)
    #expect(card.width == Tokens.Job.cardWidth)
    // The card would cover the island and its card, so it goes under them.
    #expect(card.minY == 120 + Tokens.Job.cardGap)
    #expect(layout.reach.height == card.maxY)
  }

  @Test func buttonsFollowTheTasksState() {
    #expect(JobCardMetrics.buttons(Self.job(1)).map(\.title) == ["Show", "Stop this task"])
    #expect(JobCardMetrics.buttons(Self.job(1, .waiting)).map(\.action) == [.show, .stop])
    let asks = Self.job(1, .needsYou, answers: ["Plain CSS", "Tailwind"])
    #expect(JobCardMetrics.buttons(asks).map(\.title) == ["Plain CSS", "Tailwind", "Show me", "Stop this task"])
    #expect(JobCardMetrics.buttons(asks).first?.action == .answer("Plain CSS"))
    for state in [JobLook.done, .stopped, .failed] {
      #expect(JobCardMetrics.buttons(Self.job(1, state)).map(\.action) == [.show, .clear])
    }
  }

  @Test func manyAnswersWrapIntoMoreRowsAndAGrowingCard() {
    let few = Self.job(1, .needsYou, answers: ["Yes", "No"])
    let many = Self.job(
      1, .needsYou,
      answers: ["A long first answer here", "A long second answer", "A long third answer", "Fourth"])
    #expect(JobCardMetrics.buttonRows(few) == 1)
    #expect(JobCardMetrics.buttonRows(many) >= 2)
    #expect(JobCardMetrics.size(many).height > JobCardMetrics.size(few).height)
  }

  @Test func theGroupGrowsBothWaysAndTheIconsAndCardTakeClicks() {
    let model = IslandModel()
    let plain = model.groupSize
    model.jobs = [Self.job(1), Self.job(2), Self.job(3)]
    let grown = model.groupSize
    #expect(grown.width > plain.width)
    let group = CGRect(x: 1000 - grown.width / 2, y: 500, width: grown.width, height: grown.height)
    // The island and three icons.
    #expect(model.hitRects(in: group).count == 4)
    model.openJob = 1
    let open = model.groupSize
    #expect(open.height > grown.height)
    let opened = CGRect(x: 1000 - open.width / 2, y: 500, width: open.width, height: open.height)
    let rects = model.hitRects(in: opened)
    #expect(rects.count == 5)
    // Every icon sits beside the island, at its row's height.
    let island = rects[0]
    for icon in rects[1...3] {
      #expect(icon.maxX <= island.minX || icon.minX >= island.maxX)
      #expect(abs(icon.midY - (opened.maxY - model.rowMiddle)) < 0.5)
    }
  }

  @Test func withSpeechOffTheIconsSitBesideThePill() {
    let model = IslandModel()
    model.quiet = true
    model.jobs = [Self.job(1)]
    let size = model.groupSize
    let group = CGRect(x: 0, y: 0, width: size.width, height: size.height)
    let rects = model.hitRects(in: group)
    let pill = rects[0]
    let icon = rects[1]
    #expect(abs(icon.midY - pill.midY) < 0.5)
    #expect(icon.width == Tokens.Job.smallIcon + 2 * Tokens.Job.ringOutset)
  }

  @Test func aQuestionOnScreenBringsTheFullSizeIconsBack() {
    let model = IslandModel()
    model.quiet = true
    model.ask = ConfirmCard(summary: "Send it?", button: "Send", frame: nil)
    model.jobs = [Self.job(1)]
    #expect(model.jobLayout.size == Tokens.Job.icon)
  }

  @Test func sosiasOwnPointerPassesOverTheTasks() {
    let model = IslandModel()
    model.jobs = [Self.job(1), Self.job(2)]
    model.openJob = 1
    let size = model.groupSize
    let group = CGRect(x: 0, y: 0, width: size.width, height: size.height)
    #expect(model.hitRects(in: group).count == 4)
    #expect(model.hitRects(in: group, withJobs: false).count == 1)
  }

  @Test func theCardStaysOnANarrowScreen() throws {
    let jobs = (1...6).map { Self.job($0) }
    let layout = JobLayout.make(
      jobs: jobs, open: 6, small: false, island: 500, row: 24, clear: CGSize(width: 500, height: 120),
      screenHalf: 512)
    let card = try #require(layout.card)
    #expect(card.maxX <= 512 - JobLayout.screenMargin)
    #expect(card.minX >= -512 + JobLayout.screenMargin)
  }

  @Test func withSpeechOffANewQuestionOpensItsCard() {
    let working = Self.job(1)
    let asks = Self.job(1, .needsYou, answers: ["Yes"])
    #expect(JobLayout.opensByItself(before: [working], after: [asks], open: nil) == 1)
    // Already asking the same question: nothing opens again.
    #expect(JobLayout.opensByItself(before: [asks], after: [asks], open: nil) == nil)
    // A new question on the same task opens it again.
    var again = asks
    again.line = "And the colour?"
    #expect(JobLayout.opensByItself(before: [asks], after: [again], open: nil) == 1)
    // Over another task's open card, but not over one that is itself waiting on the owner.
    let other = Self.job(2)
    #expect(JobLayout.opensByItself(before: [working, other], after: [asks, other], open: 2) == 1)
    let otherAsks = Self.job(2, .needsYou, answers: ["No"])
    #expect(JobLayout.opensByItself(before: [working, otherAsks], after: [asks, otherAsks], open: 2) == nil)
  }

  @Test func buttonsWrapTheSameWayTheyAreMeasured() {
    #expect(ButtonWrap.rows([100, 100, 100], in: 250, gap: 6) == [[0, 1], [2]])
    #expect(ButtonWrap.rows([400, 50], in: 250, gap: 6) == [[0], [1]])
    #expect(ButtonWrap.rows([], in: 250, gap: 6).isEmpty)
  }
}
