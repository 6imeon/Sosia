import Brain
import Foundation
import WidgetFacts

/// Gets a coding agent ready to take a job (plan 92): a card that runs its maker's own installer and sign-in in Terminal, at a
/// click, and knows when they are done. Sosia never sees the sign-in.
final class AgentSetup {
  private struct Card {
    var id: Int
    var agent: CodeAgent
    /// Nil once it is ready.
    var need: JobTrouble.Need?
    var step = Step.offered
    /// When it stops looking: counted from the last click.
    var until: ContinuousClock.Instant
    /// What they asked for, in words for the model.
    var wish: String
    var work: Task<Void, Never>?
  }

  /// How far the owner has gone with this need.
  private enum Step {
    case offered
    /// Terminal has it, or with nothing left to do, Sosia does.
    case running
    /// Terminal didn't open, or Sosia couldn't take the job.
    case failed
  }

  static let every: Duration = .seconds(3)
  /// Long enough for a slow download and a sign-in. Each look starts a program.
  static let longest: Duration = .seconds(1_200)

  private static let (go, later, start) = ("setup go", "setup later", "setup start")

  private let screen: AgentCards.Screen
  private let trouble: (CodeAgent) async -> JobTrouble?
  private let run: (String) throws -> Void
  private let ring: () -> Void
  /// Tells the model that it can go on with what the owner asked for. False when it couldn't be told.
  var resume: (CodeAgent, String) async -> Bool = { _, _ in false }
  private let every: Duration
  private var card: Card?

  init(
    screen: AgentCards.Screen, trouble: @escaping (CodeAgent) async -> JobTrouble? = { await $0.trouble() },
    run: @escaping (String) throws -> Void = CodeAgent.runInTerminal, ring: @escaping () -> Void,
    every: Duration = AgentSetup.every
  ) {
    (self.screen, self.trouble, self.run, self.ring) = (screen, trouble, run, ring)
    self.every = every
  }

  /// Shows the card, in place of one already up. False when it can't.
  func offer(_ agent: CodeAgent, _ need: JobTrouble.Need, wish: String) -> Bool {
    // Asked for again while Terminal is at it: a second installer beside the first helps nobody.
    if let old = card, old.agent == agent, old.need != nil, old.step == .running {
      card?.wish = wish
      return true
    }
    if let old = card { screen.close(old.id) }
    let id = screen.start()
    card = Card(id: id, agent: agent, need: need, until: .now + Self.longest, wish: wish)
    guard show() else {
      closed(id)
      return false
    }
    card?.work = Task { [weak self, every] in
      while let until = self?.card?.until, ContinuousClock.now < until {
        guard (try? await Task.sleep(for: every)) != nil, let look = self?.trouble else { return }
        let trouble = await look(agent)
        guard !Task.isCancelled, let self else { return }
        if hear(trouble) { return }
      }
      self?.screen.close(id)
    }
    return true
  }

  /// The agent takes jobs again: a card about it has nothing left to say.
  func isReady(_ agent: CodeAgent) {
    if let card, card.agent == agent { screen.close(card.id) }
  }

  func clicked(_ id: Int, _ button: String) {
    guard let card, card.id == id else { return }
    switch button {
    case Self.go:
      guard let need = card.need else { return }
      let hasRun = (try? run(card.agent.script(for: need))) != nil
      self.card?.step = hasRun ? .running : .failed
      self.card?.until = .now + Self.longest
      _ = show()
    case Self.start:
      guard card.step != .running else { return }
      self.card?.step = .running
      // The card stays until the job is on its way, so that it isn't lost.
      Task {
        let isTold = await resume(card.agent, card.wish)
        guard self.card?.id == id else { return }
        if isTold { return screen.close(id) }
        self.card?.step = .failed
        _ = show()
      }
    default: screen.close(id)
    }
  }

  /// The card has gone.
  func closed(_ id: Int) {
    guard card?.id == id else { return }
    card?.work?.cancel()
    card = nil
  }

  /// True once there is nothing left to look for. An answer without a need, such as a slow start, says nothing.
  private func hear(_ trouble: JobTrouble?) -> Bool {
    guard let old = card else { return true }
    if let trouble {
      guard let need = trouble.need, need != old.need else { return false }
      card?.need = need
      // Signing in follows by itself in the window that installs, and only there.
      card?.step = old.need == .install && old.step == .running && need == .signIn ? .running : .offered
    } else {
      card?.need = nil
      card?.step = .offered
      ring()
    }
    _ = show()
    return trouble == nil
  }

  private func show() -> Bool {
    guard let card else { return false }
    var (line, buttons): (String, [WidgetCard.Button])
    switch card.need {
    case nil:
      line = card.step == .failed ? "It’s ready, but Sosia couldn’t start just then. Try again." : "It’s ready."
      buttons = [.init("Start", .agent(Self.start), isMain: true)]
    case .install? where card.step == .running:
      line = "Terminal is installing it.\(card.agent.afterInstalling) This card knows when it’s done."
      buttons = [.init("Open Terminal again", .agent(Self.go))]
    case .signIn? where card.step == .running:
      line =
        (card.agent == .hermes ? "Choose its model in Terminal." : "Sign in on the page that opens.")
        + " This card knows when it’s done."
      buttons = [.init("Open it again", .agent(Self.go))]
    case .update? where card.step == .running:
      line = "Terminal is updating it. This card knows when it’s done."
      buttons = [.init("Open Terminal again", .agent(Self.go))]
    case let need?:
      line =
        (card.step == .failed ? "Terminal didn’t open. Try again, or type it there yourself. " : "")
        + card.agent.setupWords(for: need)
      let title =
        switch need {
        case .install: "Install in Terminal"
        case .signIn: card.agent == .hermes ? "Set it up in Terminal" : "Sign in"
        case .update: "Update in Terminal"
        }
      buttons = [.init(title, .agent(Self.go), isMain: true), .init("Not now", .agent(Self.later))]
    }
    var shown = WidgetCard(
      "",
      blocks: [
        .asks(.init(name: card.agent.setupTitle(card.need), line: line, face: AgentFace(mark: card.agent.mark)))
      ],
      buttons: buttons, spoken: line)
    shown.stay = .own
    return screen.show(card.id, shown)
  }
}

nonisolated extension CodeAgent {
  func setupTitle(_ need: JobTrouble.Need?) -> String {
    switch need {
    case nil: "Ready"
    case .install: "Not installed"
    case .signIn: self == .hermes ? "Not set up" : "Not signed in"
    case .update: "Needs an update"
    }
  }

  /// What the card says before the click, with all it runs.
  func setupWords(for need: JobTrouble.Need) -> String {
    let words =
      switch need {
      case .install:
        (self == .grok ? "This is its terminal program. The Grok Build app doesn’t bring it. " : "")
          + "Its maker’s own installer puts it on this Mac"
          + (signsInNext ? ", then you sign in:" : self == .openCode ? ". It has models that need no account:" : ":")
      case .signIn:
        self == .hermes
          ? "It has no model to use yet. You choose one there. Sosia never sees your keys or sign-in:"
          : "You sign in with its maker. Sosia never sees it:"
      case .update: "Terminal brings the newest:"
      }
    return ([words] + commands(for: need)).joined(separator: "\n")
  }

  /// Its maker's own, as its documentation gave it on 26 December 2026.
  var installer: String {
    switch self {
    case .claudeCode: "curl -fsSL https://claude.ai/install.sh | bash"
    case .codex: "curl -fsSL https://chatgpt.com/codex/install.sh | sh"
    case .grok: "curl -fsSL https://x.ai/cli/unified/install.sh | bash"
    case .openCode: "curl -fsSL https://opencode.ai/v2/install | bash"
    case .hermes: "curl -fsSL https://hermesagent.com/install.sh | bash"
    }
  }

  fileprivate var afterInstalling: String {
    switch self {
    case .claudeCode, .codex, .grok: " Then sign in there."
    case .openCode: ""
    case .hermes: " Then it asks there which model to use."
    }
  }

  /// Installing alone doesn't do. OpenCode works without an account, and Hermes's installer goes on to its set-up by itself.
  private var signsInNext: Bool { self != .openCode && self != .hermes }

  private var signIn: String {
    switch self {
    case .claudeCode: "claude auth login"
    case .codex: "codex login"
    case .grok: "grok login"
    case .openCode: "opencode auth login"
    case .hermes: "hermes setup"
    }
  }

  private var update: String {
    switch self {
    case .claudeCode: "claude update"
    // The program itself has no such command.
    case .codex: installer
    // Version 1's own command stays with version 1.
    case .openCode: installer
    case .grok: "grok update"
    case .hermes: "hermes update"
    }
  }

  private func commands(for need: JobTrouble.Need) -> [String] {
    switch need {
    case .install: signsInNext ? [installer, signIn] : [installer]
    case .signIn: [signIn]
    case .update: [update]
    }
  }

  /// Where Sosia looks for it. Terminal may not know a folder that an installer has just made.
  private var folders: [String] {
    switch self {
    case .claudeCode: ClaudeCli.folders()
    case .codex: CodexCli.folders()
    case .grok: GrokCli.folders
    case .openCode: AcpProgram.openCode.folders
    case .hermes: AcpProgram.hermes.folders
    }
  }

  /// What Terminal runs: each command, shown first, until one fails.
  func script(for need: JobTrouble.Need) -> String {
    let steps = commands(for: need).map { "{ print -r -- \(Self.quoted("\n> " + $0)); \($0); }" }
    return """
      export PATH=\(Self.quoted(folders.joined(separator: ":"))):"$PATH"
      set -o pipefail
      if \(steps.joined(separator: " && ")); then
        print -r -- \(Self.quoted("\nDone. You can go back to Sosia now."))
      else
        print -r -- \(Self.quoted("\nThat didn’t work. The card in Sosia can try it again."))
      fi
      """
  }
}
