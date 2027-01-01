/// What Sosia says when ChatGPT can't go on. Short, because it is spoken.
enum CodexWords {
  static let missing =
    "I can't reach ChatGPT. Codex isn't installed on this Mac. Open Settings, choose Model, and press Install."
  static let signedOut = "Codex isn't signed in to ChatGPT. Open Settings, choose Model, and sign in there."
  static let tooOld =
    "Codex needs an update before I can use it. Open Settings, choose Model, and press Update."
  static let crashed = "ChatGPT stopped unexpectedly. Please say that again and I'll start it afresh."
  static let refusedToStart =
    "Codex wouldn't start a conversation. There may be a mistake in its own settings. Open Codex to check."
  static let notStarting = "ChatGPT didn't start in time. Please try again."
  static let ownTool = "ChatGPT tried to use a tool of its own, so I stopped it."
  static let tooMuch = "This conversation got too long for ChatGPT, so I'll start it afresh. Please say that again."
  static let tooLong = "ChatGPT took too many steps, so I stopped it."

  static let noSuchModel = "Your ChatGPT plan doesn't have that model. Choose another in Settings."

  /// Why a turn failed, from Codex's code for it. Never its message, which can quote the request.
  static func failure(_ code: String?, usage: PlanUsage?) -> String {
    switch code {
    case "usageLimitExceeded", "sessionBudgetExceeded": LimitWords.usedUp(CodexCli.maker, usage)
    case "unauthorized": signedOut
    case "serverOverloaded": "ChatGPT is overloaded. Please try again in a moment."
    case "modelNotFound": noSuchModel
    case "contextWindowExceeded": tooMuch
    case _ where usage?.status == .rejected: LimitWords.usedUp(CodexCli.maker, usage)
    // Too many at once, with the plan's own limit not reached.
    case "rateLimitExceeded": "ChatGPT is getting too many requests at the moment. Please try again shortly."
    default: "ChatGPT couldn't answer that. Please try again."
    }
  }

  /// The model, or OpenAI, declined.
  static func isRefusal(_ code: String?) -> Bool {
    ["cyberPolicy", "bioPolicy", "misalignmentPolicyViolation"].contains(code)
  }
}
