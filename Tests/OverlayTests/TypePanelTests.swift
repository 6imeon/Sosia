import AppKit
import Safety
import SwiftUI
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
    func size(_ summary: String, _ facts: [AskedFact] = []) -> CGSize {
      ConfirmPanel.size(for: ConfirmCard(summary: summary, facts: facts, button: "Send", frame: nil))
    }
    #expect(size("Send the reply to Sam").height == ConfirmPanel.height)
    // Short lines count too, and so does each thing it is about.
    let three = size("Run this script?\nbeep\nbeep\nbeep").height
    #expect(three >= 130 && size("Run this script?\nbeep\nbeep\nbeep\nbeep").height > three)
    #expect(
      size("Add it?", [AskedFact("Page", "A"), AskedFact("Text", "B")]).height
        > size("Add it?", [AskedFact("Page", "A")]).height)
    let long = size(
      "From the screen, not from you. Always ask before anything named “Finance”: never touch the Finance folder, "
        + "nor anything in it, unless I say so on the day and in so many words")
    #expect(long.width == 380 && long.height > 100)
  }

  @Test func aQuestionIsTakenApartAndNothingIsLost() {
    func parts(_ summary: String) -> ConfirmCard.Parts { ConfirmCard(summary: summary, button: "", frame: nil).parts }
    var chat = parts("New: “Is it Friday?”\nStill send “Yep” to Bob in Chat?\nNewest message: “Hi”")
    #expect(chat.before == ["New: “Is it Friday?”"] && chat.question == "Still send “Yep” to Bob in Chat?")
    #expect(chat.lines == "Newest message: “Hi”" && chat.note.isEmpty)
    chat = parts("From the screen, not from you. Tell you “Ready? Go” at six? It looks for that name.")
    #expect(chat.before == ["From the screen, not from you."])
    #expect(chat.question + " " + chat.note == "Tell you “Ready? Go” at six? It looks for that name.")
    chat = parts("Run this script?\nsay \"Really?\"\n\nbeep")
    #expect(chat.question == "Run this script?" && chat.lines == "say \"Really?\"\n\nbeep")
    #expect(parts("Remember: ask me first? No").question.hasPrefix("Remember: ask me first?"))
  }

  /// Writes questions to a folder, to look at: SOSIA_WIDGET_PICTURES=<folder>.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"] != nil))
  func pictures() throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"]))
    func card(_ summary: String, _ facts: [AskedFact] = [], _ button: String = "Allow") -> ConfirmCard {
      ConfirmCard(summary: summary, facts: facts, button: button, frame: nil)
    }
    let cards = [
      card(
        "Add to a page in Notion?",
        [AskedFact("Text", "☐ test"), AskedFact("Page", "Flat plan"), AskedFact("Where", "After “☐ Curtains”")]),
      card(
        "From the screen, not from you. Add 2 tasks in Todoist?",
        [
          AskedFact("1 of 2", ""), AskedFact("Text", "Oat milk"), AskedFact("Labels", "shop"), AskedFact("2 of 2", ""),
          AskedFact("Text", "Ring the dentist about moving Tuesday’s appointment to the week after"),
        ]),
      card("New: “Sorry, Thursday”\nStill send “Yep, see you then” to Bob in WhatsApp?", [], "Send"),
      card("Run this script?\ntell application \"Music\"\n  set sound volume to 40\nend tell", [], "Run"),
      card(
        "Tell you when Bob messages you? Sosia looks at notifications for that name. Your model gets the message too, "
          + "when you next talk to it.", [], "Keep"),
      card("Turn off the lights (3 things):\nKitchen\nHall\nBedroom\nYou asked to be asked.", [], "Do it"),
      card("Send this reply to Dana?", [], "Send"),
      card(
        "Send this to Claude Code for “Offroad World”?",
        [
          AskedFact("You said", "The deer’s feet shouldn’t slide when it walks", look: .quote),
          AskedFact("It’s called", "Foot sliding", look: .term),
          AskedFact(
            "It could be",
            "Walking speed that doesn’t match the stride. If not that, lock the foot with inverse kinematics",
            look: .guess),
          AskedFact("Where", "The deer, on the forest track"),
        ], "Send"),
      card(
        "Send this to Claude Code for “Offroad World”?",
        [
          AskedFact(
            "You said",
            "So I was driving up the hill by the river and the deer came out, and its feet were sliding along like it was on ice, "
              + "and then further on all the trees just popped out of nowhere as I got near them, which looks really bad when you "
              + "go fast. And the other thing, when I press the pedal it takes a moment before anything happens, so it feels "
              + "like the truck is asleep. The river is lovely though, leave that as it is.", look: .quote),
          AskedFact("1. Foot sliding", "", look: .term),
          AskedFact("It could be", "Walking speed that doesn’t match the stride", look: .guess),
          AskedFact("Where", "The deer, on the hill"), AskedFact("2. Pop-in", "", look: .term),
          AskedFact("It could be", "Trees drawn too late: a longer draw distance, or a fade", look: .guess),
          AskedFact("Where", "Trees, past the river"), AskedFact("3. Input lag", "", look: .term),
          AskedFact("It could be", "The pedal is smoothed too much before it reaches the engine", look: .guess),
        ], "Send"),
      ConfirmCard(
        summary: "Stop Claude Code too? What it has made stays, and you can carry on later.",
        facts: [AskedFact("At work on", "Offroad World")], button: "Stop it", cancel: "Keep working", frame: nil),
      ConfirmCard(
        summary: "Stop both jobs too? What they have made stays, and you can carry on later.",
        facts: [AskedFact("Claude Code", "Offroad World"), AskedFact("Codex", "Timer")], button: "Stop them",
        cancel: "Keep working", frame: nil),
    ]
    for (name, theme) in [("day", Theme.day), ("night", .night)] {
      let all = VStack(spacing: 18) {
        ForEach(Array(cards.enumerated()), id: \.offset) { _, one in
          let size = ConfirmPanel.size(for: one)
          ConfirmTag(card: one, theme: theme) { _ in }.frame(width: size.width, height: size.height)
        }
      }
      let host = NSHostingView(rootView: all.padding(20).background(Color(white: 0.45)))
      host.frame = CGRect(origin: .zero, size: host.fittingSize)
      host.layoutSubtreeIfNeeded()
      let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: picture)
      try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "ask-\(name).png"))
    }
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
