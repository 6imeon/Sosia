import Brain
import Foundation

/// One way to reach a model, as Settings → Model lists it (plan 47): its name, how it stands, and what it still needs.
struct ConnectionRow: Identifiable, Equatable {
  enum Need: Equatable {
    /// An API key.
    case key
    /// A sign-in that opens in the browser: the plan's program asks for it and keeps it (SPEC §11).
    case signIn
    /// The plan's program, or a newer one: its maker's own installer, at a click (plan 124).
    case install(isUpdate: Bool)
  }

  let id: ConnectionID
  let name: String
  let detail: String
  /// The maker's page about the plan's program.
  let page: URL?
  /// It can be chosen.
  let isReady: Bool
  let need: Need?
  let note: ConnectionNote?
  /// The owner added it, and may take it out (plan 51).
  let isAdded: Bool
  /// The note is for before the owner chooses, so it shows as soon as choosing or signing in is possible.
  var showsNote: Bool { note != nil && (isReady || need == .signIn) }

  /// `model` is the one chosen on it, for one whose place depends on that.
  init(_ connection: any Connection, hasKey: Bool, state: PlanState?, model: String? = nil) {
    id = connection.id
    name = connection.name
    note = connection.note
    isAdded = connection.added != nil
    page = connection.programPage
    let program = connection.program ?? connection.name
    let place = connection.added?.place(model: model ?? connection.standard.model)
    switch connection.payment {
    case .key:
      let words = hasKey ? "Key saved in your Keychain" : "Pay for what you use"
      (detail, isReady, need) = (
        place.map { "\($0). \(hasKey ? words : "Its key is missing")" } ?? words, hasKey, hasKey ? nil : .key
      )
    case .nothing: (detail, isReady, need) = (place ?? "Nothing to set up", true, nil)
    case .plan:
      switch state {
      // Not asked yet: the program is there more often than not, and choosing it does no harm.
      case nil: (detail, isReady, need) = ("Through \(program)", true, nil)
      case .ready(let plan):
        (detail, isReady, need) = (
          plan.map { "\($0.capitalized) plan, through \(program)" } ?? "Through \(program)", true, nil
        )
      case .notInstalled:
        let about = connection.installer.map { ": \($0.about)" } ?? ""
        detail = ["Needs \(program), which isn't on this Mac\(about).", connection.plansNeeded].compactMap(\.self)
          .joined(separator: " ")
        (isReady, need) = (false, connection.installer.map { _ in .install(isUpdate: false) })
      case .tooOld(let version):
        // An old enough program can't say its version.
        let about = connection.installer.map { ". The newest is \($0.about)." } ?? ""
        detail = "\(version.isEmpty ? program : "\(program) \(version)") is too old\(about)"
        (isReady, need) = (false, connection.installer.map { _ in .install(isUpdate: true) })
      case .signedOut:
        detail = ["Sign in with your \(connection.maker) account.", connection.plansNeeded].compactMap(\.self)
          .joined(separator: " ")
        (isReady, need) = (false, .signIn)
      }
    }
  }
}
