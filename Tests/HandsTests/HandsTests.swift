import Testing

@testable import Hands

@Test func moduleIsPresent() {
  #expect(HandsModule.name == "Hands")
}
