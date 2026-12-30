import AXKit
import Brain
import Eyes
import Foundation
import Hands
import Synchronization
import Testing

@testable import SosiaApp

/// Slides and more than one product in one presentation (plan 112).
@MainActor @Suite struct SeveralProductsTests {
  nonisolated static let chrome = AppInfo(pid: 5, bundleID: "com.google.Chrome", name: "Google Chrome")
  nonisolated static let rowan = ShowStage.Place(app: "Google Chrome", sites: ["localhost:4180"], name: "Rowan")
  nonisolated static let tally = ShowStage.Place(
    app: "Google Chrome", sites: ["localhost:4181"], name: "Tally", home: "http://localhost:4181/runs")
  nonisolated static let stage = ShowStage(places: [rowan, tally])

  nonisolated static func go(_ to: String, then: String? = nil) -> ShowStep {
    ShowStep(fields: ["do": "go", "to": to].merging(then.map { ["then": $0] } ?? [:]) { $1 })
  }

  static var show: Show {
    Show(
      title: "Rowan and Tally", stage: stage, deck: "/tmp/deck.pdf",
      scenes: [
        .init(title: "Why", beats: [.init(say: "a", slide: 1)]),
        .init(title: "Rota", start: [go("Rowan")], beats: [.init(say: "b", steps: [ShowRunTests.press("Send hours")])]),
        // It needs what the one before did.
        .init(title: "Wages", beats: [.init(say: "c", steps: [go("Tally", then: "Harbour Street")])]),
        .init(title: "Costs", start: [go("Rowan"), ShowRunTests.press("Costs")], beats: [.init(say: "d")]),
      ])
  }

  @Test func placesAreKnownByNameAndByPage() throws {
    let index = { (address: String) in
      Self.stage.index(of: Self.chrome, isBrowser: true, address: address)
    }
    #expect(index("http://localhost:4180/rota") == 0 && index("http://localhost:4181/runs/3") == 1)
    #expect(index("https://mail.example.com") == nil)
    #expect(Self.stage.index(named: "tally") == 1 && Self.stage.index(named: "Slack") == nil)
    #expect(Self.rowan.homePage?.absoluteString == "http://localhost:4180")
    #expect(
      ShowStage.Place(app: "Safari", sites: ["app.tide.com/demo"]).homePage?.absoluteString
        == "https://app.tide.com/demo")
    // Two on one host: the one whose path says more.
    let both = ShowStage(places: [
      .init(app: "Safari", sites: ["x.com"], name: "A"), .init(app: "Safari", sites: ["x.com/b"], name: "B"),
    ])
    #expect(both.index(of: try #require(URL(string: "https://x.com/b/1")), in: nil) == 1)
    #expect(both.index(of: try #require(URL(string: "https://x.com/bc")), in: nil) == 0)
    #expect(Self.stage.words[1] == "Tally (Google Chrome: localhost:4181)")
    var wrong = Self.stage
    wrong.places[1].name = "Rowan"
    #expect(wrong.trouble?.contains("its own name") == true)
    wrong = Self.stage
    wrong.places[1].home = "https://bank.com"
    #expect(wrong.trouble?.contains("isn't on one of its sites") == true)
  }

  @Test func aScriptThatLosesItsWayIsTurnedDown() {
    var show = Self.show
    #expect(show.trouble == nil, "\(show.trouble ?? "")")
    #expect(show.gone == [0, 1])
    show.scenes[3].start = [ShowRunTests.press("Costs")]
    #expect(show.trouble?.contains("start begins with go") == true)
    show.scenes[3].start = [Self.go("Slack")]
    #expect(show.trouble?.contains("“Slack” isn't one of the places: Rowan, Tally") == true)
    show.scenes[3].start = [ShowStep(fields: ["do": "go"])]
    #expect(show.trouble?.contains("go needs to") == true)
  }

  /// "Rehearse from here" on what needs the other product: all that led to it is done first.
  @Test func fromTheMiddleItGoesThroughWhatItNeeds() {
    let way = { (scene: Int) in ShowRun.way(to: scene, in: Self.show, isOpen: false).map(\.words) }
    #expect(way(2) == ["Go to Rowan", "Press “Send hours”"])
    #expect(way(3) == ["Go to Rowan", "Press “Costs”"])
  }

  /// A browser with tabs, and the pages in them.
  nonisolated final class Browser: Sendable {
    struct Page { var key: Int, address: String, words: [String], next: [String] = [] }
    struct State {
      var pages = [Page(key: 1, address: "https://bank.com", words: ["My money"])]
      var front = 1
      var opened: [String] = []
      var loads = 0
    }
    let state = Mutex(State())
    var address: String { state.withLock { state in state.pages.first { $0.key == state.front }?.address ?? "" } }
    var words: [String] { state.withLock { state in state.pages.first { $0.key == state.front }?.words ?? [] } }

    var ways: SosiaToolHost.TabWays {
      var ways = SosiaToolHost.TabWays()
      ways.isBrowser = { _ in true }
      ways.tabs = { _ in
        self.state.withLock { state in
          TabsNow(
            state.pages.map {
              BrowserTab(key: $0.key, title: "", isShowing: $0.key == state.front, isInFront: $0.key == state.front)
            }, newest: state.pages.map(\.key).max() ?? 0)
        }
      }
      ways.show = { key, _ in
        self.state.withLock { state in
          guard state.pages.contains(where: { $0.key == key }) else { return false }
          state.front = key
          return true
        }
      }
      ways.reload = { _ in
        self.state.withLock { state in
          state.loads += 1
          guard let at = state.pages.firstIndex(where: { $0.key == state.front }) else { return false }
          state.pages[at].words += state.pages[at].next
          return true
        }
      }
      ways.stale = .milliseconds(60)
      return ways
    }

    func open(_ address: String, words: [String] = ["Home"], next: [String] = []) {
      state.withLock { state in
        let key = (state.pages.map(\.key).max() ?? 0) + 1
        state.pages.append(Page(key: key, address: address, words: words, next: next))
        (state.front, state.opened) = (key, state.opened + [address])
      }
    }
  }

  static func rig(_ browser: Browser) -> (host: SosiaToolHost, desk: ShowDesk) {
    let desk = ShowDesk(book: ShowBook(home: ShowBookTests.home())) { _ in
      ShowDesk.Window(title: "", address: browser.address, area: CGRect(x: 0, y: 100, width: 1_000, height: 700))
    }
    desk.set(ShowDesk.Now(id: "x", show: Show(title: "x", stage: stage, scenes: []), mode: .show))
    let host = HostRig(
      answer: .confirmed, present: desk, frontWindow: { chrome }, tabWays: browser.ways,
      peek: { app in
        let words = browser.words
        return UISnapshot(
          app: app ?? chrome,
          display: DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900)), scope: .window,
          nodes: words.enumerated().map {
            UINode(id: ElementID($0.offset + 1), axRole: "AXStaticText", value: $0.element)
          }, seen: words.count)
      }
    ).host
    return (host, desk)
  }

  /// It opened the product anew each time it came back, and what had been done there was gone.
  @Test func itComesBackToEachAsItWasLeft() async throws {
    let browser = Browser()
    let (host, _) = Self.rig(browser)
    let open = { (step: ShowStep) async -> ShowRun.Went in
      browser.open(step.fields["url"] ?? "")
      return .done
    }
    #expect(try await host.goTo(Self.go("Rowan"), open: open) == .done)
    #expect(try await host.goTo(Self.go("Tally"), open: open) == .done)
    #expect(browser.address == "http://localhost:4181/runs")
    #expect(try await host.goTo(Self.go("Rowan"), open: open) == .done && browser.address == "http://localhost:4180")
    #expect(
      try await host.goTo(Self.go("Tally"), open: open) == .done && browser.address == "http://localhost:4181/runs")
    #expect(browser.state.withLock { $0.opened.count } == 2)
    // A link in one opened a page of the other in a tab of its own: that is where it is from now on.
    #expect(try await host.goTo(Self.go("Rowan"), open: open) == .done)
    browser.open("http://localhost:4181/runs/7")
    #expect(try await host.goTo(Self.go("Rowan"), open: open) == .done && browser.address == "http://localhost:4180")
    #expect(
      try await host.goTo(Self.go("Tally"), open: open) == .done && browser.address == "http://localhost:4181/runs/7")
    // The owner closed it: it is opened again. Their own tab was never shown.
    browser.state.withLock { state in
      state.pages.removeAll { $0.address.hasSuffix("4180") }
    }
    #expect(try await host.goTo(Self.go("Rowan"), open: open) == .done && browser.address == "http://localhost:4180")
    #expect(browser.state.withLock { $0.pages.first?.address } == "https://bank.com")
  }

  /// A run began in the page the last one had left, with everything already done in it.
  @Test func aNewRunNeverBeginsInAUsedPage() async throws {
    let browser = Browser()
    let (host, desk) = Self.rig(browser)
    let open = { (step: ShowStep) async -> ShowRun.Went in
      browser.open(step.fields["url"] ?? "")
      return .done
    }
    #expect(try await host.goTo(Self.go("Rowan"), open: open) == .done)
    #expect(try await host.goTo(Self.go("Rowan"), open: open) == .done)
    #expect(browser.state.withLock { $0.opened.count } == 1)
    desk.startAfresh()
    #expect(try await host.goTo(Self.go("Rowan"), open: open) == .done)
    #expect(browser.state.withLock { $0.opened.count } == 2 && desk.tab(0)?.key == 3)
  }

  /// A page that is behind is slowed down or put to sleep, and doesn't know what was done in the other.
  @Test func aPageThatIsBehindIsLoadedAgain() async throws {
    let browser = Browser()
    let (host, _) = Self.rig(browser)
    let open = { (step: ShowStep) async -> ShowRun.Went in
      browser.open(step.fields["url"] ?? "", words: ["No hours yet"], next: ["Harbour Street, ready"])
      return .done
    }
    #expect(try await host.goTo(Self.go("Tally", then: "Harbour Street"), open: open) == .done)
    #expect(browser.state.withLock { $0.loads } == 1)
    let went = try await host.goTo(Self.go("Tally", then: "Market Row"), open: open)
    #expect(went == .trouble("“Market Row” didn't appear") && browser.state.withLock { $0.loads } == 3)
  }

  @Test func whatItGoesToIsHeldToThePlaces() async throws {
    let browser = Browser()
    let (host, desk) = Self.rig(browser)
    let open = { (_: ShowStep) async -> ShowRun.Went in .trouble("opened") }
    #expect(try await host.goTo(Self.go("Bank"), open: open) == .trouble("that isn't in this presentation"))
    desk.opened(0)
    // The tab it had went somewhere else: it isn't shown to the room as if it were the product.
    desk.keep(.init(app: Self.chrome, key: 1), 0)
    #expect(try await host.goTo(Self.go("Rowan"), open: open) == .trouble("opened") && desk.tab(0) == nil)
  }

  @Test func theNextRunFindsNothingOfTheLast() {
    let desk = PresentToolTests.desk()
    desk.keep(.init(app: Self.chrome, key: 2), 0)
    #expect(desk.tab(0) == nil)
    desk.opened(0)
    desk.opened(1)
    desk.keep(.init(app: Self.chrome, key: 3), 0)
    desk.keep(.init(app: Self.chrome, key: 3), 1)
    #expect(desk.tab(0) == nil && desk.tab(1)?.key == 3)
    desk.startAfresh()
    #expect(desk.tab(1) == nil && !desk.isOpen(0))
    desk.opened(0)
    desk.keep(.init(app: Self.chrome, key: 4), 0)
    #expect(desk.takeOld().map(\.key) == [3] && desk.takeOld().isEmpty)
  }

  /// It left as soon as the last line was said (the owner's try). Now only somebody's word or a click takes it away.
  @Test func theEndIsTheOwners() async {
    let ended = Mutex(0)
    let asked = Mutex<[String]>([])
    let desk = PresentToolTests.desk()
    let rig = HostRig(
      answer: .confirmed, present: desk,
      showWays: ShowWays(
        end: { ended.withLock { $0 += 1 } }, wrapUp: { true },
        show: { place, slide in
          asked.withLock { $0.append(place ?? "slide \(slide ?? 0)") }
          return nil
        }))
    var show = Self.show
    show.close = "We'd like your yes."
    desk.set(ShowDesk.Now(id: "x", show: show, mode: .rehearsal, isRunning: false))
    #expect(await rig.call("present", ["action": "wrap_up"]).firstText?.contains("not_over") == true)
    #expect(await rig.call("present", ["action": "show", "place": "Tally"]).firstText?.hasPrefix("ok") == true)
    #expect(await rig.call("present", ["action": "show", "slide": 2]).firstText?.hasPrefix("ok") == true)
    #expect(await rig.call("present", ["action": "show"]).isError)
    #expect(asked.withLock { $0 } == ["Tally", "slide 2"])
    desk.change { $0.isOver = true }
    #expect(ShowDesk.line(desk.now!).contains("present wrap_up"))
    #expect(ShowDesk.line(desk.now!).contains("another of the places (place), or a slide of the deck again (slide)"))
    #expect(await rig.call("present", ["action": "wrap_up"]).firstText?.contains("closing words") == true)
    #expect(ended.withLock { $0 } == 0)
    desk.change { $0.isClosed = true }
    #expect(!ShowDesk.line(desk.now!).contains("present wrap_up"))
    _ = await rig.call("present", ["action": "end"])
    #expect(ended.withLock { $0 } == 1)
  }

  @Test func changingOverTooOftenIsSaid() {
    var show = Self.show
    #expect(!ShowAdvice.of(show).contains { $0.words.contains("changes between") })
    show.scenes += (0..<3).map {
      .init(title: "\($0)", start: [Self.go($0 % 2 == 0 ? "Tally" : "Rowan")], beats: [.init(say: "x\($0) y")])
    }
    #expect(ShowAdvice.of(show).contains { $0.words.contains("changes between products 5 times") })
  }

  /// A script on this Mac, looked over: SOSIA_SHOW=its folder.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_SHOW"] != nil))
  func aScriptOnThisMacCanBeShown() throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_SHOW"]))
    let show = try JSONDecoder().decode(Show.self, from: Data(contentsOf: folder.appending(path: "show.json")))
    #expect(show.trouble == nil, "\(show.trouble ?? "")")
    #expect(ShowAdvice.of(show).map(\.words) == [])
    print(Show.time(show.seconds), show.gone, show.invites)
  }
}
