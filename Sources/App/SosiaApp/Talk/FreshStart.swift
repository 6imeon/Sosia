/// A brain that is ready to take over from one whose talk got long (plan 100): put in use, or let go.
nonisolated struct FreshStart: Sendable {
  let use: @Sendable () -> Void
  let letGo: @Sendable () -> Void
}
