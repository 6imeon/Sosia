import Brain
import Foundation

/// One way to reach a model, as Settings → Model lists it (plan 47): its name, how it stands, and what it still needs.
struct ConnectionRow: Identifiable, Equatable {
  enum Need: Equatable {
    /// An API key.
    case key
    /// A sign-in or an update, typed in Terminal: the program does it, so Sosia never sees the login (SPEC §11).
    case command(String)
    /// A sign-in that opens in the browser: the plan's program asks for it and keeps it (SPEC §11).
    case signIn
    /// The plan's program.
    case program(name: String, page: URL)
  }

  let id: ConnectionID
  let name: String
  let detail: String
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
        (detail, isReady) = ("Needs \(program), which isn't on this Mac", false)
        need = connection.programPage.map { .program(name: program, page: $0) }
      case .tooOld(let version):
        // An old enough program can't say its version.
        let old = version.isEmpty ? "\(program) is too old." : "\(program) \(version) is too old."
        isReady = false
        switch connection.update {
        case .command(let command): (detail, need) = ("\(old) Type “\(command)” in Terminal", .command(command))
        case .advice(let advice): (detail, need) = ("\(old) \(advice)", nil)
        case nil: (detail, need) = (old, nil)
        }
      case .signedOut:
        isReady = false
        switch connection.signInWay {
        case .command(let command): (detail, need) = ("To sign in, type “\(command)” in Terminal", .command(command))
        case .browser: (detail, need) = ("Sign in with your \(connection.maker) account", .signIn)
        case nil: (detail, need) = ("\(program) isn't signed in", nil)
        }
      }
    }
  }
}
