import Foundation
import Safety
import Synchronization

/// The owner's answer about one coding program's hook (plan 31, "Consent"): asked once, on the confirm row, the first
/// time a task starts in one of its apps. Adding it changes another app's settings, so only Return or a click adds it.
/// Settings adds or removes it too.
nonisolated final class HookOffer: Sendable {
  enum Answer: String, Codable, Sendable {
    case added
    case declined
    /// Added, and the program has run it, so the owner has approved it there (plan 50).
    case approved
  }

  var question: String {
    "Add Sosia's hook to \(tool.file)? It tells Sosia when \(tool.name) is waiting or done\(tool.alsoReads). "
      + "Remove it in Settings."
  }
  static let button = "Add hook"
  var reason: String { "This changes \(tool.file)" }

  let hook: CodingHook
  var tool: CodingTool { hook.tool }
  private let answer: Mutex<Answer?>
  /// Adding failed this run (a settings file Sosia leaves alone): not asked again until Sosia starts again.
  private let failedThisRun = Mutex(false)
  private let saved: @Sendable (Answer) -> Void
  private let listen: @Sendable (Bool) -> Bool

  /// `saved` keeps the answer in settings; `listen` opens or closes the socket, and says whether it is open.
  init(
    answer: Answer?, hook: CodingHook, saved: @escaping @Sendable (Answer) -> Void = { _ in },
    listen: @escaping @Sendable (Bool) -> Bool = { $0 }
  ) {
    self.hook = hook
    self.answer = Mutex(answer)
    self.saved = saved
    self.listen = listen
  }

  var current: Answer? { answer.withLock { $0 } }

  /// Whether to ask before a task starts in `bundleID`: one of the program's apps, and the owner
  /// hasn't answered.
  func shouldAsk(for bundleID: String?) -> Bool {
    current == nil && !failedThisRun.withLock { $0 } && CodingRecipe.tool(in: bundleID) == tool
  }

  /// Opens the socket at launch while the owner's file holds the hook, whatever was saved: the file is what the
  /// program runs.
  func listenIfAdded() {
    guard hook.state != .absent else { return }
    _ = listen(true)
  }

  /// Adds the hook, from the confirm row or Settings. Returns whether the socket is open, so notices can arrive.
  @discardableResult
  func add() throws(CodingHook.Failure) -> Bool {
    do {
      try hook.add()
    } catch {
      failedThisRun.withLock { $0 = true }
      throw error
    }
    decide(.added)
    return listen(true)
  }

  /// A notice came that shows the program runs the hook (`HookNotice.showsHookWorks`): the owner has approved it there.
  func noticeCame() {
    guard tool.approval != nil, hook.isAdded else { return }
    let isNew = answer.withLock { answer in
      guard answer != .approved, answer != .declined else { return false }
      answer = .approved
      return true
    }
    if isNew { saved(.approved) }
  }

  /// How the hook stands, for Settings.
  func status(_ state: CodingHook.State) -> String {
    switch state {
    case .added:
      if current != .approved, let approval = tool.approval {
        return
          "Not seen working yet: it shows once a task sends a message in \(tool.name). If you haven't approved the "
          + "hook: \(approval)"
      }
      return "Sosia's hook tells background tasks when \(tool.name) waits or is done."
    case .partial: return "Part of Sosia's hook is missing from \(tool.file). Add puts it right."
    case .absent: return "Without Sosia's hook, background tasks watch \(tool.name) on screen."
    }
  }

  /// Takes the hook out, from Settings. The owner has chosen, so it isn't offered again.
  func remove() throws(CodingHook.Failure) {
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
        guard try add() else { return noSocket }
        return addedNote
      } catch {
        return "\(tool.name)'s hook wasn't added: \(error.words(tool)) Tell the user that. The task watches the "
          + "screen instead."
      }
    case .cancelled where ownersOwn:
      decide(.declined)
      return "The user said no to \(tool.name)'s hook: the task watches the screen instead."
    case .cancelled, .timedOut:
      return "No answer about \(tool.name)'s hook: the task watches the screen instead."
    }
  }

  var addedNote: String {
    if let approval = tool.approval {
      return "\(tool.name)'s hook is added, but \(tool.name) skips it until the user approves it. Tell the user how: "
        + "\(approval) The task watches the screen too."
    }
    return "\(tool.name)'s hook is added. It applies to \(tool.name) sessions started from now; a session already "
      + "running may not have it, so the task also watches the screen."
  }
  var noSocket: String {
    "\(tool.name)'s hook is added, but Sosia couldn't open its socket, so notices won't arrive until Sosia starts "
      + "again. Tell the user that. The task watches the screen instead."
  }

  private func decide(_ choice: Answer) {
    answer.withLock { $0 = choice }
    saved(choice)
  }
}
