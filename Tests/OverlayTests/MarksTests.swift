import CoreGraphics
import Safety
import Testing

@testable import Overlay

@Suite struct MarksTests {
  @Test func quartzRectsFlipToAppKit() {
    let quartz = CGRect(x: 100, y: 50, width: 40, height: 20)
    #expect(MarkGeometry.cocoa(quartz, primaryHeight: 1000) == CGRect(x: 100, y: 930, width: 40, height: 20))
    let dot = MarkGeometry.dot(at: CGPoint(x: 100, y: 50), primaryHeight: 1000)
    #expect(dot.midX == 100)
    #expect(dot.midY == 950)
  }

  @Test func marksGoOnlyToTheScreenTheyTouch() {
    let left = CGRect(x: -1000, y: 200, width: 1000, height: 800)
    let main = CGRect(x: 0, y: 0, width: 1500, height: 1000)
    let mark = Mark(
      serial: 1, kind: .box, rect: CGRect(x: -500, y: 300, width: 50, height: 50), label: nil, sticky: false)
    #expect(MarkGeometry.local([mark], on: main).isEmpty)
    #expect(MarkGeometry.local([mark], on: left).first?.rect == CGRect(x: 500, y: 100, width: 50, height: 50))
  }

  @Test func theConfirmRowSitsUnderTheTargetOrAboveItWhenThereIsNoRoom() {
    let screen = CGRect(x: 0, y: 0, width: 1500, height: 1000)
    let visible = CGRect(x: 0, y: 0, width: 1500, height: 970)
    let fallback = CGPoint(x: 750, y: 900)
    let under = ConfirmPanel.frame(
      near: CGRect(x: 600, y: 500, width: 80, height: 30), screen: screen, visible: visible, fallback: fallback)
    #expect(under.maxY == 490)
    #expect(under.midX == 640)
    let low = ConfirmPanel.frame(
      near: CGRect(x: 600, y: 20, width: 80, height: 30), screen: screen, visible: visible, fallback: fallback)
    #expect(low.minY == 60)
    let none = ConfirmPanel.frame(near: nil, screen: screen, visible: visible, fallback: fallback)
    #expect(none.maxY == 890)
    let edge = ConfirmPanel.frame(
      near: CGRect(x: 1480, y: 500, width: 20, height: 20), screen: screen, visible: visible, fallback: fallback)
    #expect(edge.maxX <= visible.maxX)
  }

  @Test func onlyRealHardwareEventsCanAnswer() {
    let hid = Int64(CGEventSourceStateID.hidSystemState.rawValue)
    let session = Int64(CGEventSourceStateID.combinedSessionState.rawValue)
    let own = Int64(CGEventSourceStateID.privateState.rawValue)
    #expect(RealInput.isReal(stateID: hid, userData: 0))
    #expect(!RealInput.isReal(stateID: hid, userData: SyntheticMarker.value))
    #expect(!RealInput.isReal(stateID: session, userData: 0))
    #expect(!RealInput.isReal(stateID: own, userData: 0))
  }

  @Test func theConfirmRowIgnoresEarlyAndRepeatedKeys() {
    #expect(!ConfirmPanel.takes(isRepeat: false, shownFor: .milliseconds(100)))
    #expect(!ConfirmPanel.takes(isRepeat: true, shownFor: .seconds(2)))
    #expect(ConfirmPanel.takes(isRepeat: false, shownFor: .milliseconds(400)))
  }
}
