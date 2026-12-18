extension Duration {
  /// The duration in whole milliseconds, rounded down: for tool results and the action log.
  public var wholeMilliseconds: Int {
    Int(components.seconds) * 1000 + Int(components.attoseconds / 1_000_000_000_000_000)
  }
}
