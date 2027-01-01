import Brain

/// The tools of a session that has web search and nothing else (plans 60 and 119): none.
nonisolated struct NoTools: ToolHost {
  let tools: [ToolSpec] = []
  func call(_ call: ToolCall) async -> ToolResult { .error("Sosia has no tools here") }
}
