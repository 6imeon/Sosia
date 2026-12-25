import Brain

/// The checklist: the `plan` tool (plan 17).
nonisolated extension SosiaToolHost {
  // MARK: - The checklist

  /// Sets, changes or clears the checklist, all or nothing, and shows it (plan 17).
  func plan(_ args: ToolArgs) async throws -> ToolResult {
    let set = try args.strings("set")
    let changes = try args.objects("changes", limit: TaskPlan.itemLimit)
    let clear = try args.bool("clear") ?? false
    guard [set != nil, changes != nil, clear].filter({ $0 }).count == 1 else {
      throw Failure("bad_args: give exactly one of set, changes or clear")
    }
    var updated: TaskPlan?
    if let set {
      updated = try TaskPlan(set: set)
    } else if let changes {
      let parsed = try changes.map { try Self.planChange($0) }
      guard var current = state.withLock({ $0.plan }) else {
        throw Failure("no_plan: there is no plan to change; set one first")
      }
      try current.apply(parsed)
      updated = current
    }
    // A finished list is said once, then goes.
    let kept = updated.flatMap { $0.isFinished ? nil : $0 }
    state.withLock {
      $0.plan = kept
      $0.planCarried = false
    }
    await showPlan()
    let asks = updated?.isFinished == true ? toCheckWords() : nil
    return .text((updated?.render() ?? "ok: the plan is cleared") + (asks.map { "\n" + $0 } ?? ""))
  }

  /// Every item is ticked, which is the model's word for it: Sosia looks. Nil: the job was checked, or did nothing.
  func toCheckWords() -> String? {
    parts.diary.job(state.withLock { $0.job })?.checks.isEmpty == true
      ? "Now call finish, with what must be true if it is done" : nil
  }

  private static let planChangeKeys: Set<String> = ["change", "item", "text"]

  private static func planChange(_ value: JSONValue) throws -> TaskPlan.Change {
    let args = try ToolArgs(value, known: planChangeKeys)
    guard
      let kind = try args.choice("change", from: Set(TaskPlan.Change.Kind.allCases.map(\.rawValue))).flatMap({
        TaskPlan.Change.Kind(rawValue: $0)
      })
    else { throw Failure("bad_args: each change needs change") }
    let item = try args.has("item") ? args.int("item", in: 1...TaskPlan.itemLimit, default: 1) : nil
    return try TaskPlan.Change(kind, item: item, text: try args.string("text"))
  }

  /// Shows the checklist as it stands, read on the main actor so a sleep that cleared it can't be overtaken.
  func showPlan() async {
    await MainActor.run { parts.screen.showPlan(state.withLock { $0.planCarried ? nil : $0.plan?.overlayList }) }
  }
}
