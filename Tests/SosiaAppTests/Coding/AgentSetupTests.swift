import Brain
import Foundation
import Synchronization
import Testing
import WidgetFacts

@testable import SosiaApp

/// The card that gets a coding agent ready (plan 92).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AgentSetupTests {
  @MainActor final class Lab {
    var cards: [Int: WidgetCard] = [:]
    var ran: [String] = []
    var rings = 0
    var resumed: [String] = []
    var isAwake = true
    var opens = true
    let trouble = Mutex<JobTrouble?>(JobTrouble("It isn't here.", need: .install))
    private(set) var setup: AgentSetup!

    init() {
      setup = AgentSetup(
        screen: AgentCards.Screen(
          start: { 7 },
          show: { id, card in
            self.cards[id] = card
            return true
          },
          close: { id in
            self.cards[id] = nil
            self.setup.closed(id)
          }),
        trouble: { [lab = self] _ in lab.trouble.withLock { $0 } },
        run: {
          guard self.opens else { throw CancellationError() }
          self.ran.append($0)
        },
        ring: { self.rings += 1 }, every: .milliseconds(5))
      setup.resume = {
        self.resumed.append("\($0.name): \($1)")
        return self.isAwake
      }
    }

    var line: String { cards[7]?.ask?.line ?? "" }
    var titles: [String] { cards[7]?.buttons.map(\.title) ?? [] }
    func set(_ need: JobTrouble.Need?) { trouble.withLock { $0 = need.map { JobTrouble("x", need: $0) } } }
    func click(_ title: String) throws {
      let button = try #require(cards[7]?.buttons.first { $0.title == title })
      guard case .agent(let row) = button.action else { throw CancellationError() }
      setup.clicked(7, row)
    }
  }

  @Test func fromNothingToTheJob() async throws {
    let lab = Lab()
    #expect(lab.setup.offer(.grok, .install, wish: "start “Reef”"))
    // The click says yes to a command, so the card shows it whole. Nothing runs before.
    #expect(
      lab.line.hasSuffix(CodeAgent.grok.installer + "\ngrok login") && lab.titles == ["Install in Terminal", "Not now"])
    #expect(lab.cards[7]?.stay == .own && lab.ran.isEmpty)
    try lab.click("Install in Terminal")
    #expect(lab.ran == [CodeAgent.grok.script(for: .install)] && lab.line.contains("installing"))
    // It is there, and the same window asks them to sign in.
    lab.set(.signIn)
    try await eventually { lab.line.contains("Sign in on the page") }
    // An answer that says nothing changes nothing.
    lab.trouble.withLock { $0 = JobTrouble("It doesn't answer.") }
    try await Task.sleep(for: .milliseconds(30))
    #expect(lab.line.contains("Sign in on the page") && lab.rings == 0)
    lab.set(nil)
    try await eventually { lab.titles == ["Start"] }
    #expect(lab.rings == 1 && lab.resumed.isEmpty)
    // Sosia couldn't be told: the job isn't lost with its card.
    lab.isAwake = false
    try lab.click("Start")
    try await eventually { lab.line.contains("couldn’t start") }
    lab.isAwake = true
    try lab.click("Start")
    try lab.click("Start")
    try await eventually { lab.cards.isEmpty }
    #expect(lab.resumed == Array(repeating: "Grok Build: start “Reef”", count: 2) && lab.ran.count == 1)
  }

  @Test func notNowEndsIt() async throws {
    let lab = Lab()
    #expect(lab.setup.offer(.codex, .signIn, wish: "x") && lab.titles == ["Sign in", "Not now"])
    try lab.click("Not now")
    lab.set(nil)
    try await Task.sleep(for: .milliseconds(30))
    #expect(lab.cards.isEmpty && lab.rings == 0 && lab.ran.isEmpty)
  }

  @Test func askedAgainWhileItInstalls() throws {
    let lab = Lab()
    #expect(lab.setup.offer(.grok, .install, wish: "start “Reef”"))
    try lab.click("Install in Terminal")
    #expect(lab.setup.offer(.grok, .install, wish: "start “Tide”") && lab.titles == ["Open Terminal again"])
    // One for another agent takes its place.
    #expect(lab.setup.offer(.codex, .install, wish: "start “Tide”") && lab.titles.first == "Install in Terminal")
    lab.setup.isReady(.grok)
    #expect(lab.cards.count == 1)
    lab.setup.isReady(.codex)
    #expect(lab.cards.isEmpty)
  }

  /// Only an install goes on to the sign-in by itself.
  @Test func signedOutAfterAnUpdate() async throws {
    let lab = Lab()
    #expect(lab.setup.offer(.grok, .update, wish: "x"))
    lab.opens = false
    try lab.click("Update in Terminal")
    #expect(lab.line.hasPrefix("Terminal didn’t open") && lab.line.hasSuffix("grok update"))
    lab.opens = true
    try lab.click("Update in Terminal")
    lab.set(.signIn)
    try await eventually { lab.titles == ["Sign in", "Not now"] }
  }

  /// Installed by hand, without a click on the card.
  @Test func whatTheyDidThemselvesCounts() async throws {
    let lab = Lab()
    #expect(lab.setup.offer(.claudeCode, .install, wish: "x"))
    lab.set(.signIn)
    try await eventually { lab.titles == ["Sign in", "Not now"] }
    #expect(lab.line.contains("claude auth login"))
  }

  /// The shell reads every script, and each comes from its maker over HTTPS. Off the main thread, which waiting would hold.
  @concurrent @Test nonisolated func theScriptsAreWhatTheCardSays() async throws {
    var all: [String] = []
    for agent in CodeAgent.allCases {
      let hosts: [CodeAgent: String] = [
        .claudeCode: "claude.ai", .codex: "chatgpt.com", .grok: "x.ai", .openCode: "opencode.ai",
        .hermes: "hermesagent.com",
      ]
      let host = try #require(hosts[agent])
      #expect(agent.installer.contains("https://\(host)/"))
      for need in [JobTrouble.Need.install, .signIn, .update] {
        let script = agent.script(for: need)
        all.append(script)
        for command in agent.setupWords(for: need).split(separator: "\n").dropFirst() {
          #expect(script.contains("; \(command); }"))
        }
      }
    }
    let shell = Process()
    shell.executableURL = URL(filePath: "/bin/zsh")
    shell.arguments = ["-n", "-c", all.joined(separator: "\n")]
    try shell.run()
    shell.waitUntilExit()
    #expect(shell.terminationStatus == 0)
  }
}
