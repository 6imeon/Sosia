import AXKit
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// An app that brings itself forward while a task works in it goes back behind the owner's (plan 76).
@Suite(.timeLimit(.minutes(1)))
struct FrontKeeperTests {
  /// A pretend desktop: which app is in front, and how often the owner's was given the front back.
  private nonisolated final class Desk: Sendable {
    let front = Mutex(FrontKeeperTests.owners)
    let given = Mutex(0)
    func show(_ app: AppInfo) { front.withLock { $0 = app } }
  }
  private nonisolated static let owners = AppInfo(pid: 77, bundleID: "com.apple.mail", name: "Mail")
  private nonisolated static let link = AppInfo(pid: 5, bundleID: "com.example.any", name: "Any")

  private func start(
    _ desk: Desk, over app: AppInfo = link, idle: OwnerIdle = OwnerIdle(), taken: Seen = Seen(),
    early: Duration = .milliseconds(500),
    isOver: @escaping @Sendable () -> Bool = { false }
  ) -> Task<Void, Never> {
    let keeper = FrontKeeper(
      front: { desk.front.withLock { $0 } },
      giveBack: { app in
        desk.given.withLock { $0 += 1 }
        desk.show(app)
      }, idle: idle, isOver: isOver, early: early, reach: .seconds(60))
    return Task { await keeper.keep(Self.owners, over: app) { taken.add("taken") } }
  }

  private func isBack(_ desk: Desk) async -> Bool {
    for _ in 0..<200 {
      if desk.front.withLock({ $0.pid }) == Self.owners.pid { return true }
      try? await Task.sleep(for: .milliseconds(10))
    }
    return false
  }

  @Test func theOwnersAppComesBackEachTime() async {
    let (desk, taken) = (Desk(), Seen())
    let watch = start(desk, taken: taken)
    for _ in 0..<2 {
      desk.show(Self.link)
      #expect(await isBack(desk))
    }
    watch.cancel()
    await watch.value
    #expect(taken.all.count == 2 && desk.given.withLock { $0 } == 2)
  }

  /// One that had to start has no number when the step is made: it is known by its bundle id.
  @Test func anAppThatIsJustStartingIsKnown() async {
    let desk = Desk()
    let watch = start(desk, over: AppInfo(pid: 0, bundleID: Self.link.bundleID, name: "Any"))
    desk.show(Self.link)
    #expect(await isBack(desk))
    watch.cancel()
  }

  @Test func theOwnerMayGoToItOrToAnother() async throws {
    let (desk, idle) = (Desk(), OwnerIdle())
    let watch = start(desk, idle: idle, early: .zero)
    desk.show(AppInfo(pid: 9, bundleID: "com.example.other", name: "Other"))
    try await Task.sleep(for: .milliseconds(50))
    #expect(desk.given.withLock { $0 } == 0)
    idle.input(mayReachAnApp: true)
    desk.show(Self.link)
    // It ends by itself; were it to go on, the test must not wait for ever.
    let limit = Task {
      try? await Task.sleep(for: .seconds(10))
      watch.cancel()
    }
    await watch.value
    limit.cancel()
    #expect(desk.given.withLock { $0 } == 0)
  }

  @Test func itEndsWhenStoppedOrAnotherHasTheHands() async {
    let desk = Desk()
    desk.show(Self.link)
    await start(desk, isOver: { true }).value
    #expect(desk.given.withLock { $0 } == 0)
  }

  @Test func plainTypingIsNoSwitch() {
    let idle = OwnerIdle()
    idle.input()
    #expect(!idle.reached(within: .seconds(1)))
    #expect(!InputWatcher.Input(.key).mayReachAnApp && !InputWatcher.Input(.scroll).mayReachAnApp)
    #expect(InputWatcher.Input(.click).mayReachAnApp && InputWatcher.Input(.key, isSwitch: true).mayReachAnApp)
    #expect(InputWatcher.Input(.key, isReturn: true).mayReachAnApp)
  }
}
