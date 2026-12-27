import Brain
import Foundation

/// The home as the tools use it (plan 82): the line, and what each order does, so that the tests can give their own.
nonisolated struct HomeDesk: Sendable {
  /// The home as it is now.
  var now: @Sendable () -> HomeState
  var status: @Sendable () -> HomeLink.Status
  var call: @Sendable (HomeCall) async throws -> JSONValue
  var ticks: @Sendable () -> AsyncStream<Void>
  var use: @Sendable (HomeAccount?) async -> Void = { _ in }
  /// Tries a lost line again now.
  var nudge: @Sendable () async -> Void = {}

  init(_ link: HomeLink) {
    now = { link.home }
    status = { link.status }
    call = { try await link.call($0) }
    ticks = { link.ticks() }
    use = { await link.use($0) }
    nudge = { await link.nudge() }
  }

  init(
    now: @escaping @Sendable () -> HomeState, status: @escaping @Sendable () -> HomeLink.Status,
    call: @escaping @Sendable (HomeCall) async throws -> JSONValue,
    ticks: @escaping @Sendable () -> AsyncStream<Void> = { AsyncStream { $0.finish() } }
  ) { (self.now, self.status, self.call, self.ticks) = (now, status, call, ticks) }

  static let none = HomeDesk(
    now: { HomeState() }, status: { .off },
    call: { _ in throw HomeLink.Failure.away("Home Assistant isn't connected") })
}
