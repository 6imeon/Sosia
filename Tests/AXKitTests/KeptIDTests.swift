import ApplicationServices
import Testing

@testable import AXKit

/// A control keeps its id from look to look (plan 100). An app's element stands for a control: two for the same pid are equal.
@Suite struct KeptIDTests {
  private static let app = AppInfo(pid: 1, bundleID: "com.apple.mail", name: "Mail")

  private func look(_ service: AXService, _ controls: [(pid: pid_t, label: String)]) async -> [Int] {
    await service.run { service in
      service.keep(
        controls.map {
          (AXUIElementCreateApplication($0.pid), UINode(id: ElementID(0), axRole: "AXButton", label: $0.label))
        }, app: Self.app
      ).map(\.id.index)
    }
  }

  @Test func aControlStillThereKeepsItsID() async {
    let service = AXService()
    #expect(await look(service, [(11, "Send"), (12, "Delete")]) == [1, 2])
    // One came before them, one went, and one stayed.
    #expect(await look(service, [(13, "Reply"), (12, "Delete")]) == [3, 2])
    // The one that went is still known from the look before last.
    #expect(await look(service, [(11, "Send"), (12, "Delete")]) == [1, 2])
  }

  @Test func aReusedRowIsAnotherControl() async {
    let service = AXService()
    #expect(await look(service, [(11, "Ann")]) == [1])
    #expect(await look(service, [(11, "Bob")]) == [2])
    #expect(await service.run { $0.node(ElementID(1))?.label } == "Ann")
  }

  @Test func whatIsNotSeenForTwoLooksIsForgotten() async {
    let service = AXService()
    _ = await look(service, [(11, "Send"), (12, "Delete")])
    for _ in 0..<2 { _ = await look(service, [(12, "Delete")]) }
    #expect(await service.run { ($0.node(ElementID(1)) == nil, $0.node(ElementID(2)) != nil) } == (true, true))
    #expect(await look(service, [(11, "Send")]) == [3])
  }

  /// A walk taken again gives its new ids back, and leaves the look before it whole.
  @Test func aLookThrownAwayTakesOnlyItsOwn() async {
    let service = AXService()
    _ = await look(service, [(11, "Send")])
    _ = await look(service, [(11, "Send"), (12, "Delete")])
    await service.run { $0.discardLatest() }
    #expect(await service.run { ($0.node(ElementID(1)) != nil, $0.node(ElementID(2)) == nil) } == (true, true))
  }
}
