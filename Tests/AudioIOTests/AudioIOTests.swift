import Testing

@testable import AudioIO

@Test func moduleIsPresent() {
  #expect(AudioIOModule.name == "AudioIO")
}
