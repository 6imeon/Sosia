import Foundation
import Testing

@testable import SosiaApp
@testable import WidgetFacts

/// Timers run by the clock, whatever happens to their card (plan 59).
@Suite struct TimersTests {
  private final class Desk {
    var cards: [Int: WidgetCard] = [:]
    var last = 0
    var rung = 0
    private(set) lazy var timers: Timers = Timers(
      show: { id, card in
        if let id, self.cards[id] == nil { return nil }
        let id = id ?? self.next()
        self.cards[id] = card
        return id
      },
      close: { id in
        self.cards[id] = nil
        self.timers.lost(id)
      }, ring: { self.rung += 1 })

    func next() -> Int {
      last += 1
      return last
    }

    func until(_ what: String, _ done: () -> Bool) async {
      for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
      #expect(done(), "\(what)")
    }
  }

  @Test func oneRingsOnceAndItsCardSaysSo() async {
    let desk = Desk()
    #expect(desk.timers.start("Pasta", 0.1, in: nil).stay == .own)
    await desk.until("the ring") { desk.rung == 1 }
    #expect(desk.cards[1]?.buttons.first?.title == "Done")
    desk.timers.clicked(.stop, widget: 1)
    #expect(desk.cards.isEmpty && desk.timers.change(.stop, named: nil) == nil)
  }

  /// A screen unplugged takes the card, not the pasta.
  @Test func oneWhoseCardWasLostRingsOnANewOne() async {
    let desk = Desk()
    _ = desk.timers.start("Pasta", 0.1, in: nil)
    desk.cards[1] = nil
    desk.timers.lost(1)
    await desk.until("the ring") { desk.rung == 1 }
    #expect(desk.cards.keys.sorted() == [2] && desk.cards[2]?.title == "Pasta")
  }

  @Test func aPausedOneWaitsAndAStoppedOneNeverRings() async {
    let desk = Desk()
    _ = desk.timers.start("Pasta", 0.1, in: nil)
    _ = desk.timers.start("Eggs", 0.1, in: nil)
    desk.timers.clicked(.pause, widget: 1)
    _ = desk.timers.change(.stop, named: "egg")
    try? await Task.sleep(for: .milliseconds(200))
    #expect(desk.rung == 0 && desk.cards.keys.sorted() == [1])
    desk.timers.clicked(.carryOn, widget: 1)
    await desk.until("the ring") { desk.rung == 1 }
  }

  @Test func withNoNameTheOneRingingIsMeant() async {
    let desk = Desk()
    _ = desk.timers.start("Pasta", 0.05, in: nil)
    _ = desk.timers.start("Eggs", 600, in: nil)
    await desk.until("the ring") { desk.rung == 1 }
    #expect(desk.timers.change(.stop, named: nil)?.title == "Pasta" && desk.timers.names == ["Eggs"])
  }

  /// Its place was taken away before it started.
  @Test func oneWhosePlaceHasGoneGetsAnother() {
    let desk = Desk()
    _ = desk.timers.start("Pasta", 600, in: 9)
    #expect(desk.cards.count == 1 && desk.timers.unseen.isEmpty)
  }

  @Test func theModelChangesTheOneItNames() {
    let desk = Desk()
    _ = desk.timers.start("Pasta", 600, in: nil)
    _ = desk.timers.start("Eggs", 60, in: nil)
    #expect(desk.timers.change(.add(300), named: "pasta")?.spoken == "Pasta is set for 15 minutes.")
    #expect(desk.timers.change(.pause, named: nil)?.title == "Eggs")
    #expect(desk.timers.change(.pause, named: "rice") == nil)
    #expect(desk.timers.change(.pause, named: "pasta timer")?.title == "Pasta")
  }
}
