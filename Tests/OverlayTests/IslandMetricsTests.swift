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
