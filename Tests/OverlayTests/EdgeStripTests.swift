import AppKit
import QuartzCore
import Testing

@testable import Overlay

/// Plan 100: the edge light's surfaces go when Sosia sleeps, and come back too fast to see at a wake.
@Suite @MainActor struct EdgeStripTests {
  @Test func theStripsGoAsleepAndComeBackAtOnce() async throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    // The light's shaders load in the background.
    let end = ContinuousClock.now + .seconds(5)
    while overlay.edgeStrips == 0, .now < end { try await Task.sleep(for: .milliseconds(20)) }
    try #require(overlay.edgeStrips > 0, "no Metal here")
    let strips = overlay.edgeStrips
    overlay.sleep()
    // Still there while the light fades.
    #expect(overlay.edgeStrips == strips)
    try await Task.sleep(for: .seconds(Tokens.Time.edgeFade + 0.4))
    #expect(overlay.edgeStrips == 0)
    let start = ContinuousClock.now
    try #require(overlay.wake())
    let took = ContinuousClock.now - start
    print("BENCH wake with the strips made again: \(took)")
    #expect(overlay.edgeStrips == strips)
    #expect(took < .milliseconds(100))
    // A wake during the fade keeps them.
    overlay.sleep()
    overlay.wake()
    try await Task.sleep(for: .seconds(Tokens.Time.edgeFade + 0.4))
    #expect(overlay.edgeStrips == strips)
    overlay.sleep()
  }
}
