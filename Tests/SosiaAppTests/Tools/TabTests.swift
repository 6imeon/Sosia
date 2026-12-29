import AXKit
import Brain
import Foundation
import Hands
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// Sosia closes the tabs it opened, and never one of the owner's (plan 109), in a browser that isn't there.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TabTests {
  private nonisolated static let app = AppInfo(pid: 5, bundleID: "com.example.browser", name: "Browser")
  private nonisolated static let notes = AppInfo(pid: 6, bundleID: "com.example.notes", name: "Notes")

  private nonisolated final class Browser: Sendable {
    struct State {
      var tabs = [
        BrowserTab(key: 1, title: "My mail", isShowing: false),
        BrowserTab(key: 2, title: "My bank", isShowing: true, isInFront: true),
      ]
      var newest = 2
      var addresses: [Int: String] = [:]
      var asksFirst: Set<Int> = []
      var isBusy = false
      var front = TabTests.app
    }
    let state = Mutex(State())

    var ways: SosiaToolHost.TabWays {
      var ways = SosiaToolHost.TabWays()
      ways.isBrowser = { $0 == TabTests.app.bundleID }
      ways.tabs = { _ in self.state.withLock { $0.isBusy ? nil : TabsNow($0.tabs, newest: $0.newest) } }
      ways.address = { key, _ in self.state.withLock { $0.addresses[key].flatMap(URL.init) } }
      ways.close = { key, _ in
        self.state.withLock { state in
          guard state.tabs.contains(where: { $0.key == key }) else { return .gone }
          guard !state.asksFirst.contains(key) else { return .stays }
          state.tabs.removeAll { $0.key == key }
          return .closed
        }
      }
      ways.front = { self.state.withLock { $0.front } }
      ways.giveFront = { app in self.state.withLock { $0.front = app } }
      ways.sentOn = .milliseconds(50)
      return ways
    }

    func open(_ title: String, _ address: String? = nil) {
      state.withLock { state in
        state.newest += 1
        for index in state.tabs.indices { (state.tabs[index].isShowing, state.tabs[index].isInFront) = (false, false) }
        state.tabs.append(BrowserTab(key: state.newest, title: title, isShowing: true, isInFront: true))
        state.addresses[state.newest] = address
        state.front = TabTests.app
      }
    }
    func show(_ title: String) {
      state.withLock { state in
        for index in state.tabs.indices {
          let isIt = state.tabs[index].title == title
          (state.tabs[index].isShowing, state.tabs[index].isInFront) = (isIt, isIt)
        }
      }
    }
    var titles: [String] { state.withLock { $0.tabs.map(\.title) } }
    var front: AppInfo { state.withLock { $0.front } }
  }

  private static let own = ["My mail", "My bank"]

  private func rig(_ browser: Browser, idle: OwnerIdle = OwnerIdle(), tabs: OpenedTabs = OpenedTabs(), job: Int? = nil)
    -> HostRig
  {
    HostRig(
      answer: .confirmed, approvals: .standard,
      role: job.map {
        .task(.init(job: $0, app: "Browser", bundleID: Self.app.bundleID, record: OwnerRecord("look it up")))
      } ?? .conductor,
      sharing: .init(lock: HandsLock(), idle: idle, foreground: Foreground()), tabWays: browser.ways, openedTabs: tabs)
  }

  private func open(
    _ title: String, _ rig: HostRig, _ browser: Browser, justLook: Bool = true, at address: String? = nil,
    comesOutAt: String? = nil, meanwhile: @escaping @Sendable () -> Void = {}
  ) async -> ToolResult {
    let address = address ?? "https://\(title.lowercased().replacing(" ", with: "-")).example/a"
    var step = SosiaToolHost.Step(
      tool: "open", action: "url", kind: .open(app: nil, url: address),
      facts: TargetFacts(bundleID: Self.app.bundleID, appName: "Browser"), app: Self.app, because: .user,
      hashParts: [title]
    ) { () throws(HandsError) in
      browser.open(title, comesOutAt ?? address)
      meanwhile()
      return StepResult(via: .launch, changed: nil, elapsed: .zero)
    }
    step.isForLooking = justLook
    let result = await rig.host.perform(step, approved: false)
    await rig.tabs.found(rig.host.task?.job)
    return result
  }

  private func click(_ rig: HostRig, _ label: String = "Next", _ act: @escaping @Sendable () -> Void) async {
    let step = SosiaToolHost.Step(
      tool: "ui_act", action: "press", kind: .element(verb: "press"),
      facts: TargetFacts(bundleID: Self.app.bundleID, appName: "Browser", role: "AXLink", label: label), app: Self.app,
      because: .user, hashParts: [label]
    ) { () throws(HandsError) in
      act()
      return StepResult(via: .ax, changed: true, elapsed: .zero)
    }
    _ = await rig.host.perform(step, approved: false)
    await rig.tabs.found(rig.host.task?.job)
  }

  // MARK: What goes, and what stays

  /// However many pages it looked at, the owner's app is in front again.
  @Test func pagesOnlyLookedAtGoAndTheOwnersAppComesBack() async {
    let browser = Browser()
    browser.state.withLock { $0.front = Self.notes }
    let rig = rig(browser)
    _ = await open("One", rig, browser)
    _ = await open("Two", rig, browser)
    #expect(browser.front == Self.app && browser.titles.count == 4)
    await rig.host.tidyTabs()
    #expect(browser.titles == Self.own)
    #expect(browser.front == Self.notes)
  }

  @Test func aPageToBeSeenStaysInFront() async {
    let browser = Browser()
    browser.state.withLock { $0.front = Self.notes }
    let rig = rig(browser)
    _ = await open("Times", rig, browser)
    _ = await open("The film", rig, browser, justLook: false)
    await rig.host.tidyTabs()
    #expect(browser.titles == Self.own + ["The film"])
    #expect(browser.front == Self.app)
  }

  /// "Find a good one and open it": the last page a link opened stays, unless the model was told that it would go.
  @Test func whatALinkOpensGoesOnlyIfTheModelKnows() async {
    let browser = Browser()
    let rig = rig(browser)
    _ = await open("Search", rig, browser)
    _ = rig.host.newTabsLine()
    await click(rig) { browser.open("A result") }
    #expect(rig.host.newTabsLine()?.hasPrefix("tab2 closes by itself") == true)
    browser.show("Search")
    await click(rig) { browser.open("The one") }
    await rig.host.tidyTabs()
    #expect(browser.titles == Self.own + ["The one"])
    // From the owner's own page, it isn't for looking at all.
    browser.show("My bank")
    await click(rig) { browser.open("From my bank") }
    #expect(rig.host.newTabsLine()?.contains("tab4, which stays open") == true)
    await rig.host.tidyTabs()
    #expect(browser.titles.last == "From my bank")
    #expect(await rig.call("tabs", ["action": "close"]).firstText?.hasPrefix("ok: 2 tabs closed") == true)
    #expect(browser.titles == Self.own)
  }

  @Test func onceTheOwnerUsesItItIsTheirs() async {
    let (browser, idle) = (Browser(), OwnerIdle())
    let rig = rig(browser, idle: idle)
    _ = await open("First", rig, browser)
    _ = await open("Second", rig, browser)
    // Then they go to another app, and to a tab of their own: it is still the one they used.
    idle.use(of: Self.app.pid)
    browser.show("My mail")
    browser.state.withLock { $0.front = Self.notes }
    await rig.host.tidyTabs()
    #expect(browser.titles == Self.own + ["Second"])
    // Nor when everything is to go: only by its name.
    let said = await rig.call("tabs", ["action": "close"]).firstText
    #expect(said?.contains("Nothing closed. Left open") == true && browser.titles.last == "Second")
    #expect(await rig.host.tabsNote() == nil)
    #expect(await rig.call("tabs", ["action": "close", "which": ["tab2"]]).isError == false)
    #expect(browser.titles == Self.own)
  }

  /// They used it after a question; Sosia's next step doesn't make that forgotten.
  @Test func theOwnersUseIsRememberedThroughTheNextStep() async {
    let (browser, idle) = (Browser(), OwnerIdle())
    let rig = rig(browser, idle: idle)
    _ = await open("Form", rig, browser)
    idle.use(of: Self.app.pid)
    try? await Task.sleep(for: .milliseconds(5))
    await click(rig) {}
    await rig.host.tidyTabs()
    #expect(browser.titles.last == "Form")
  }

  @Test func theOwnersHandsInAnotherAppDontKeepIt() async {
    let (browser, idle) = (Browser(), OwnerIdle())
    let rig = rig(browser, idle: idle)
    _ = await open("Times", rig, browser)
    browser.state.withLock { $0.front = Self.notes }
    rig.stop.userInput()
    idle.input()
    idle.use(of: Self.notes.pid)
    await rig.host.tidyTabs()
    #expect(browser.titles == Self.own)
  }

  /// With the browser in front, it waits until the pointer is still.
  @Test func nothingGoesFromUnderAMovingPointer() async {
    let (browser, idle) = (Browser(), OwnerIdle())
    let rig = rig(browser, idle: idle)
    _ = await open("Times", rig, browser)
    idle.input()
    rig.host.replyOver()
    try? await Task.sleep(for: .milliseconds(300))
    #expect(browser.titles.count == 3)
    // A new turn takes over.
    await rig.tabs.stopTidying(nil)
    #expect(browser.titles.count == 3)
    await rig.host.tidyTabs()
    #expect(browser.titles == Self.own)
  }

  @Test func nothingIsClosedAfterStopEvenLater() async {
    let browser = Browser()
    let rig = rig(browser)
    _ = await open("First", rig, browser)
    rig.stop.stop()
    rig.tabs.stopped()
    #expect(await rig.call("tabs", ["action": "close"]).endsBatch)
    rig.stop.resume()
    await rig.host.tidyTabs()
    await rig.host.tidyTabs(asleep: true)
    #expect(browser.titles.count == 3)
    // Until they ask.
    #expect(await rig.call("tabs", ["action": "close"]).isError == false)
    #expect(browser.titles == Self.own)
  }

  /// A step the owner was asked about leaves something worth keeping: the page, and the receipt it opens.
  @Test func afterAQuestionThePageAndTheReceiptStay() async {
    let browser = Browser()
    let rig = rig(browser)
    _ = await open("Shop", rig, browser)
    await click(rig, "Pay now") { browser.open("Receipt") }
    #expect(rig.asked.list.withLock { $0.count } == 1)
    _ = rig.host.newTabsLine()
    await rig.host.tidyTabs()
    #expect(browser.titles == Self.own + ["Shop", "Receipt"])
  }

  @Test func onlyItsOwnCanBeNamed() async {
    let browser = Browser()
    let rig = rig(browser)
    #expect(await rig.call("tabs", ["action": "close"]).firstText?.hasPrefix("None of") == true)
    _ = await open("One", rig, browser)
    #expect(await rig.call("tabs", ["action": "close", "which": ["tab2"]]).isError)
    #expect(await rig.host.tabsNote()?.contains("tab1 “One”") == true)
    #expect(await rig.call("tabs", ["action": "keep", "which": ["tab1"]]).isError == false)
    await rig.host.tidyTabs()
    #expect(browser.titles.last == "One")
    // The owner closed it themselves.
    browser.state.withLock { $0.tabs.removeAll { $0.title == "One" } }
    #expect(await rig.call("tabs", ["action": "close", "which": ["tab1"]]).isError)
    #expect(browser.titles == Self.own)
  }

  @Test func aPageThatAsksFirstIsLeftToTheOwner() async {
    let browser = Browser()
    let rig = rig(browser)
    _ = await open("Form", rig, browser)
    browser.state.withLock { $0.asksFirst = [3] }
    let said = await rig.call("tabs", ["action": "close"])
    #expect(said.isError && said.firstText?.contains("the user's to answer") == true)
    browser.state.withLock { $0.asksFirst = [] }
    // Not tried again by itself.
    await rig.host.tidyTabs()
    #expect(browser.titles.last == "Form")
  }

  // MARK: Tasks

  @Test func aTasksTabsAreItsOwnUntilItIsOver() async {
    let (browser, tabs) = (Browser(), OpenedTabs())
    let (conductor, task) = (rig(browser, tabs: tabs), rig(browser, tabs: tabs, job: 4))
    _ = await open("For the task", task, browser)
    #expect(await conductor.call("tabs", ["action": "close"]).firstText?.hasPrefix("None of") == true)
    // It ended without a word, so nothing goes by itself, but the owner can ask.
    await task.host.end()
    await conductor.host.tidyTabs()
    #expect(browser.titles.count == 3)
    #expect(await conductor.call("tabs", ["action": "close"]).isError == false)
    #expect(browser.titles == Self.own)
  }

  // MARK: Which tab is new

  /// A site may send it on to another address.
  @Test func aPageThatWasSentOnIsStillSosias() async {
    let browser = Browser()
    let rig = rig(browser)
    _ = await open("Times", rig, browser, at: "https://a.example/x", comesOutAt: "https://b.example/")
    await rig.host.tidyTabs()
    #expect(browser.titles == Self.own)
  }

  /// The owner opened one at the same moment: only the very page that was opened is Sosia's.
  @Test func theOwnersNewTabIsntTaken() async {
    let (browser, idle) = (Browser(), OwnerIdle())
    let rig = rig(browser, idle: idle)
    _ = await open("Times", rig, browser, at: "https://a.example/x") {
      browser.open("The owner's", "https://a.example/y")
      idle.use(of: Self.app.pid)
    }
    #expect(rig.tabs.of(nil).isEmpty)
    // Nor by a click, which has no address to go by.
    idle.use(of: Self.app.pid)
    await click(rig) { browser.open("Another") }
    #expect(rig.tabs.of(nil).isEmpty)
    await rig.host.tidyTabs()
    #expect(browser.titles.count == 5)
  }

  /// A browser too busy to be read: nothing is taken for new.
  @Test func nothingIsTakenFromABrowserThatDoesntAnswer() async {
    let browser = Browser()
    let rig = rig(browser)
    browser.state.withLock { $0.isBusy = true }
    _ = await open("Times", rig, browser) { browser.state.withLock { $0.isBusy = false } }
    #expect(rig.tabs.of(nil).isEmpty)
    // One seen before that was only missing from a reading isn't new either.
    let mail = browser.state.withLock { $0.tabs.removeFirst() }
    await click(rig) { browser.state.withLock { $0.tabs.append(mail) } }
    #expect(rig.tabs.of(nil).isEmpty)
  }

  /// Safari shows no tabs for one page, so with the second both are new; and with the second gone, none is.
  @Test func safarisOnePageIsNeverTaken() async {
    let browser = Browser()
    let rig = rig(browser)
    browser.state.withLock { $0.tabs = [] }
    _ = await open("Times", rig, browser) {
      browser.state.withLock { state in
        state.newest += 1
        state.tabs.append(BrowserTab(key: state.newest, title: "The owner's page", isShowing: false))
      }
    }
    // Two looks alike are needed when the owner's may be among them.
    #expect(rig.tabs.of(nil).allSatisfy { $0.title == "Times" })
    await click(rig) { browser.state.withLock { $0.tabs = [] } }
    #expect(rig.tabs.of(nil).allSatisfy { $0.title == "Times" })
    await rig.host.tidyTabs()
    #expect(rig.tabs.of(nil).isEmpty)
  }

  @Test func thePageIsKnownByItsAddress() throws {
    func isPage(_ address: String, _ opened: String, exactly: Bool) throws -> Bool {
      SosiaToolHost.isPage(try #require(URL(string: address)), try #require(URL(string: opened)), exactly: exactly)
    }
    #expect(try isPage("https://www.a.example/x/", "http://a.example/x", exactly: true))
    #expect(try !isPage("https://a.example/y", "https://a.example/x", exactly: true))
    #expect(try !isPage("https://a.example/x?q=1", "https://a.example/x?q=2", exactly: true))
    #expect(try isPage("https://a.example/y", "https://a.example/x", exactly: false))
    #expect(try !isPage("https://b.example/x", "https://a.example/x", exactly: false))
  }
}
