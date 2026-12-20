import Foundation
import Safety
import Synchronization

/// The owner's answer about Claude Code's hook (plan 31, "Consent"): asked once, on the confirm row, the first time
/// a task starts in a Claude Code app. Adding it changes another app's settings, so only Return or a click adds it.
/// Settings adds or removes it too.
nonisolated final class HookOffer: Sendable {
  enum Answer: String, Codable, Sendable {
    case added
    case declined
  }

  static let question =
    "Add Sosia's hook to Claude Code's settings? It tells Sosia when Claude Code is waiting or done. Remove it in "
    + "Settings."
  static let button = "Add hook"
  static let reason = "This changes Claude Code's settings"

  let hook: ClaudeHook
  private let answer: Mutex<Answer?>
  /// Adding failed this run (a settings file Sosia leaves alone): not asked again until Sosia starts again.
  private let failedThisRun = Mutex(false)
  private let saved: @Sendable (Answer) -> Void
  private let listen: @Sendable (Bool) -> Bool

  /// `saved` keeps the answer in settings; `listen` opens or closes the socket, and says whether it is open.
  init(
    answer: Answer?, hook: ClaudeHook = .standard, saved: @escaping @Sendable (Answer) -> Void = { _ in },
    listen: @escaping @Sendable (Bool) -> Bool = { $0 }
  ) {
    self.hook = hook
    self.answer = Mutex(answer)
    self.saved = saved
    self.listen = listen
  }

  var current: Answer? { answer.withLock { $0 } }

  /// Whether to ask before a task starts in `bundleID`: a Claude Code app, and the owner hasn't answered.
  func shouldAsk(for bundleID: String?) -> Bool {
    current == nil && !failedThisRun.withLock { $0 } && CodingRecipe.runsClaudeCode(bundleID)
  }

  /// Opens the socket at launch while Claude Code's settings hold the hook, whatever was saved: the file is what
  /// Claude Code runs.
  func listenIfAdded() {
    guard hook.state != .absent else { return }
    _ = listen(true)
  }

  /// Adds the hook, from the confirm row or Settings. Returns whether the socket is open, so notices can arrive.
  @discardableResult
  func add() throws(ClaudeHook.Failure) -> Bool {
    do {
      try hook.add()
    } catch {
      failedThisRun.withLock { $0 = true }
      throw error
    }
    decide(.added)
    return listen(true)
  }

  /// Takes the hook out, from Settings. The owner has chosen, so it isn't offered again.
  func remove() throws(ClaudeHook.Failure) {
    try hook.remove()
    decide(.declined)
    _ = listen(false)
  }

  /// The confirm row's answer, and what the task start tells the model. Only the owner's own Cancel is kept: a
  /// Stop, a cancelled turn or a timeout keeps nothing, so it is asked next time.
  func answered(_ reply: ConfirmAnswer, ownersOwn: Bool) -> String {
    switch reply {
    case .confirmed:
      do {
        guard try add() else { return Self.noSocket }
        return Self.addedNote
      } catch {
        return
          "Claude Code's hook wasn't added: \(error.words) Tell the user that. The task watches the screen instead."
      }
    case .cancelled where ownersOwn:
      decide(.declined)
      return "The user said no to Claude Code's hook: the task watches the screen instead."
    case .cancelled, .timedOut:
      return "No answer about Claude Code's hook: the task watches the screen instead."
    }
  }

  static let addedNote =
    "Claude Code's hook is added. It applies to Claude Code sessions started from now; a session already running "
    + "may not have it, so the task also watches the screen."
  static let noSocket =
    "Claude Code's hook is added, but Sosia couldn't open its socket, so notices won't arrive until Sosia starts "
    + "again. Tell the user that. The task watches the screen instead."

  private func decide(_ choice: Answer) {
    answer.withLock { $0 = choice }
    saved(choice)
  }
}
