/// How Sosia is now, for the handbook (plan 95): read as the question comes. No keys, addresses or names of the owner's
/// things are ever in it.
nonisolated struct HelpNow: Sendable {
  var version = ""
  /// How each thing is that can be one way or another, such as "off".
  var states: [HelpTopic: String] = [:]
  /// What stops Sosia from working as it should, such as a permission.
  var problems: [String] = []
  /// The permissions are given, and hearing and the voice are here.
  var isReady = true
  /// What can't be done now, and what is missing for it, such as a permission.
  var blocked: [HelpTopic: String] = [:]
}

nonisolated extension HelpNow {
  /// Off, or not connected.
  func isOff(_ topic: HelpTopic) -> Bool { states[topic]?.hasPrefix("off") == true }

  /// The entries that fit some words, for the model.
  func told(for words: String) -> String {
    let found = Handbook.find(words)
    guard !found.isEmpty else {
      return
        "Nothing in the handbook fits. Try once in other words. Still nothing: tell the user you don't know, and don't guess."
        + "\n" + groups
    }
    return (found.map(told) + [Self.ending]).joined(separator: "\n\n")
  }

  /// What there is, by group: for "what can you do?".
  var overview: String {
    [
      "Sosia \(version), a beta.",
      problems.isEmpty ? nil : "To put right: " + problems.joined(separator: "; ") + ".",
      groups,
      "Asked what you can do, say it in two or three short sentences, with things to say that work now, and offer more. Don't read "
        + "the list out.",
    ].compactMap(\.self).joined(separator: "\n")
  }

  private var groups: String {
    HelpGroup.allCases.map { group in
      group.rawValue + ": "
        + Handbook.entries.filter { $0.group == group }.map { entry in
          return "\(entry.title) [\(entry.topic.rawValue)]" + (isOff(entry.topic) ? " (off)" : "")
        }.joined(separator: "; ")
    }.joined(separator: "\n")
  }

  private func told(_ entry: HelpEntry) -> String {
    [
      "\(entry.title) [\(entry.topic.rawValue)]: \(entry.what)",
      entry.say.isEmpty ? nil : "Say: " + entry.say.map { "\"\($0)\"" }.joined(separator: " or "),
      entry.place.map { "Where: \($0.words)" },
      entry.rows.isEmpty ? nil : "Rows there too: " + entry.rows.joined(separator: ", "),
      states[entry.topic].map { "Now: \($0)" },
      entry.limits.map { "Good to know: \($0)" },
    ].compactMap(\.self).joined(separator: "\n")
  }

  static let ending =
    "Answer in a sentence or two, by the names given here. To take them there, call help with show and the name in brackets, "
    + "and row for one of its rows: it opens the place, in Settings with a ring of light round the row. Only they can click it. If none of these is what they asked, say you don't know."
}
