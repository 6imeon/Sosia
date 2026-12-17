import Testing

@testable import Safety

@Test func moduleIsPresent() {
  #expect(SafetyModule.name == "Safety")
}
