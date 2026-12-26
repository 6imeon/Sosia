import Testing

/// Waits for something that happens in its own time.
func eventually(
  isolation: isolated (any Actor)? = #isolation, _ isSo: () -> Bool, _ here: SourceLocation = #_sourceLocation
) async throws {
  for _ in 0..<400 {
    if isSo() { return }
    try await Task.sleep(for: .milliseconds(5))
  }
  Issue.record("it never came", sourceLocation: here)
}
