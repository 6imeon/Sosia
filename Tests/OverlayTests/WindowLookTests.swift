import SwiftUI
import Testing

@testable import Overlay

@Suite struct WindowLookTests {
  private nonisolated static let looks = OrbColour.allCases.flatMap {
    [WindowLook($0, dark: false), WindowLook($0, dark: true)]
  }

  /// The preview's words are over the last third of the panel, on the gradient there.
  @Test(arguments: looks) func theWordsOnThePanelRead(look: WindowLook) {
    let (top, bottom) = (look.panelTopTone, look.panelBottomTone)
    let ground = bottom.opacity(0.66).over(top)
    #expect(WindowLook.onPanel.contrast(with: ground) >= 4.5)
    #expect(WindowLook.onPanel.opacity(WindowLook.panelDetailOpacity).over(ground).contrast(with: ground) >= 4.5)
  }

  @Test(arguments: looks) func theAccentAndTheQuietWordsReadOnTheWindowAndItsCards(look: WindowLook) {
    #expect(look.accentTone.contrast(with: look.windowTone) >= WindowLook.accentContrast)
    for ground in [look.windowTone, look.cardTone] {
      #expect(look.theme.ink2.contrast(with: ground) >= 4.5)
      #expect(look.warningTone.contrast(with: ground) >= 4.5)
    }
  }

  @Test func theTickOnAFillReads() {
    for look in Self.looks { #expect(look.theme.onBody.contrast(with: look.theme.body) >= 3) }
  }
}
