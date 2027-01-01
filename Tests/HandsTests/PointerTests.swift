import AXKit
import Foundation
import Safety
import Synchronization
import Testing

@testable import Hands

/// Sosia's own cards are out of the way before a pointer step, and hear when it is over (plan 63).
@Suite struct PointerTests {
  private struct Failed: Error {}

  /// The body fails, so nothing is posted and the real pointer isn't touched.
  @Test func theCardsGoFirstAndComeBackEvenAfterAFailure() async throws {
    let said = Mutex<[String]>([])
    // Slow to answer: the step has to wait for it.
    let slow: @Sendable (Bool) async -> Void = { using in
      try? await Task.sleep(for: .milliseconds(20))
      said.withLock { $0.append(using ? "shut" : "over") }
    }
    let made = Hands(ax: AXService(), stop: StopController(), usingPointer: slow)
    let hands = try #require(made)
    await #expect(throws: Failed.self) {
      try await hands.withPointer({}) {
        said.withLock { $0.append("step") }
        throw Failed()
      }
    }
    #expect(said.withLock { $0 } == ["shut", "step", "over"])
  }

  /// A paste has already waited for the app to act on it: a second gap after it made a diagram slower for nothing (plan 122).
  @Test func onlyAPasteNeedsNoGapAfterIt() {
    #expect(!Gesture.paste("a box").needsGap)
    for other in [Gesture.click(.zero), .move(.zero), .keys([]), .type("a"), .drag(from: .zero, to: .zero)] {
      #expect(other.needsGap)
    }
  }
}
