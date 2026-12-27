import AXKit
import ApplicationServices
import Safety

/// Long text goes in as one paste (plan 100): a letter takes about 7 ms to type, so a page of it took half a minute.
public enum LongText {
  /// Shorter text is typed: that takes little over a second, and leaves the clipboard alone.
  static let from = 200

  /// Only where a paste is surely text: a text field, but not in a terminal, where it could run commands.
  static func isPasted(_ text: String, into field: TargetFacts) -> Bool {
    text.count > from && !field.isSecure && fields.contains(field.role ?? "") && !isTerminal(field)
  }

  private static let fields: Set<String> = ["AXTextArea", "AXTextField", "AXSearchField", "AXComboBox"]

  /// A terminal app, or the terminal inside an editor, whose field is named "Terminal 1, zsh".
  private static func isTerminal(_ field: TargetFacts) -> Bool {
    RiskTables.terminals.contains(field.bundleID ?? "")
      || field.names.contains { $0.lowercased().hasPrefix("terminal") }
  }

  enum Outcome: Equatable {
    /// The field holds all of it.
    case whole
    /// It was read, but the field can't be read back, or shows something else.
    case unsure
    /// Nothing took it, and the field is as it was: it can still be typed.
    case refused
  }

  /// `before` and `after` are what the field held; nil when it can't be read.
  static func outcome(of text: String, before: String?, after: String?, wasRead: Bool) -> Outcome {
    guard let after else { return .unsure }
    // Whether it was there already says nothing, so it must be there once more than before.
    if count(text, in: after) > count(text, in: before ?? "") { return .whole }
    return !wasRead && after == before ? .refused : .unsure
  }

  /// How often `text` is there, whatever its spaces and line ends became.
  private static func count(_ text: String, in field: String) -> Int {
    func bare(_ text: String) -> String { String(text.filter { !$0.isWhitespace }) }
    let words = bare(text)
    return words.isEmpty ? 0 : bare(field).ranges(of: words).count
  }

  static let unsure = "pasted, but Sosia can't see all of it in the field: check that it is there, once and whole"
}

extension Hands {
  /// Pastes `text` into the field with the keyboard, and reads the field back.
  func paste(_ text: String, in app: AppInfo, check: HaltCheck) async throws -> LongText.Outcome {
    let before = await fieldText(in: app)
    var clipboard = BorrowedClipboard(pasteboard)
    let wasRead: Bool
    do {
      wasRead = try await clipboard.paste(text) {
        try await synth.keys([KeyChord("v", [.cmd])], gap: .zero, check: check)
      }
    } catch {
      await clipboard.giveBack()
      throw error
    }
    await clipboard.giveBack()
    var outcome = LongText.Outcome.unsure
    for look in 0..<8 {
      if look > 0 { try await Task.sleep(for: .milliseconds(40)) }
      outcome = LongText.outcome(of: text, before: before, after: await fieldText(in: app), wasRead: wasRead)
      if outcome == .whole { break }
    }
    try check()
    return outcome
  }

  private func fieldText(in app: AppInfo) async -> String? {
    await ax.run { _ in
      guard let field = AXRead.element(AXRead.app(app.pid), kAXFocusedUIElementAttribute),
        !AXRead.isSecure(
          role: AXRead.string(AXRead.copy(field, kAXRoleAttribute)),
          subrole: AXRead.string(AXRead.copy(field, kAXSubroleAttribute)))
      else { return nil }
      return AXRead.string(AXRead.copy(field, kAXValueAttribute))
    }
  }
}
