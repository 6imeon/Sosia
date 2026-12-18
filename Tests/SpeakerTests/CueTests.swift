import AudioIO
import Testing

@testable import Speaker

/// The done sound in place of "Done." (docs/research/quiet-replies.md §2).
@Suite struct CueTests {
  @Test func theKnockIsShortSoftAndClickFree() {
    let samples = Cue.done.samples
    #expect(samples.count == Int(Double(Playback.sampleRate) * Cue.length))
    let loudest = samples.map(abs).max() ?? 0
    #expect(abs(loudest - Cue.peak) < 0.000_1)
    // It starts and ends at silence, so it doesn't click.
    #expect(abs(samples.first ?? 1) < 0.01)
    #expect(abs(samples.last ?? 1) < 0.001)
  }
}
