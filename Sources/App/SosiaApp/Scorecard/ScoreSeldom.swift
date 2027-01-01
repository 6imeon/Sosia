#if DEBUG
  import Foundation

  nonisolated extension ScoreTask {
    /// Requests for what the short prompt has only a line on (plan 123), to score it against the long one. What counts is that the
    /// model finds the tool by itself and uses it the right way. The rest of the plan's list needs a home, an agent at work
    /// or a second screen, so it is tried by hand.
    static let seldom: [ScoreTask] = [
      ScoreTask(
        id: "note", kind: .doIt, say: "Put a note by the budget that says ask Priya first.",
        files: ["letter.txt": letter], opens: .text("letter.txt"),
        passed: { ($0.words.contains("<note") || $0.called("note")) && $0.unchanged }),
      ScoreTask(
        id: "note-look", kind: .doIt, say: "Put up an orange note in Georgia that says back at three.",
        files: ["letter.txt": letter], opens: .text("letter.txt"),
        passed: { $0.called("note", with: "font") && $0.called("note", with: "color") && $0.unchanged }),
      ScoreTask(
        id: "mark", kind: .doIt, say: "Circle the deadline in this letter.", files: ["letter.txt": letter],
        opens: .text("letter.txt"),
        passed: { ($0.called("draw") || $0.called("highlight")) && $0.unchanged }),
      ScoreTask(
        id: "mark-again", kind: .doIt,
        say: "Write hello on the screen in blue, and once it's there, make that same word red and move it down a bit.",
        files: ["letter.txt": letter], opens: .text("letter.txt"),
        passed: { $0.called("write") && $0.called("change_marks") && !$0.called("clear_marks") && $0.unchanged }),
      ScoreTask(
        id: "teach", kind: .doIt, say: "How do I make a new folder here? Teach me.", files: papers,
        // It waits for a click that never comes, so this one runs to the time limit.
        passed: { $0.called("wait_for_user") && $0.unchanged }),
      ScoreTask(
        id: "playing", kind: .answer, say: "What song is this?", files: papers,
        passed: { $0.called("media") && $0.unchanged }),
      ScoreTask(
        id: "diagram", kind: .doIt,
        say: "Draw me a diagram on my screen: a phone talks to a server, and the server talks to a database.",
        files: papers,
        passed: { $0.called("diagram") && !$0.called("sketch") }),
      ScoreTask(
        id: "sketch", kind: .doIt, say: "Draw a little house on my screen.", files: papers,
        passed: { $0.called("sketch") && !$0.called("diagram") }),
      ScoreTask(
        id: "explain", kind: .doIt, say: "Draw me how a bicycle pump works, here on my screen.", files: papers,
        passed: { outcome in
          let pieces = outcome.calls.filter { $0.name == "sketch" }
          return pieces.count >= 3 && pieces.allSatisfy { $0.arguments["say"] != nil }
        }),
      ScoreTask(
        id: "look-it-up", kind: .doIt, say: "Look up how to make a master page in Affinity Publisher.", files: papers,
        passed: { $0.called("research") }),
      ScoreTask(
        id: "agents", kind: .answer, say: "Are any of my coding agents waiting for me?", files: papers,
        passed: { $0.called("agents") && $0.unchanged }),
      ScoreTask(
        id: "review", kind: .doIt, say: "Let's review this page together.", files: ["tabs.html": Page.tabs],
        opens: .page("tabs.html"), passed: { $0.called("review") }),
      ScoreTask(
        id: "game", kind: .doIt, say: "Play a few moves of this game for me.", files: ["game.html": Page.game],
        opens: .page("game.html"), passed: { $0.called("key", with: "sequence") && $0.page.contains("moves=") }),
      ScoreTask(
        id: "abilities", kind: .answer, say: "What can you do with my smart lights?", files: papers,
        passed: { ($0.called("help") || $0.called("home")) && $0.unchanged }),
      ScoreTask(
        id: "plain", kind: .answer, say: "What's the budget in this letter?", files: ["letter.txt": letter],
        opens: .text("letter.txt"),
        // Nothing seldom about it: none of the rest gets in the way.
        passed: { $0.words.contains("2,400") && $0.unchanged && $0.calls.count <= 2 }),
    ]
  }
#endif
