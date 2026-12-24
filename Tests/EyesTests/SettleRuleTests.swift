import AXKit
import CoreGraphics
import Foundation
import Testing

@testable import Eyes

/// The settle rule after a step (plan 16; docs/research/see-in-time-and-games.md §4.1).
struct SettleRuleTests {
  let rule = SettleRule()

  func ms(_ value: Int) -> Duration { .milliseconds(value) }

  @Test func itAlwaysWaitsTheMinimumFirst() {
    #expect(rule.verdict(lastFrame: ms(10), sinceStep: ms(20)) == .wait(until: ms(60)))
    #expect(rule.verdict(lastFrame: nil, sinceStep: .zero) == .wait(until: ms(60)))
  }

  @Test func noChangeAfterTheStepIsUnchangedOnceTheFirstChangeWindowPasses() {
    #expect(rule.verdict(lastFrame: nil, sinceStep: ms(100)) == .wait(until: ms(250)))
    #expect(rule.verdict(lastFrame: nil, sinceStep: ms(250)) == .done(.unchanged))
  }

  @Test func framesFromBeforeTheStepDontCount() {
    #expect(rule.verdict(lastFrame: ms(-40), sinceStep: ms(100)) == .wait(until: ms(250)))
    #expect(rule.verdict(lastFrame: ms(-40), sinceStep: ms(300)) == .done(.unchanged))
    #expect(rule.verdict(lastFrame: .zero, sinceStep: ms(300)) == .done(.unchanged))
  }

  @Test func anEarlyFrameDoesntSettleItOnItsOwn() {
    // A caret blink 20 ms after the step: quiet counts from the minimum, so a slow app's change at 200 ms still
    // lands before the rule could say settled.
    #expect(rule.verdict(lastFrame: ms(20), sinceStep: ms(170)) == .wait(until: ms(210)))
    #expect(rule.verdict(lastFrame: ms(200), sinceStep: ms(210)) == .wait(until: ms(350)))
  }

  @Test func aChangeThenQuietIsSettled() {
    // 2048: the slide starts at once, the new tile lands by about 300 ms.
    #expect(rule.verdict(lastFrame: ms(70), sinceStep: ms(100)) == .wait(until: ms(220)))
    #expect(rule.verdict(lastFrame: ms(300), sinceStep: ms(320)) == .wait(until: ms(450)))
    #expect(rule.verdict(lastFrame: ms(300), sinceStep: ms(450)) == .done(.settled))
  }

  @Test func aChangeAfterTheFirstChangeWindowStillCounts() {
    // A slow app draws late: once it has, the rule waits for quiet as usual.
    #expect(rule.verdict(lastFrame: ms(400), sinceStep: ms(420)) == .wait(until: ms(550)))
    #expect(rule.verdict(lastFrame: ms(400), sinceStep: ms(560)) == .done(.settled))
  }

  @Test func aScreenThatKeepsChangingStopsAtTheCap() {
    #expect(rule.verdict(lastFrame: ms(1450), sinceStep: ms(1460)) == .wait(until: ms(1500)))
    #expect(rule.verdict(lastFrame: ms(1490), sinceStep: ms(1500)) == .done(.stillChanging))
  }

  @Test func theCaptionSaysHowTheFrameWasTaken() {
    #expect(ScreenFrame.words(.settled).contains("settled"))
    #expect(ScreenFrame.words(.stillChanging).contains("still changing"))
    #expect(ScreenFrame.words(.unchanged).contains("nothing changed"))
  }
  @Test func aFrameOfOneAppSaysWhatIsLeftOut() {
    let display = DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900))
    var frame = ScreenFrame(
      jpeg: Data(), size: CGSize(width: 1440, height: 900), display: display, region: nil, takenAt: .now)
    #expect(!frame.caption.contains("only"))
    frame.onlyApp = "Claude"
    #expect(frame.caption.contains("only Claude's windows"))
    #expect(frame.caption.contains("model px"))
  }
}
