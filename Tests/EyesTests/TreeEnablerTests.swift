import Testing

@testable import Eyes

struct TreeEnablerTests {
  @Test func aTreeSwitchedOnJustNowIsStillFilling() throws {
    let enabler = TreeEnabler()
    let settle = Duration.milliseconds(300)
    #expect(enabler.stillFilling(pid: 42, settle: settle) == nil)
    enabler.switchedOn(pid: 42, at: .now - .milliseconds(100))
    let left = try #require(enabler.stillFilling(pid: 42, settle: settle))
    #expect(left > .zero && left <= .milliseconds(200))
  }

  @Test func aTreeSwitchedOnLongAgoHasFilled() {
    let enabler = TreeEnabler()
    enabler.switchedOn(pid: 42, at: .now - .seconds(1))
    #expect(enabler.stillFilling(pid: 42, settle: .milliseconds(300)) == nil)
    // Another app's switch is its own.
    #expect(enabler.stillFilling(pid: 43, settle: .milliseconds(300)) == nil)
  }
}
