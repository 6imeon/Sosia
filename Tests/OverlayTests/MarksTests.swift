import AppKit
import Safety
import SwiftUI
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

  @Test func theConfirmTagIsWideEnoughForItsQuestion() {
    for summary in ["Send this reply to Dana?", "Delete these three files from the shared folder for good?"] {
      let card = ConfirmCard(summary: summary, button: "Send", frame: nil)
      let ideal = NSHostingView(rootView: ConfirmTag(card: card, theme: .night) { _ in }).fittingSize
      #expect(ConfirmPanel.size(for: card).width >= ideal.width)
    }
  }

  @Test func theConfirmTagSitsBesideTheTargetThenLeftThenUnder() {
    let screen = CGRect(x: 0, y: 0, width: 1500, height: 1000)
    let visible = CGRect(x: 0, y: 0, width: 1500, height: 970)
    let fallback = CGPoint(x: 750, y: 900)
    let size = CGSize(width: 300, height: 40)
    // Room on the right: 12 pt right of the ring (3 pt outside the target), centred on it.
    let right = ConfirmPanel.frame(
      near: CGRect(x: 600, y: 500, width: 80, height: 30), size: size, screen: screen, visible: visible,
      fallback: fallback)
    #expect(right.minX == 695)  // 680 + 3 + 12
    #expect(right.midY == 515)
    // No room on the right: on the left.
    let left = ConfirmPanel.frame(
      near: CGRect(x: 1300, y: 500, width: 150, height: 30), size: size, screen: screen, visible: visible,
      fallback: fallback)
    #expect(left.maxX == 1285)  // 1300 − 3 − 12
    // No room either side: under it.
    let wide = ConfirmPanel.frame(
      near: CGRect(x: 100, y: 500, width: 1300, height: 30), size: size, screen: screen, visible: visible,
      fallback: fallback)
    #expect(wide.maxY == 485)  // 500 − 3 − 12
    // No target: under the island.
    let none = ConfirmPanel.frame(near: nil, size: size, screen: screen, visible: visible, fallback: fallback)
    #expect(none.maxY == 888)
    // Always inside the visible frame.
    let corner = ConfirmPanel.frame(
      near: CGRect(x: 1480, y: 960, width: 20, height: 20), size: size, screen: screen, visible: visible,
      fallback: fallback)
    #expect(visible.contains(corner))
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

  @Test func onlyAFreshMouseClickCanAnswerByClick() {
    #expect(ConfirmPanel.isClick(.leftMouseUp, age: 0.01))
    #expect(ConfirmPanel.isClick(.leftMouseDown, age: 0.2))
    #expect(!ConfirmPanel.isClick(.leftMouseUp, age: 0.6))  // an old click
    #expect(!ConfirmPanel.isClick(.keyDown, age: 0.01))  // a key, as an accessibility press might find
    #expect(!ConfirmPanel.isClick(.rightMouseUp, age: 0.01))
    #expect(!ConfirmPanel.isClick(.mouseMoved, age: 0))
  }

  @Test func theConfirmRowIgnoresEarlyAndRepeatedKeys() {
    #expect(!ConfirmPanel.takes(isRepeat: false, shownFor: .milliseconds(100)))
    #expect(!ConfirmPanel.takes(isRepeat: true, shownFor: .seconds(2)))
    #expect(ConfirmPanel.takes(isRepeat: false, shownFor: .milliseconds(400)))
  }
}
