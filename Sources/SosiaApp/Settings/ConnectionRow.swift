import Brain
import Foundation

/// One way to reach a model, as Settings → Model lists it (plan 47): its name, how it stands, and what it still needs.
struct ConnectionRow: Identifiable, Equatable {
  enum Need: Equatable {
    /// An API key.
    case key
    /// A sign-in or an update, typed in Terminal: the program does it, so Sosia never sees the login (SPEC §11).
    case command(String)
    /// The plan's program.
    case program(name: String, page: URL)
  }

  let id: ConnectionID
  let name: String
  let detail: String
  /// It can be chosen.
  let isReady: Bool
  let need: Need?

  init(_ connection: any Connection, hasKey: Bool, state: PlanState?) {
    id = connection.id
    name = connection.name
    let program = connection.program ?? connection.name
    switch connection.payment {
    case .key:
      (detail, isReady, need) =
        hasKey ? ("Key saved in your Keychain", true, nil) : ("Pay for what you use", false, .key)
    case .plan:
      switch state {
      // Not asked yet: the program is there more often than not, and choosing it does no harm.
      case nil: (detail, isReady, need) = ("Through \(program)", true, nil)
      case .ready(let plan):
        (detail, isReady, need) = (
          plan.map { "\($0.capitalized) plan, through \(program)" } ?? "Through \(program)", true, nil
        )
      case .notInstalled:
        (detail, isReady) = ("Needs \(program), which isn't on this Mac", false)
        need = connection.programPage.map { .program(name: program, page: $0) }
      case .tooOld(let version):
        let command = connection.updateCommand
        detail = "\(program) \(version) is too old." + (command.map { " Type “\($0)” in Terminal" } ?? "")
        (isReady, need) = (false, command.map { .command($0) })
      case .signedOut:
        let command = connection.signInCommand
        detail = command.map { "To sign in, type “\($0)” in Terminal" } ?? "\(program) isn't signed in"
        (isReady, need) = (false, command.map { .command($0) })
      }
    }
  }
}
