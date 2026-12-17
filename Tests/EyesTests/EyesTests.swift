import Testing

@testable import Eyes

@Test func moduleIsPresent() {
  #expect(EyesModule.name == "Eyes")
}
