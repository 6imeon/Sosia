import Testing

@testable import Listener

@Test func moduleIsPresent() {
  #expect(ListenerModule.name == "Listener")
}
