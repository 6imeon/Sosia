import Foundation

extension AcpProgram {
  /// The owner's own `hermes`, by Nous Research (plan 94). `hermes acp` is a window onto a program of its own that goes on
  /// without it, the gateway: other windows of the owner's may use that one.
  public static let hermes = AcpProgram(
    folders: [
      "\(NSHomeDirectory())/.local/bin", "\(NSHomeDirectory())/.hermes/bin", "/opt/homebrew/bin", "/usr/local/bin",
    ],
    name: "hermes", arguments: ["acp"], inherited: ["HERMES_HOME"],
    // A gateway begun for a job serves only that: the owner's bots and timed tasks don't wake for it.
    fixedVariables: ["HERMES_SINGLE_QUERY_SESSION": "1"],
    words: Words(
      missing: "Hermes isn’t on this Mac. Its page has the installer: hermesagent.com.",
      signedOut: "Hermes has no model to use yet. Open Terminal, type hermes setup, and choose one there.",
      tooOld: "Hermes needs an update before I can use it. Open Terminal and type hermes update.",
      notAnswering: "Hermes doesn’t answer. Open it in Terminal to check.", notStarting: "Hermes didn’t start the job.",
      ended: "Hermes stopped before it was done.", declined: "Hermes declined to do this.",
      limit: "Hermes says you’ve reached its model’s limit for now. Try again later.",
      failed: "Hermes couldn’t go on. Its model’s sign-in or limit may be why: open it in Terminal to see.",
      lost: "I lost sight of Hermes. It may still be working: open it in Terminal to see."),
    steering: .command("/steer", echo: "⏩"), listTool: "todo_list",
    asking:
      "with clarify if you have it. If not, and you can't go on without them, end your turn with one short question.",
    brief: ["- Don't keep anything of this job in your memory or skills, and set nothing for later."],
    hidesBrief: false, mode: "accept_edits", naming: "/title", countsAll: true, stopsAtNo: false, worksElsewhere: true,
    check: { answer, words in
      guard answer["agentInfo"]?["name"]?.string == "hermes-agent" else {
        throw JobTrouble(words.tooOld, need: .update)
      }
      // Its own set-up is always among the ways to sign in. Another is there once a model can be used.
      guard answer["authMethods"]?.array?.contains(where: { $0["id"]?.string != "hermes-setup" }) == true else {
        throw JobTrouble(words.signedOut, need: .signIn)
      }
    },
    isGone: { $0.detail?["details"]?.string == "not_found" })
}
