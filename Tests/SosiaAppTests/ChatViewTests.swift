import AXKit
import CoreGraphics
import Eyes
import Foundation
import Hands
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// A chat's lines from their texts, 40 points apart from `top`.
private func chat(_ texts: [String], draft: String? = "Yep", top: CGFloat = 100) -> ChatView {
  ChatView(
    lines: texts.enumerated().compactMap { index, text in
      ChatView.line(text, CGRect(x: 300, y: top + CGFloat(index) * 40, width: 200, height: 20))
    }, draft: draft)
}

/// What is new in a chat since the owner was asked (plan 80).
@Suite struct ChatChangeTests {
  let friday = chat(["Dana", "Lunch?", "Can you do Friday?"])

  @Test func nothingNewIsNothing() {
    #expect(friday.change(to: friday).isNothing)
    #expect(friday.newest == "Can you do Friday?")
  }

  @Test func aNewMessageAnEditAndASecondOfTheSameAreNew() {
    let said = chat(["Dana", "Lunch?", "Can you do Friday?", "Sorry, meant Thursday"])
    #expect(friday.change(to: said).new == ["Sorry, meant Thursday"])
    #expect(friday.change(to: chat(["Dana", "Lunch?", "Can you do Thursday?"])).new == ["Can you do Thursday?"])
    let ok = chat(["Dana", "ok"])
    #expect(ok.change(to: chat(["Dana", "ok", "ok"])).new == ["ok"])
    // The first one scrolled out of view as the second came in.
    #expect(chat(["ok", "a", "b"]).change(to: chat(["a", "b", "ok"])).new == ["ok"])
  }

  @Test func aMessageTakenBackMoves() {
    let change = friday.change(to: chat(["Dana", "Lunch?"]))
    #expect(change.isMoved)
    #expect(change.new.isEmpty)
  }

  /// Words that begin as a receipt does, and times within a message, are the message (plan 80's review).
  @Test func realMessagesAreNotTakenForReceiptsOrTimes() {
    for text in ["Sent 50 to the wrong account", "Read yesterday's note first", "Delivered 3 boxes"] {
      #expect(chat(["Dana", "Hi"]).change(to: chat(["Dana", "Hi", text])).new == [text])
    }
    let half7 = chat(["Dana", "Dinner Friday, 7:30"])
    #expect(half7.newest == "Dinner Friday, 7:30")
    #expect(half7.change(to: chat(["Dana", "Dinner Friday, 8:30"])).new == ["Dinner Friday, 8:30"])
    #expect(chat(["When?", "6:30"]).change(to: chat(["When?", "7:30"])).new == ["7:30"])
    // Each message with its own time under it.
    let when = chat(["When?", "10:30"])
    #expect(when.change(to: chat(["When?", "10:30", "6:30", "10:32"])).new == ["6:30", "10:32"])
    #expect(when.change(to: chat(["When?", "10:30", "Seven", "10:32"])).new == ["Seven"])
  }

  /// An edit that makes the next message move down, and another chat that ends in the same word a little lower.
  @Test func whatMovesDownHidesNothing() {
    func at(_ y: CGFloat, _ text: String) -> ChatView.Line {
      ChatView.Line(text: text, frame: CGRect(x: 300, y: y, width: 200, height: 20))
    }
    let before = ChatView(lines: [at(100, "Dana"), at(140, "Friday?"), at(180, "ok")])
    let edited = ChatView(lines: [at(100, "Dana"), at(140, "Thursday, if that suits you?"), at(200, "ok")])
    #expect(before.change(to: edited).new == ["Thursday, if that suits you?"])
    let other = ChatView(lines: [at(100, "Robin"), at(140, "Did you see the match?"), at(200, "ok")])
    #expect(before.change(to: other).new.contains("Robin"))
  }

  @Test func aChatThatStopsBeingReadIsLostNotAnother() {
    #expect(friday.change(to: chat([])) == ChatView.Change(isLost: true))
  }

  @Test func anotherChatIsElsewhere() {
    let change = friday.change(to: chat(["Football", "Who's bringing the ball?"]))
    #expect(change.isElsewhere)
    #expect(change.new == ["Who's bringing the ball?"])
  }

  /// The same buttons in both don't make it the same chat.
  @Test func buttonsDontMakeItTheSameChat() {
    var (here, there) = (friday, chat(["Football", "Who's bringing the ball?"]))
    let call = ChatView.Line(text: "Video call", frame: CGRect(x: 500, y: 90, width: 30, height: 20), isControl: true)
    here.lines.insert(call, at: 0)
    there.lines.insert(call, at: 0)
    #expect(here.change(to: there).isElsewhere)
  }

  @Test func theDraftChangedIsRewritten() {
    var now = friday
    now.draft = "Nope"
    #expect(friday.change(to: now) == ChatView.Change(isRewritten: true))
    // One Sosia hadn't written yet says nothing.
    var before = friday
    before.draft = nil
    #expect(before.change(to: now).isNothing)
  }

  @Test func typingReceiptsAndTimesAreNotMessages() {
    let before = chat(["Dana", "online", "Can you do Friday?", "10:31"])
    let after = chat(["Dana", "typing…", "Can you do Friday?", "10:31", "Read 10:33", "Delivered"])
    #expect(before.change(to: after).isNothing)
    #expect(chat(["Dana", "Hi, 10:31, Sent"]).change(to: chat(["Dana", "Hi, 10:31, Read"])).isNothing)
    #expect(chat(["Hi", "2 min ago"]).change(to: chat(["Hi", "3 min ago"])).isNothing)
  }

  @Test func aDayOrATimeAloneCanBeTheMessage() {
    #expect(friday.change(to: chat(["Dana", "Lunch?", "Can you do Friday?", "Thursday"])).new == ["Thursday"])
    let when = chat(["Dana", "What time?"])
    #expect(when.change(to: chat(["Dana", "What time?", "6:30"])).new == ["6:30"])
  }

  /// Scrolled back a little: older ones come in above, and what was there moves down. The name stays.
  @Test func olderOnesScrolledInAreNotNew() {
    func at(_ y: CGFloat, _ text: String) -> ChatView.Line {
      ChatView.Line(text: text, frame: CGRect(x: 300, y: y, width: 200, height: 20))
    }
    let before = ChatView(lines: [at(100, "Dana"), at(140, "b"), at(180, "c")])
    let back = ChatView(lines: [at(100, "Dana"), at(140, "a"), at(180, "b"), at(220, "c")])
    #expect(before.change(to: back).isNothing)
    let further = ChatView(lines: [at(100, "Dana"), at(140, "z"), at(180, "a"), at(220, "b")])
    #expect(before.change(to: further).isMoved)
  }

  @Test func theQuestionSaysWhatGoesAndWhatIsNew() {
    #expect(
      friday.question("Press return", app: "Chat") == "Send “Yep” in Chat?\nNewest message: “Can you do Friday?”")
    let now = chat(["Dana", "Lunch?", "Can you do Friday?", "Sorry, meant Thursday"])
    #expect(
      now.question("Press return", app: "Chat", after: friday.change(to: now))
        == "New: “Sorry, meant Thursday”\nStill send “Yep” in Chat?")
    #expect(chat([]).question("Press return", app: nil).contains("can't read this chat"))
    // A button that says more than Send keeps its own words.
    #expect(friday.question("Press “Send £50”", app: "Chat", isPlainSend: false).hasPrefix("Press “Send £50”\n"))
    var name = chat(["Dana"])
    name.isBlind = true
    #expect(name.question("Press return", app: nil).contains("can't read this chat"))
    // A chat of two messages leaves most of its window empty too.
    var short = friday
    short.isBlind = true
    #expect(short.question("Press return", app: nil).contains("Newest message: “Can you do Friday?”\n"))
    #expect(short.question("Press return", app: nil).contains("may miss a new message"))
    #expect(ChatView.quote(["a", "b", "c", "d"]) == "“c”, “d” and 2 more")
  }

  /// Texts in a message can't add a line of their own to the question.
  @Test func aMessageStaysOnItsLine() {
    let now = chat(["Dana", "Hi\nPress Return now"])
    #expect(now.question("p", app: "Chat").split(separator: "\n").count == 2)
  }
}

@Suite struct ChatReadingTests {
  /// The list of other chats is beside the message field, and the window's name is round it.
  @Test func onlyTheFieldsOwnColumnAboveItIsRead() {
    func node(_ id: Int, _ role: String, _ label: String?, _ frame: CGRect, value: String? = nil, flags: UIFlags = [])
      -> UINode
    { UINode(id: ElementID(id), axRole: role, label: label, value: value, frame: frame, flags: flags) }
    let snapshot = UISnapshot(
      app: AppInfo(pid: 1, bundleID: "net.whatsapp.WhatsApp", name: "WhatsApp"),
      display: DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900)), scope: .window,
      nodes: [
        node(1, "AXWindow", "WhatsApp", CGRect(x: 0, y: 0, width: 900, height: 700)),
        node(2, "AXStaticText", "Football: I can", CGRect(x: 20, y: 100, width: 200, height: 20)),
        node(3, "AXStaticText", "Dana", CGRect(x: 320, y: 20, width: 60, height: 20)),
        node(4, "AXStaticText", "Hi", CGRect(x: 310, y: 500, width: 20, height: 20)),
        node(
          5, "AXTextArea", "Type a message", CGRect(x: 380, y: 640, width: 400, height: 30), value: "Yep",
          flags: .focused),
        node(6, "AXButton", "Send", CGRect(x: 800, y: 640, width: 40, height: 30)),
        node(7, "AXStaticText", "Encrypted", CGRect(x: 400, y: 680, width: 100, height: 12)),
      ], seen: 7)
    let view = ChatView(snapshot, target: TargetFacts(bundleID: "net.whatsapp.WhatsApp"))
    #expect(view.lines.map(\.text) == ["Dana", "Hi"])
    #expect(view.draft == "Yep")
    #expect(view.isChat && !view.isBlind)
  }
}

@Suite struct SendingRuleTests {
  private func action(_ kind: ActionKind, _ role: String, _ label: String, _ bundle: String? = nil) -> ProposedAction {
    ProposedAction(kind, target: TargetFacts(bundleID: bundle, role: role, label: label), because: .user)
  }

  @Test func whatSendsAMessage() {
    let back = ActionKind.key(KeyChord("return"))
    #expect(RiskRules.sendsMessage(action(back, "AXTextArea", "Message")))
    #expect(RiskRules.sendsMessage(action(back, "AXTextArea", "x", "com.apple.MobileSMS")))
    #expect(RiskRules.sendsMessage(action(.element(verb: "press"), "AXButton", "Send")))
    #expect(RiskRules.sendsMessage(action(.click(count: 1, button: "left"), "AXButton", "Send")))
    #expect(RiskRules.sendsMessage(action(.type("Yep\n"), "AXTextArea", "Message")))
    #expect(RiskRules.sendsMessage(action(.key(KeyChord("return", [.cmd])), "AXTextArea", "Body")))
    #expect(!RiskRules.sendsMessage(action(.type("Yep"), "AXTextArea", "Message")))
    #expect(!RiskRules.sendsMessage(action(back, "AXTextArea", "x", "com.apple.Terminal")))
    #expect(!RiskRules.sendsMessage(action(.key(KeyChord("return", [.cmd])), "AXTextArea", "x", "com.apple.Terminal")))
    #expect(!RiskRules.sendsMessage(action(.element(verb: "press"), "AXButton", "Delete")))
    // A new line would send it as it is typed, with no last look. In the middle of a mail it is a paragraph.
    #expect(RiskRules.sendsAsTyped(action(.type("Yep\n"), "AXTextArea", "Message")))
    #expect(RiskRules.sendsAsTyped(action(.type("a\nb"), "AXTextArea", "x", "net.whatsapp.WhatsApp")))
    #expect(!RiskRules.sendsAsTyped(action(.type("a\nb"), "AXTextArea", "Message Body")))
    #expect(!RiskRules.sendsAsTyped(action(.type("ls\n"), "AXTextArea", "x", "com.apple.Terminal")))
    #expect(RiskRules.isPlainSend(action(back, "AXTextArea", "Message")))
    #expect(RiskRules.isPlainSend(action(.element(verb: "press"), "AXButton", "Send")))
    #expect(!RiskRules.isPlainSend(action(.element(verb: "press"), "AXButton", "Send £50")))
    #expect(!RiskRules.isPlainSend(action(.key(KeyChord("return", [.cmd])), "AXTextArea", "Body")))
    #expect(RiskRules.writesMessage(action(.type("Yep"), "AXTextArea", "Message")))
    #expect(!RiskRules.writesMessage(action(.type("Dana"), "AXTextField", "Search", "net.whatsapp.WhatsApp")))
  }
}

/// The gate itself: what is sent, and after how many questions.
@Suite(.timeLimit(.minutes(1))) struct SendGateTests {
  /// A window whose messages are the next of `views` at each look, the last one from then on. Nil: it can't be read.
  private nonisolated final class Window: Sendable {
    let views: Mutex<[[String]?]>
    init(_ views: [[String]?]) { self.views = Mutex(views) }

    func look() -> UISnapshot? {
      let texts = views.withLock { $0.count > 1 ? $0.removeFirst() : $0.first ?? nil }
      guard let texts else { return nil }
      let field = UINode(
        id: ElementID(1), axRole: "AXTextArea", label: "Message", value: "Yep",
        frame: CGRect(x: 300, y: 600, width: 300, height: 30), flags: .focused)
      return UISnapshot(
        app: AppInfo(pid: 1, bundleID: nil, name: "Chat"),
        display: DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900)), scope: .window,
        nodes: [field]
          + texts.enumerated().map { index, text in
            UINode(
              id: ElementID(index + 2), axRole: "AXStaticText", label: text,
              frame: CGRect(x: 320, y: 500 + CGFloat(index) * 25, width: 200, height: 20))
          }, seen: 5)
    }
  }

  private static func step(_ kind: ActionKind, _ seen: Seen) -> SosiaToolHost.Step {
    SosiaToolHost.Step(
      tool: "key", action: nil, kind: kind,
      facts: TargetFacts(appName: "Chat", role: "AXTextArea", label: "Message"), because: .user, hashParts: ["x"]
    ) { () throws(HandsError) in
      seen.add("run")
      return StepResult(via: .ax, changed: true, elapsed: .milliseconds(1))
    }
  }

  private static let back = ActionKind.key(KeyChord("return"))
  private static let friday = ["Dana", "Friday?"]
  private static let thursday = ["Dana", "Friday?", "Sorry, Thursday"]

  @Test func anUnchangedChatAsksOnce() async {
    let window = Window([Self.friday])
    let rig = HostRig(answer: .confirmed, peek: { _ in window.look() })
    _ = await rig.host.perform(Self.step(Self.back, rig.seen), approved: false)
    #expect(rig.asked.list.withLock { $0.map(\.summary) } == ["Send “Yep” in Chat?\nNewest message: “Friday?”"])
    #expect(rig.seen.all.contains("run"))
  }

  @Test func aNewMessageAsksAgainBeforeAnythingIsSent() async {
    let window = Window([Self.friday, Self.thursday])
    let rig = HostRig(answer: .confirmed, peek: { _ in window.look() })
    _ = await rig.host.perform(Self.step(Self.back, rig.seen), approved: false)
    #expect(rig.asked.list.withLock { $0.count } == 2)
    #expect(rig.asked.list.withLock { $0.last?.summary } == "New: “Sorry, Thursday”\nStill send “Yep” in Chat?")
    #expect(rig.seen.all.last { $0 == "ask" || $0 == "run" } == "run")
  }

  @Test func aSecondNoSendsNothingAndTellsTheModelWhatIsNew() async {
    // The rig gives one answer to every question, so the yes here is the one `ask_confirm` already had.
    let window = Window([Self.thursday])
    let rig = HostRig(answer: .cancelled, peek: { _ in window.look() })
    var step = Self.step(Self.back, rig.seen)
    step.chat = Window([Self.friday]).look().map { ChatView($0, target: step.facts) }
    let result = await rig.host.perform(step, approved: true)
    #expect(!rig.seen.all.contains("run"))
    #expect(result.firstText?.hasPrefix("cancelled_by_user") == true)
    #expect(result.firstText?.contains("“Sorry, Thursday”") == true)
  }

  @Test func aChatThatNeverRestsIsHandedOver() async {
    let window = Window((0..<20).map { ["Dana", "message number \($0)"] })
    let rig = HostRig(answer: .confirmed, peek: { _ in window.look() })
    let result = await rig.host.perform(Self.step(Self.back, rig.seen), approved: false)
    #expect(!rig.seen.all.contains("run"))
    #expect(result.firstText?.hasPrefix("chat_changing") == true)
    #expect(rig.asked.list.withLock { $0.count } == 1 + SosiaToolHost.sendQuestions)
  }

  @Test func aChatThatCantBeReadSaysSoAndAsksOnce() async {
    let window = Window([nil])
    let rig = HostRig(answer: .confirmed, peek: { _ in window.look() })
    _ = await rig.host.perform(Self.step(Self.back, rig.seen), approved: false)
    #expect(rig.asked.list.withLock { $0.count } == 1)
    #expect(rig.asked.list.withLock { $0.first?.summary.contains("can't read this chat") } == true)
    #expect(rig.seen.all.contains("run"))
  }

  /// The yes to the last question still counts, when the chat is quiet after it.
  @Test func theLastYesIsFollowedByALook() async {
    let changing = (0...SosiaToolHost.sendQuestions).map { ["Dana", "message number \($0)"] }
    let window = Window(changing)
    let rig = HostRig(answer: .confirmed, peek: { _ in window.look() })
    _ = await rig.host.perform(Self.step(Self.back, rig.seen), approved: false)
    #expect(rig.asked.list.withLock { $0.count } == 1 + SosiaToolHost.sendQuestions)
    #expect(rig.seen.all.contains("run"))
  }

  /// What came while the model thought was never seen by it, though it was there before Sosia began to write.
  @Test func whatCameWhileTheModelThoughtIsNew() async throws {
    let window = Window([Self.friday, Self.thursday])
    let rig = HostRig(
      answer: .cancelled, approvals: Approvals([.messages: .justDoIt]), peek: { _ in window.look() })
    var shown = try #require(Window([Self.friday]).look())
    shown.app.pid = 7
    await rig.host.keepLookedAt(shown)
    for kind in [ActionKind.type("Yep"), Self.back] {
      var step = Self.step(kind, rig.seen)
      step.app = shown.app
      _ = await rig.host.perform(step, approved: false)
    }
    #expect(rig.asked.list.withLock { $0.last?.summary.contains("New: “Sorry, Thursday”") } == true)
    #expect(rig.seen.all.filter { $0 == "run" }.count == 1)
    // After the no, a new reply is written on a new look: nothing is asked about Thursday again.
    await rig.host.keepLookedAt(shown)
    for kind in [ActionKind.type("Thursday works"), Self.back] {
      var step = Self.step(kind, rig.seen)
      step.app = shown.app
      _ = await rig.host.perform(step, approved: false)
    }
    #expect(rig.asked.list.withLock { $0.count } == 1)
  }

  @Test func messagesLetThroughStillAskWhenTheChatChanged() async {
    let through = Approvals([.messages: .justDoIt])
    for (views, asks) in [([Self.friday], 0), ([Self.friday, Self.thursday], 1)] {
      let window = Window(views)
      let rig = HostRig(answer: .confirmed, approvals: through, peek: { _ in window.look() })
      _ = await rig.host.perform(Self.step(.type("Yep"), rig.seen), approved: false)
      _ = await rig.host.perform(Self.step(Self.back, rig.seen), approved: false)
      #expect(rig.asked.list.withLock { $0.count } == asks)
      #expect(rig.seen.all.filter { $0 == "run" }.count == 2)
    }
  }
}
