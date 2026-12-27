import AppKit
import Testing

@testable import Overlay

/// Spike 5's click-through and focus checks, as far as they can be checked without a person at the Mac.
@MainActor
struct OverlayPanelTests {
  @Test func stageIsClickThroughAndNeverTakesFocus() {
    let panel = OverlayPanel(frame: NSRect(x: 0, y: 0, width: 200, height: 100), interactive: false)
    #expect(panel.ignoresMouseEvents)
    #expect(!panel.canBecomeKey)
    #expect(!panel.canBecomeMain)
    #expect(panel.styleMask.contains(.nonactivatingPanel))
  }

  @Test func islandTakesClicksButNotFocus() {
    let panel = OverlayPanel(frame: NSRect(x: 0, y: 0, width: 280, height: 40), interactive: true)
    #expect(!panel.ignoresMouseEvents)
    #expect(!panel.canBecomeKey)
    #expect(panel.styleMask.contains(.nonactivatingPanel))
  }

  @Test func floatsAboveFullScreenAppsAndStaysOutOfCapture() {
    let panel = OverlayPanel(frame: NSRect(x: 0, y: 0, width: 10, height: 10), interactive: false)
    #expect(panel.level == .screenSaver)
    #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
    #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
    if !OverlayPanel.capturable {
      #expect(panel.sharingType == .none)
    }
  }

  /// The owner's switch counts at once, for windows already made and ones made after (plan 101).
  @Test func theOwnerCanShowSosiaInRecordings() {
    let made = OverlayPanel(frame: NSRect(x: 0, y: 0, width: 10, height: 10), interactive: false)
    OverlayPanel.setRecorded(true)
    defer { OverlayPanel.setRecorded(false) }
    #expect(made.sharingType == .readOnly)
    #expect(OverlayPanel(frame: .zero, interactive: false).sharingType == .readOnly)
    // The question and the typing field are windows of their own kind.
    let card = ConfirmCard(summary: "Send the reply to Sam", button: "Send", frame: nil)
    #expect(ConfirmPanel(card: card, theme: .day).sharingType == .readOnly)
    let field = {
      TypePanel(
        top: CGPoint(x: 400, y: 800), visible: CGRect(x: 0, y: 0, width: 800, height: 800), draft: .init(), theme: .day)
    }
    #expect(field().sharingType == .readOnly)
    OverlayPanel.setRecorded(false)
    if !OverlayPanel.capturable {
      #expect(made.sharingType == .none && field().sharingType == .none)
      #expect(ConfirmPanel(card: card, theme: .day).sharingType == .none)
    }
  }

  @Test func stageViewLetsClicksThrough() {
    let view = StageView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    #expect(view.hitTest(NSPoint(x: 50, y: 50)) == nil)
  }
}
