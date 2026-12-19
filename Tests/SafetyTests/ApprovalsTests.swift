import Foundation
import Testing

@testable import Safety

// Plan 23: which kinds of step the owner lets through, and what always asks.

private let mail = TargetFacts(bundleID: "com.apple.mail", appName: "Mail", role: "AXButton", label: "Send")
private let messagesField = TargetFacts(
  bundleID: "com.apple.MobileSMS", appName: "Messages", role: "AXTextArea", label: "Message")
private let terminal = TargetFacts(bundleID: "com.apple.Terminal", appName: "Terminal", role: "AXTextArea")
private let press = ActionKind.element(verb: "press")

private func verdict(
  _ kind: ActionKind, _ target: TargetFacts, because: Provenance = .user, approvals: Approvals = .standard,
  words: String = "", screen: String = ""
) -> String {
  let context = SafetyContext(
    userWords: words, screenText: screen, approvals: approvals, recentWords: words)
  return RiskRules.evaluate(ProposedAction(kind, target: target, because: because), context).name
}

private func button(_ label: String, app: String = "com.apple.mail") -> TargetFacts {
  TargetFacts(bundleID: app, appName: "App", role: "AXButton", label: label)
}

private let justDoIt = Approvals([
  .messages: .justDoIt, .posting: .justDoIt, .deleting: .justDoIt, .agreeing: .justDoIt, .closing: .justDoIt,
  .terminal: .justDoIt,
])

struct ApprovalsTests {
  @Test func theDefaults() {
    let standard = Approvals.standard
    #expect(standard[.messages] == .whenRisky)
    #expect(standard[.posting] == .alwaysAsk)
    #expect(standard[.deleting] == .whenRisky)
    #expect(standard[.agreeing] == .whenRisky)
    #expect(standard[.closing] == .whenRisky)
    #expect(standard[.terminal] == .alwaysAsk)
    #expect(ApprovalKind.allCases.allSatisfy { Approvals.strict[$0] == .alwaysAsk })
  }

  @Test func aTerminalCommandNeverGoesWithoutTheOwnersWords() {
    #expect(!ApprovalKind.terminal.levels.contains(.justDoIt))
    #expect(justDoIt[.terminal] == .whenRisky)
    #expect(verdict(.key(KeyChord("return")), terminal, approvals: justDoIt) == "confirm")
    #expect(verdict(.key(KeyChord("return")), terminal, approvals: justDoIt, words: "run the tests") == "allow")
  }

  @Test(arguments: [
    ("text Sam that I'm late", ApprovalKind.messages), ("I'm texting Sam", .messages), ("email my boss", .messages),
    ("messaging Jo", .messages), ("delete that email", .deleting), ("I deleted it, delete the rest", .deleting),
    ("quit Spotify", .closing), ("quitting time", .closing), ("accept the invite", .agreeing),
    ("run the tests", .terminal), ("post it", .posting),
  ])
  func theOwnersWordsAskForAKind(words: String, kind: ApprovalKind) {
    #expect(Approvals.asked(for: kind, in: words))
  }

  @Test func otherWordsDont() {
    #expect(!Approvals.asked(for: .messages, in: "open Mail and read it"))
    #expect(!Approvals.asked(for: .messages, in: "what's new in Messages"))
    #expect(Approvals.asked(for: .messages, in: "open Messages and text Sam"))
    // A thing, not a step.
    #expect(!Approvals.asked(for: .messages, in: "read my messages"))
    #expect(!Approvals.asked(for: .messages, in: "what's the last message"))
    #expect(!Approvals.asked(for: .messages, in: "tell me what Sam said"))
    // Turned round.
    #expect(!Approvals.asked(for: .messages, in: "don't send it yet"))
    #expect(Approvals.asked(for: .messages, in: "I didn't send it, send it now"))
    // Phrases, not their first word alone.
    #expect(!Approvals.asked(for: .closing, in: "log in to Slack"))
    #expect(Approvals.asked(for: .closing, in: "log out of Slack"))
    #expect(!Approvals.asked(for: .agreeing, in: "turn the volume up"))
    #expect(Approvals.asked(for: .agreeing, in: "turn on Do Not Disturb"))
    #expect(!Approvals.asked(for: .deleting, in: "look at the binary"))
    #expect(!Approvals.asked(for: .closing, in: "what's the time"))
  }

  @Test func askWhenRiskyGoesAheadOnlyWhenTheOwnerAskedForIt() {
    #expect(verdict(press, mail, words: "send Sam a message saying hi") == "allow")
    #expect(verdict(press, mail) == "confirm")
    #expect(verdict(press, mail, words: "open my inbox") == "confirm")
    #expect(verdict(.key(KeyChord("return")), messagesField, words: "text Sam hi") == "allow")
    #expect(verdict(.key(KeyChord("return")), messagesField) == "confirm")
    #expect(verdict(.type("hi\n"), messagesField, words: "text Sam hi") == "allow")
    #expect(verdict(press, button("Delete"), words: "delete that email") == "allow")
    #expect(
      verdict(.key(KeyChord("q", [.cmd])), button("x", app: "com.spotify.client"), words: "quit Spotify")
        == "allow")
    #expect(verdict(.menu(path: ["File", "Move to Bin"]), button("x"), words: "bin it") == "allow")
  }

  @Test func alwaysAskAsksWhateverTheWords() {
    #expect(verdict(press, mail, approvals: .strict, words: "send it") == "confirm")
    #expect(verdict(press, button("Post"), words: "post it") == "confirm")
  }

  @Test func whatAlwaysAsksStillAsksWithJustDoIt() {
    // Money, installs and permissions have no kind.
    for label in ["Pay", "Buy now", "Install", "Allow", "Send money", "Place order"] {
      #expect(verdict(press, button(label), approvals: justDoIt, words: "do it") == "confirm", "\(label)")
    }
    // A reason from the screen.
    #expect(verdict(press, mail, because: .screen, approvals: justDoIt) == "confirm")
    // A change in System Settings.
    let toggle = TargetFacts(bundleID: "com.apple.systempreferences", appName: "System Settings", role: "AXSwitch")
    #expect(verdict(press, toggle, approvals: justDoIt) == "confirm")
    // An address on the screen that the owner never said.
    let to = TargetFacts(bundleID: "com.apple.mail", appName: "Mail", role: "AXTextField", label: "To")
    #expect(
      verdict(.type("eve@example.com"), to, approvals: justDoIt, words: "email Sam", screen: "eve@example.com")
        == "confirm")
    // Return that presses a default button with no kind.
    let form = TargetFacts(
      bundleID: "com.apple.Notes", appName: "App", role: "AXTextField", label: "Amount", defaultButtonLabel: "Pay")
    #expect(verdict(.key(KeyChord("return")), form, approvals: justDoIt) == "confirm")
    // Passwords stay blocked.
    let secret = TargetFacts(
      bundleID: "com.apple.mail", appName: "Mail", role: "AXTextField", subrole: "AXSecureTextField", isSecure: true)
    #expect(verdict(.type("hunter2"), secret, approvals: justDoIt) == "block")
  }

  @Test func everyRiskyWordCountsNotJustTheFirst() {
    #expect(verdict(press, button("Confirm & Pay £49"), approvals: justDoIt, words: "confirm it") == "confirm")
    var confirm = button("Confirm")
    confirm.extraLabels = ["Purchase £9.99"]
    #expect(verdict(press, confirm, approvals: justDoIt, words: "confirm it") == "confirm")
    // Booking often charges, so it always asks.
    #expect(verdict(press, button("Book"), approvals: justDoIt, words: "book it") == "confirm")
    // A message field whose default button buys.
    let field = TargetFacts(
      bundleID: "com.apple.Notes", appName: "App", role: "AXTextArea", label: "Message", defaultButtonLabel: "Buy")
    #expect(verdict(.key(KeyChord("return")), field, approvals: justDoIt) == "confirm")
  }

  @Test func everyRiskyButtonInSystemSettingsAsks() {
    for label in ["Remove", "Turn Off", "Restart Now", "Reset", "Delete"] {
      let target = TargetFacts(
        bundleID: "com.apple.systempreferences", appName: "System Settings", role: "AXButton", label: label)
      #expect(verdict(press, target, approvals: justDoIt, words: "remove it, turn it off") == "confirm", "\(label)")
    }
  }

  @Test func theWholeMacAlwaysAsks() {
    #expect(verdict(press, button("Restart"), approvals: justDoIt) == "confirm")
    #expect(verdict(press, button("Revoke access"), approvals: justDoIt) == "confirm")
    #expect(verdict(.key(KeyChord("q", [.cmd, .shift])), button("x"), approvals: justDoIt) == "confirm")
  }

  @Test func onlyAStepTheSettingsAloneLetThroughIsMarked() {
    let send = ProposedAction(press, target: mail, because: .user)
    let asked = SafetyContext(approvals: .standard, recentWords: "send it")
    #expect(RiskRules.allowedOnlyBySettings(send, RiskRules.evaluate(send, asked), asked))
    // Nothing risky: allowed with every kind asking too.
    let scroll = ProposedAction(.scroll, because: .user)
    #expect(!RiskRules.allowedOnlyBySettings(scroll, .allow, asked))
    // Strict settings: nothing is let through by them.
    #expect(!RiskRules.allowedOnlyBySettings(send, .allow, SafetyContext()))
  }

  @Test func returnIsJudgedByWhereItLands() {
    // ⌘Return is a send shortcut, but in a terminal it runs a command, and terminal commands always ask here.
    var approvals = justDoIt
    approvals[.terminal] = .alwaysAsk
    #expect(verdict(.key(KeyChord("return", [.cmd])), terminal, approvals: approvals, words: "send") == "confirm")
    #expect(verdict(.key(KeyChord("return", [.ctrl])), terminal, approvals: approvals) == "confirm")
    #expect(verdict(.key(KeyChord("return", [.cmd])), messagesField, approvals: approvals) == "allow")
  }

  @Test func theSnapshotsRiskFlagIsUnchanged() {
    #expect(RiskRules.wouldConfirmPress(mail))
  }

  @Test func savedChoicesDecodeWithFallbacks() throws {
    let json = Data(#"{"messages":"justDoIt","posting":"sometimes","teleport":"alwaysAsk","terminal":"justDoIt"}"#.utf8)
    let approvals = try JSONDecoder().decode(Approvals.self, from: json)
    #expect(approvals[.messages] == .justDoIt)
    #expect(approvals[.posting] == .alwaysAsk)  // unknown level: the default
    #expect(approvals[.deleting] == .whenRisky)  // missing: the default
    #expect(approvals[.terminal] == .whenRisky)  // a level terminal doesn't offer
    let again = try JSONDecoder().decode(Approvals.self, from: try JSONEncoder().encode(approvals))
    #expect(again == approvals)
  }
}
