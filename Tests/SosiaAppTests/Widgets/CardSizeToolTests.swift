import Foundation
import Testing
import WidgetFacts

@testable import SosiaApp

/// "Make it bigger" (plan 115).
@MainActor
@Suite struct CardSizeToolTests {
  private final class Desk {
    var sizes: [Int: CardSize] = [:]
    var saved = CardSize.usual
    var last = 0
    private(set) lazy var host = WidgetHost(
      screen: WidgetHost.Screen(
        start: {
          self.last += 1
          self.sizes[self.last] = self.saved
          return self.last
        }, show: { id, _, _ in self.sizes[id] != nil }, close: { self.sizes[$0] = nil }, open: { _ in },
        resize: { id, change in
          guard let now = self.sizes[id] else { return nil }
          self.sizes[id] = change.size(from: now)
          if case .times(let times) = change.size(from: now) { return times }
          return 2.5
        },
        resizeAll: { change in
          self.saved = change.size(from: self.saved)
          return self.saved
        }), choices: { WidgetChoices() }, save: { _ in }, isStopped: { false }, ring: {})

    func show(_ title: String) { _ = host.put(begin(), WidgetCard(title, blocks: [.words("x")])) }
    private func begin() -> Int {
      last += 1
      sizes[last] = saved
      return last
    }
  }

  @Test func theNewestTheOneNamedOrAll() {
    let desk = Desk()
    #expect(desk.host.resize(.newest, .by(2)) == nil)
    desk.show("Weather in London")
    desk.show("Pasta")
    #expect(desk.host.resize(.newest, .by(1.5)) == "now 1.5 times the usual size")
    #expect(desk.sizes == [1: .usual, 2: .times(1.5)])
    #expect(desk.host.resize(.titled("weather"), .to(.screen(0.6))) == "now 2.5 times the usual size")
    #expect(desk.sizes[1] == .screen(0.6) && desk.host.resize(.titled("Rome"), .by(2)) == nil)
    desk.host.closed(2)
    desk.show("Eggs")
    _ = desk.host.resize(.titled("Eggs"), .by(1.5))
    #expect(desk.host.resize(.all, .by(2)) == "now from 2.5 times the usual size to 3 times the usual size, 2 cards")
    #expect(desk.host.resize(.all, .to(.usual)) == "now the usual size, 2 cards" && desk.saved == .usual)
    #expect(desk.host.resize(.always, .to(.times(1.35)))?.hasSuffix("from now on") == true)
    #expect(desk.saved == .times(1.35))
  }

  @Test func theSettingIsKeptAndAnUnknownOneIsTheUsual() throws {
    var settings = SosiaSettings()
    settings.cardSize = .screen(0.6)
    let read = try JSONDecoder().decode(SosiaSettings.self, from: JSONEncoder().encode(settings))
    #expect(read.cardSize == .screen(0.6))
    let odd = try JSONDecoder().decode(SosiaSettings.self, from: Data(#"{"cardSize":"vast"}"#.utf8))
    #expect(odd.cardSize == .usual)
  }
}
