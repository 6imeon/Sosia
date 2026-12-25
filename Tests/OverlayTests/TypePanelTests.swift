import AppKit
import Safety
import Testing

@testable import Overlay

/// The field for typing to Sosia (plan 69), with key events made here and given straight to it.
@MainActor
@Suite struct TypePanelTests {
  private let visible = CGRect(x: 0, y: 0, width: 1440, height: 860)

  private func panel(_ draft: TypePanel.Draft = .init()) -> TypePanel {
    TypePanel(top: CGPoint(x: 720, y: 800), visible: visible, draft: draft, theme: .day)
  }

  /// A key press as the owner's keyboard makes it, or as Sosia does.
  private func key(_ code: CGKeyCode, _ text: String, ours: Bool = false) throws -> NSEvent {
    let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))
    event.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
    if ours {
      event.setIntegerValueField(.eventSourceUserData, value: SyntheticMarker.value)
    } else {
      event.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
    }
    return try #require(NSEvent(cgEvent: event))
  }

  private func field(_ panel: TypePanel) throws -> TypeField {
    try #require(panel.initialFirstResponder as? TypeField)
  }

  @Test func returnSendsAndEscapeKeepsTheWords() throws {
    let panel = panel(.init(text: " Buy milk ", pasted: ["milk"]))
    var (sent, closed) = ([String](), [TypePanel.Draft]())
    panel.onSend = { text, pasted in sent += [text] + pasted }
    panel.onClose = { draft, _ in closed.append(draft) }
    let field = try field(panel)
    field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    #expect(sent == ["Buy milk", "milk"])
    // Once sent, closing says nothing more.
    field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    #expect(closed.isEmpty)

    let other = self.panel(.init(text: "Half a thou"))
    other.onSend = { _, _ in Issue.record("sent") }
    other.onClose = { draft, byKey in
      #expect(byKey)
      closed.append(draft)
    }
    try self.field(other).doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    #expect(closed == [.init(text: "Half a thou")])
  }

  @Test func anEmptyFieldSendsNothing() throws {
    let panel = panel(.init(text: " \n"))
    panel.onSend = { _, _ in Issue.record("sent") }
    try field(panel).doCommand(by: #selector(NSResponder.insertNewline(_:)))
  }

  /// A step typing into the app behind must never write in the field, nor send it.
  @Test func sosiasOwnKeysAreNotTakenIn() throws {
    let panel = panel(.init(text: "Mine"))
    panel.onSend = { _, _ in Issue.record("sent") }
    panel.onClose = { _, _ in Issue.record("closed") }
    let field = try field(panel)
    panel.makeFirstResponder(field)
    panel.sendEvent(try key(0, "a", ours: true))
    panel.sendEvent(try key(36, "\r", ours: true))
    panel.sendEvent(try key(53, "\u{1b}", ours: true))
    #expect(panel.performKeyEquivalent(with: try key(36, "\r", ours: true)))
    #expect(field.string == "Mine")
  }

  @Test func pastedTextIsNoted() throws {
    let panel = panel()
    let field = try field(panel)
    let board = NSPasteboard(name: .init("app.sosia.tests.\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    board.setString("sam@example.com", forType: .string)
    field.insertText("Write to ", replacementRange: field.selectedRange())
    #expect(field.readSelection(from: board, type: .string))
    #expect(field.string == "Write to sam@example.com")
    #expect(field.pasted == ["sam@example.com"])
  }

  @Test func itGrowsDownwardsAndStaysOnTheScreen() throws {
    let short = panel(.init(text: "One line"))
    #expect(short.frame.height == 42 && short.frame.maxY == 800)
    let long = panel(.init(text: String(repeating: "Many words to say. ", count: 80)))
    #expect(long.frame.height == TypePanel.tallest && long.frame.maxY == 800)
    #expect(visible.contains(long.frame))
  }

  /// The Return that sends the owner's words must never answer a question (SPEC §11).
  @Test func aQuestionTakesNoKeysUntilTheFieldCloses() {
    let card = ConfirmCard(summary: "Send the reply to Sam", button: "Send", frame: nil)
    let question = ConfirmPanel(card: card, theme: .day, takesKeys: false)
    #expect(!question.canBecomeKey)
    question.takeKeys()
    #expect(question.canBecomeKey)
    question.close()
  }

  /// A click elsewhere closes the field and says no to a question that came up meanwhile, once.
  @Test func movingOnIsANoToTheQuestion() {
    let card = ConfirmCard(summary: "Send the reply to Sam", button: "Send", frame: nil)
    let question = ConfirmPanel(card: card, theme: .day, takesKeys: false)
    var answers: [Bool] = []
    question.onAnswer = { answers.append($0) }
    question.dismiss()
    question.dismiss()
    #expect(answers == [false])
    question.close()
  }

  @Test func aLongQuestionIsShownWhole() {
    let short = ConfirmPanel.questionSize("Send the reply to Sam")
    // Short lines count too.
    #expect(ConfirmPanel.questionSize("Run this script?\nbeep\nbeep\nbeep").height >= 60)
    #expect(short.height == 16)
    let long = ConfirmPanel.questionSize(
      "From the screen, not from you. Always ask before anything named “Finance”: never touch the Finance folder, "
        + "nor anything in it, unless I say so on the day and in so many words")
    #expect(long.width <= ConfirmPanel.longQuestionWidth && long.height > 40)
  }

  /// A question for somebody at work in another app never has the keyboard (plan 81).
  @Test func aQuestionAnsweredByClickNeverTakesTheKeyboard() {
    let card = ConfirmCard(summary: "Send “Yep” to Bob?", button: "Send", frame: nil, isByClick: true)
    let panel = ConfirmPanel(card: card, theme: .day)
    var answers: [Bool] = []
    panel.onAnswer = { answers.append($0) }
    #expect(!panel.canBecomeKey)
    panel.takeKeys()
    panel.dismiss()
    #expect(!panel.canBecomeKey && answers.isEmpty)
  }
}
