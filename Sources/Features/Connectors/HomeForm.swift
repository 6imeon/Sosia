import AppKit
import Foundation
import Observation

/// The connectors' window's side of the owner's home (plan 82): finding Home Assistant, signing in, and how the line is.
@Observable
final class HomeForm {
  var address = ""
  private(set) var found: [HomeFinder.Found] = []
  private(set) var isSigningIn = false
  /// Why signing in didn't work.
  private(set) var problem: String?
  private(set) var status = HomeLink.Status.off
  /// What is there, for the two lists.
  private(set) var things: [HomeThing] = []

  @ObservationIgnored private let link: () -> HomeLink?
  @ObservationIgnored private let signIn: (URL) async throws -> (HomeAccount, String)
  @ObservationIgnored private let signOut: (HomeAccount) async -> Void
  @ObservationIgnored private let keep: (String) throws -> Void
  /// None in the tests that would else search a real network.
  @ObservationIgnored private let finder: HomeFinder?
  @ObservationIgnored private var signing: Task<Void, Never>?
  @ObservationIgnored private var watching: Task<Void, Never>?

  init(
    finder: HomeFinder? = HomeFinder(), link: @escaping () -> HomeLink? = { nil },
    signIn: @escaping (URL) async throws -> (HomeAccount, String) = { url in
      try await HomeSignIn.signIn(to: url) { page in Task { @MainActor in NSWorkspace.shared.open(page) } }
    },
    signOut: @escaping (HomeAccount) async -> Void = { account in
      // Off this Mac first, so that a new sign-in meanwhile keeps its own.
      let key = HomeAccount.key.read()
      try? HomeAccount.key.remove()
      if let key, account.isHere() { await HomeSignIn.signOut(account, with: key) }
    },
    keep: @escaping (String) throws -> Void = { try HomeAccount.key.save(text: $0) }
  ) { (self.finder, self.link, self.signIn, self.signOut, self.keep) = (finder, link, signIn, signOut, keep) }

  /// Looks on the network only while the owner is being asked where it is.
  func look(for setting: HomeSetting) {
    if setting.isOn, setting.account == nil {
      finder?.start { [weak self] found in self?.found = found }
    } else {
      finder?.stop()
      found = []
    }
    follow()
  }

  func rest() {
    finder?.stop()
    watching?.cancel()
    watching = nil
  }

  private func follow() {
    read()
    guard watching == nil, let ticks = link()?.ticks() else { return }
    watching = Task { [weak self] in
      for await _ in ticks {
        self?.read()
        // Sensors talk all the time; a list needn't.
        try? await Task.sleep(for: .milliseconds(500))
      }
    }
  }

  private func read() {
    guard let link = link() else { return }
    status = link.status
    // Names only: the lists don't show how things are.
    let new = link.home.shown().filter { $0.kind != .sensor }
    if new.map(\.id) != things.map(\.id) || new.map(\.name) != things.map(\.name) { things = new }
  }

  var canSignIn: Bool { !isSigningIn && !address.trimmingCharacters(in: .whitespaces).isEmpty }

  func start(at url: URL? = nil, done: @escaping (HomeAccount) -> Void) {
    guard !isSigningIn else { return }
    guard let url = url ?? HomeAddress.url(address) else {
      problem = "That isn't an address Sosia can use. Outside your home it must begin with https."
      return
    }
    (isSigningIn, problem) = (true, nil)
    signing = Task {
      defer { isSigningIn = false }
      do {
        let (account, key) = try await signIn(url)
        guard !Task.isCancelled else { return }
        try keep(key)
        address = ""
        done(account)
      } catch is APIKeyStore.Failure {
        problem = "The key couldn't be kept in your Keychain."
      } catch HomeSignIn.Failure.failed(let why) {
        guard !Task.isCancelled else { return }
        problem = "Not signed in: \(why)."
      } catch HomeSignIn.Failure.signedOut {
        problem = "Not signed in: Home Assistant said no."
      } catch {
        guard !Task.isCancelled else { return }
        problem = "Home Assistant doesn't answer there."
      }
    }
  }

  func cancel() { signing?.cancel() }

  func leave(_ account: HomeAccount) { Task { await signOut(account) } }

  /// The line in words, and whether it needs the owner.
  var words: (text: String, isProblem: Bool) {
    switch status {
    case .off, .opening: ("Connecting…", false)
    case .on(let version):
      Self.isOld(version)
        ? ("Connected. Home Assistant \(version) has a known serious fault: update it to 2026.12.2 or later", true)
        : ("Connected to Home Assistant \(version)", false)
    case .lost(let why): ("Not connected: \(why). Sosia keeps trying", true)
    case .elsewhere:
      ("Not connected: this isn’t the network you signed in on, and its address isn’t https", true)
    case .signedOut: ("Home Assistant no longer lets Sosia in. Sign in again, and your choices are kept", true)
    }
  }

  /// Before the update of 10 December 2026.
  static func isOld(_ version: String) -> Bool {
    let parts = version.split(separator: ".").prefix(3).map { Int($0.prefix { $0.isNumber }) ?? 0 }
    guard parts.count == 3 else { return false }
    return parts.lexicographicallyPrecedes([2026, 12, 2])
  }
}
