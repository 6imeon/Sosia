import Testing

@testable import Speaker

@Test func moduleIsPresent() {
  #expect(SpeakerModule.name == "Speaker")
}
