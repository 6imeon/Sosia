import Speaker
import Synchronization

/// The voice Sosia speaks with now, shared by the settings window and the `voice` tool, so either can change it.
nonisolated final class VoiceSetting: Sendable {
  /// Loads a voice and gives it to the speaker: at once, or from the next reply. False when Apple's voice stands in,
  /// because the one asked for isn't ready on this Mac.
  typealias Load = @Sendable (VoiceChoice, _ atOnce: Bool) async -> Bool

  private let choice: Mutex<VoiceChoice>
  private let load: Load
  /// Saves what the owner asked for by voice (named like `ReplyModeSetting.saved`).
  private let saved: @Sendable (VoiceChoice) -> Void

  init(
    _ choice: VoiceChoice = .standard, load: @escaping Load = { _, _ in true },
    saved: @escaping @Sendable (VoiceChoice) -> Void = { _ in }
  ) {
    self.choice = Mutex(choice)
    self.load = load
    self.saved = saved
  }

  var current: VoiceChoice { choice.withLock { $0 } }

  /// The settings window changed it, and has saved it: from the next reply.
  func choose(_ new: VoiceChoice) async {
    choice.withLock { $0 = new }
    _ = await load(new, false)
  }

  /// The owner asked for it by voice: it is saved, and once loaded the rest of this reply is in it. Returns what the
  /// `voice` tool tells the model.
  func ask(_ new: VoiceChoice) async -> String {
    let old = choice.withLock { choice in
      defer { choice = new }
      return choice
    }
    guard old != new else {
      let others = VoiceChoice.allCases.filter { $0 != new }.map(\.rawValue).joined(separator: ", ")
      return "ok: your voice was already \(new.title), so nothing changed. The others are \(others)"
    }
    saved(new)
    return await load(new, true)
      ? "ok: your voice is now \(new.title), and what you say next is in it. Say a few words so the owner hears it"
      : "ok: \(new.title) is chosen, but it isn't ready on this Mac, so Apple's voice speaks for now. Tell the owner"
  }
}
