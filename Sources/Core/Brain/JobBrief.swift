/// What every agent is told of a job handed over to it (plans 87, 88 and 91). How it lists its steps and asks is its own.
enum JobBrief {
  /// What it is told of a project that was there before its conversation.
  static func about(_ origin: ProjectOrigin) -> String {
    switch origin {
    case .new: ""
    case .earlier: before
    case .owners:
      before + "\n- It may be the owner's own, with work of theirs that isn't committed: leave that as it is."
    }
  }

  private static let before = """

    - The project in this folder was begun before this conversation. Read it before you change anything, and keep what works.
    """

  /// For an agent that commits by itself.
  static func commits(_ origin: ProjectOrigin) -> String {
    (origin == .owners
      ? "- Don't commit unless they ask you to, and then only what you changed." : "- Commit as you go.")
      + " Never commit .env or another file that holds a key."
  }

  static let opening = """
    Sosia, an assistant on this Mac, started this for its owner. They aren't watching it. They see one line of \
    your progress on a small card, and can answer a question there.
    """

  static let closing = """
    - Work in this folder only. Don't push, publish, deploy or send anything, and don't install anything outside this folder.
    - If you make a Mac app, leave a built copy in this folder that opens with a double click.
    - End with at most two short plain sentences, under 25 words in all, without Markdown: what works now, and anything \
    that doesn't. The card has buttons to open it.
    """
}

/// Where the project in a job's folder comes from.
public enum ProjectOrigin: Sendable, Equatable {
  /// Sosia made it, for this conversation.
  case new
  /// Sosia made it, for an earlier conversation: this one doesn't know the work in it (plan 89).
  case earlier
  /// Sosia has no note of making it.
  case owners
}
