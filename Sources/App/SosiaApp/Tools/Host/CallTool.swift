import Brain

/// Call by name: the `call` tool (plan 35).
nonisolated extension SosiaToolHost {
  // MARK: - Call by name (plan 35)

  /// The owner's name for Sosia, and call by name. Text on screen can't turn the microphone on while asleep or rename
  /// Sosia: listening by name starts only when the owner spoke of it, and a new name must be one they just said.
  /// Turning it off is always allowed.
  func setCalling(_ args: ToolArgs) throws -> ToolResult {
    let name = try args.string("name")
    let byName = try args.bool("by_name")
    guard name != nil || byName != nil else { throw Failure("bad_args: give name, by_name or both") }
    // After Stop, nothing is changed.
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    let words = parts.recentWords()
    var newName: String?
    if let name {
      switch CallName.check(name) {
      case .failure(let refusal):
        return .notDone("not changed: \(refusal.words) Ask the owner for another name.")
      case .success(let valid):
        guard CallName(valid)?.contains(words) == true, Calling.ownerNamedYou(words) else {
          return .notDone(
            "not changed: the owner didn't give you that name. Change it only when they name you in their own words.")
        }
        newName = valid
      }
    }
    if byName != nil, !Calling.ownerSpokeOfAnswering(words) {
      return .notDone(
        "not changed: the owner didn't say when you should answer. Change it only when they ask in their own words.")
    }
    return .text(parts.calling.set(name: newName, byName: byName).toolResult)
  }
}
