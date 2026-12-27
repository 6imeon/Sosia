import Foundation

/// The few lines Sosia shows somebody new (plan 96): each once, one a day at most, and none after the first week.
nonisolated struct FirstDays: Codable, Equatable, Sendable {
  /// The owner's switch.
  var isOn = true
  /// The first wake with everything in place. Nil: it is still to come.
  private(set) var began: Date?
  private(set) var shown: Set<String> = []
  private(set) var last: Date?

  static let week: TimeInterval = 7 * 24 * 3600
  /// How long after a wake with nothing said, well before Sosia sleeps by itself.
  static let quiet: Duration = .seconds(9)
  static let hello = "I’m here. Ask what I can do at any time."

  private static let lines: [(id: String, topic: HelpTopic, words: String)] = [
    ("this", .explain, "Point at something and ask “What does this do?”"),
    ("undo", .undo, "If I ever get it wrong, say “Undo that”."),
    ("type", .typing, "Can’t talk? Press ⌃⌥W and type."),
    ("timer", .timer, "Try “Set a timer for ten minutes”."),
    ("app", .codingAgents, "Try “Make me an app that…” and finish it your way."),
    ("ask", .hints, "Lost? Ask “What can you do?”"),
  ]

  var isFirstWake: Bool { isOn && began == nil }

  mutating func begin(_ now: Date = .now) { (began, last) = (now, now) }

  /// The next line, or nil when there is none for now. It counts as shown. `name`: what Sosia answers to, when it answers only to
  /// that.
  mutating func next(_ now: Date = .now, _ help: HelpNow, name: String? = nil, calendar: Calendar = .current) -> String?
  {
    guard isOn, let began, now.timeIntervalSince(began) < Self.week,
      last.map({ !calendar.isDate($0, inSameDayAs: now) }) ?? true,
      let line = Self.lines.first(where: {
        !shown.contains($0.id) && !help.isOff($0.topic) && help.blocked[$0.topic] == nil
      })
    else { return nil }
    shown.insert(line.id)
    last = now
    return name.map { line.words.replacingOccurrences(of: "“", with: "“\($0). ") } ?? line.words
  }
}
