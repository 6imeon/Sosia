import Foundation

extension AcpProgram {
  /// The owner's own `opencode`, 2.0 or later (plan 94). It works with models of its maker's that need no account, and with
  /// whatever the owner signed in to.
  public static let openCode = AcpProgram(
    // Where its installer, npm, Homebrew and Bun put it.
    folders: [
      "\(NSHomeDirectory())/.opencode/bin", "\(NSHomeDirectory())/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
      "\(NSHomeDirectory())/.bun/bin",
    ],
    name: "opencode", arguments: ["acp"], inherited: ["XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME"],
    fixedVariables: ["OPENCODE_CONFIG_CONTENT": settings.line, "OPENCODE_DISABLE_AUTOUPDATE": "1"],
    words: Words(
      missing: "OpenCode isn’t on this Mac. Its page has the installer: opencode.ai.",
      signedOut: "OpenCode can’t use its model. Open Terminal, type opencode auth login, and sign in there.",
      tooOld: "OpenCode needs an update before I can use it: version 2 or later.",
      notAnswering: "OpenCode doesn’t answer. Open it in Terminal to check.",
      notStarting: "OpenCode didn’t start the job.", ended: "OpenCode stopped before it was done.",
      declined: "OpenCode declined to do this.",
      limit: "OpenCode says you’ve reached its model’s limit for now. Try again later.",
      failed: "OpenCode stopped before it was done.",
      lost: "OpenCode stopped before it was done."),
    steering: .request("_session/steering"), listTool: "todowrite",
    asking: "with question: one short question, two to four short answers. Don't end your turn to ask.",
    brief: [
      "- Run long commands in the foreground, with a timeout of 600000. This job is over when you end your turn."
    ],
    hidesBrief: true, mode: nil, naming: nil, countsAll: false, stopsAtNo: true, worksElsewhere: false,
    check: { answer, words in
      // Version 1 has the same name and can't be steered.
      guard answer["agentInfo"]?["name"]?.string == "OpenCode", answer["_meta"]?["steering"]?["supported"]?.bool == true
      else { throw JobTrouble(words.tooOld, need: .update) }
    },
    isGone: { $0.code == -32_602 && $0.detail?["sessionId"] != nil && $0.detail?["directory"] == nil })

  /// For a job's run alone, over the owner's own. Its list of steps is off unless asked for. The owner's MCP servers stay out
  /// of a job, and so do helpers: they would work on when its turn is over.
  static let settings: JSONValue = [
    "update": "disable", "share": "disabled", "automations": false, "experimental": ["todo": true],
    "permissions": [["action": "subagent", "resource": "*", "effect": "deny"]],
    "policies": [["action": "mcp.use", "resource": "*", "effect": "deny"]],
  ]
}
