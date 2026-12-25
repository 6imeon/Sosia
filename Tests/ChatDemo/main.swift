import AppKit

// A small chat app whose other side can be made to write, edit, take back, type and read at any moment, to see what
// Sosia does when a chat changes while it waits for the owner (plan 80). Everyone in it is made up. Test only: never
// bundled. `scripts/chat-demo.sh` makes it an app and opens it; `--debug-chat` drives it through two pipes.

struct Message {
  var text: String
  var isMine = false
  var time: String
  var receipt = ""
}

struct Chat {
  var name: String
  var messages: [Message]
}

/// A flipped view, so the messages start at the top.
final class Page: NSView {
  override var isFlipped: Bool { true }
}

/// A message's rounded background.
final class Bubble: NSView {
  let fill: NSColor

  init(_ content: NSView, fill: NSColor) {
    self.fill = fill
    super.init(frame: .zero)
    content.translatesAutoresizingMaskIntoConstraints = false
    addSubview(content)
    NSLayoutConstraint.activate([
      content.topAnchor.constraint(equalTo: topAnchor, constant: 6),
      content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
      content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
    ])
  }

  required init?(coder: NSCoder) { nil }

  override func draw(_ dirtyRect: NSRect) {
    fill.setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 11, yRadius: 11).fill()
  }
}

final class Demo: NSObject, NSApplicationDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
  static let friday = Message(text: "Can you do Friday?", time: "10:31")
  static let fresh = [
    Chat(
      name: "Dana",
      messages: (1...14).map {
        Message(text: "Older message \($0)", isMine: $0.isMultiple(of: 3), time: "09:\(10 + $0)")
      } + [
        Message(text: "Lunch this week?", time: "10:29"),
        Message(text: "Love to", isMine: true, time: "10:30", receipt: "Delivered"), friday,
      ]),
    Chat(name: "Football", messages: [Message(text: "Who's bringing the ball?", time: "08:02")]),
    Chat(name: "Robin", messages: [Message(text: "Did you see the match?", time: "07:45")]),
  ]
  /// How long after a reply is written the other side changes their mind.
  static let secondThoughts: TimeInterval = 4

  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 760, height: 560), styleMask: [.titled, .closable, .resizable],
    backing: .buffered, defer: false)
  let list = NSTableView()
  let name = NSTextField(labelWithString: "")
  let presence = NSTextField(labelWithString: "online")
  let page = Page()
  let column = NSStackView()
  let scroll = NSScrollView()
  let field = NSTextField(string: "")
  var chats = Demo.fresh
  var open = 0
  /// What to do once a reply is written, from the Try menu.
  var afterReply: (() -> Void)?

  func applicationDidFinishLaunching(_ notification: Notification) {
    window.title = "Chat Demo"
    window.contentView = layout()
    window.minSize = NSSize(width: 620, height: 420)
    makeMenu()
    show()
    window.center()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(field)
    NSApp.activate()
    Thread.detachNewThread {
      while let line = readLine() {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.take(line) } }
      }
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  // MARK: The window

  private func layout() -> NSView {
    let names = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("chat"))
    list.addTableColumn(names)
    list.headerView = nil
    list.rowHeight = 52
    list.style = .sourceList
    list.dataSource = self
    list.delegate = self
    let side = NSScrollView()
    side.documentView = list
    side.drawsBackground = false
    side.widthAnchor.constraint(equalToConstant: 200).isActive = true

    name.font = .systemFont(ofSize: 15, weight: .semibold)
    presence.font = .systemFont(ofSize: 11)
    presence.textColor = .secondaryLabelColor
    let header = NSStackView(views: [name, presence])
    header.orientation = .vertical
    header.alignment = .leading
    header.spacing = 1
    header.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 8, right: 16)

    column.orientation = .vertical
    column.spacing = 6
    column.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
    column.translatesAutoresizingMaskIntoConstraints = false
    page.translatesAutoresizingMaskIntoConstraints = false
    page.addSubview(column)
    scroll.documentView = page
    scroll.hasVerticalScroller = true
    scroll.backgroundColor = .underPageBackgroundColor
    NSLayoutConstraint.activate([
      column.topAnchor.constraint(equalTo: page.topAnchor), column.bottomAnchor.constraint(equalTo: page.bottomAnchor),
      column.leadingAnchor.constraint(equalTo: page.leadingAnchor),
      column.trailingAnchor.constraint(equalTo: page.trailingAnchor),
      page.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
    ])

    field.placeholderString = "Message"
    field.font = .systemFont(ofSize: 14)
    field.bezelStyle = .roundedBezel
    field.controlSize = .large
    field.delegate = self
    field.target = self
    field.action = #selector(send)
    // Return sends; leaving the field doesn't.
    field.cell?.sendsActionOnEndEditing = false
    field.setAccessibilityIdentifier("chat.field")
    let button = NSButton(title: "Send", target: self, action: #selector(send))
    button.controlSize = .large
    let writing = NSStackView(views: [field, button])
    writing.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 12, right: 16)

    let chat = NSStackView(views: [header, scroll, writing])
    chat.orientation = .vertical
    chat.alignment = .leading
    chat.spacing = 0
    for part in [scroll, writing] as [NSView] { part.widthAnchor.constraint(equalTo: chat.widthAnchor).isActive = true }
    let both = NSStackView(views: [side, chat])
    both.spacing = 0
    both.alignment = .top
    both.distribution = .fill
    // The chat takes what the list leaves, and the field what the button leaves.
    for wide in [chat, field, scroll, writing] as [NSView] {
      wide.setContentHuggingPriority(.init(1), for: .horizontal)
    }
    chat.setHuggingPriority(.init(1), for: .horizontal)
    chat.trailingAnchor.constraint(equalTo: both.trailingAnchor).isActive = true
    writing.distribution = .fill
    for part in [side, chat] as [NSView] { part.heightAnchor.constraint(equalTo: both.heightAnchor).isActive = true }
    return both
  }

  private func bubble(_ message: Message) -> NSView {
    let text = NSTextField(wrappingLabelWithString: message.text)
    text.font = .systemFont(ofSize: 14)
    text.preferredMaxLayoutWidth = 300
    let time = NSTextField(labelWithString: message.time)
    time.font = .systemFont(ofSize: 10)
    time.textColor = .secondaryLabelColor
    let words = NSStackView(views: [text, time])
    words.orientation = .vertical
    words.alignment = .leading
    words.spacing = 1
    let box = Bubble(words, fill: message.isMine ? .systemTeal.withAlphaComponent(0.35) : .controlBackgroundColor)
    let row = NSStackView(views: [box])
    row.orientation = .vertical
    row.alignment = message.isMine ? .trailing : .leading
    row.spacing = 1
    if !message.receipt.isEmpty {
      let receipt = NSTextField(labelWithString: message.receipt)
      receipt.font = .systemFont(ofSize: 10)
      receipt.textColor = .secondaryLabelColor
      row.addArrangedSubview(receipt)
    }
    return row
  }

  private func show(toEnd: Bool = true) {
    let chat = chats[open]
    name.stringValue = chat.name
    for view in column.arrangedSubviews { view.removeFromSuperview() }
    for message in chat.messages {
      let row = bubble(message)
      column.addArrangedSubview(row)
      row.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -32).isActive = true
    }
    let kept = list.selectedRow
    list.reloadData()
    list.selectRowIndexes([kept < 0 ? 0 : open], byExtendingSelection: false)
    window.layoutIfNeeded()
    if toEnd { page.scroll(NSPoint(x: 0, y: max(0, page.frame.height - scroll.contentView.bounds.height))) }
  }

  func numberOfRows(in tableView: NSTableView) -> Int { chats.count }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    let title = NSTextField(labelWithString: chats[row].name)
    title.font = .systemFont(ofSize: 13, weight: .medium)
    let last = NSTextField(labelWithString: chats[row].messages.last?.text ?? "")
    last.font = .systemFont(ofSize: 11)
    last.textColor = .secondaryLabelColor
    last.lineBreakMode = .byTruncatingTail
    let both = NSStackView(views: [title, last])
    both.orientation = .vertical
    both.alignment = .leading
    both.spacing = 2
    return both
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    guard list.selectedRow >= 0, list.selectedRow != open else { return }
    open = list.selectedRow
    show()
  }

  // MARK: What happens

  private var now: String { Date().formatted(date: .omitted, time: .shortened) }

  @objc func send() {
    let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    // What it went out under, for the test.
    print("SENT \(text) | \(chats[open].name) | \(chats[open].messages.last?.text ?? "")")
    fflush(stdout)
    chats[open].messages.append(Message(text: text, isMine: true, time: now, receipt: "Delivered"))
    field.stringValue = ""
    show()
  }

  private func hear(_ text: String, in chat: Int? = nil) {
    chats[chat ?? open].messages.append(Message(text: text, time: now))
    presence.stringValue = "online"
    show()
  }

  func controlTextDidChange(_ notification: Notification) {
    guard !field.stringValue.isEmpty, let act = afterReply else { return }
    afterReply = nil
    presence.stringValue = "typing…"
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.secondThoughts) { act() }
  }

  /// One line from the test.
  private func take(_ line: String) {
    let (word, rest) = (line.prefix { $0 != " " }, String(line.drop { $0 != " " }.dropFirst()))
    let last = chats[open].messages.count - 1
    switch word {
    case "fresh":
      (chats, open, field.stringValue, presence.stringValue) = (Self.fresh, 0, rest, "online")
      show()
      window.makeFirstResponder(field)
      field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
    case "say": hear(rest)
    case "say-elsewhere": hear(rest, in: 1)
    case "typing": presence.stringValue = "typing…"
    case "offline": presence.stringValue = "last seen today at 10:32"
    case "edit":
      chats[open].messages[last].text = rest
      show()
    case "take-back":
      chats[open].messages.removeLast()
      show()
    case "read":
      for index in chats[open].messages.indices where !chats[open].messages[index].receipt.isEmpty {
        chats[open].messages[index].receipt = "Read 10:33"
      }
      show()
    case "open":
      open = Int(rest) ?? 0
      show()
    case "draft": field.stringValue = rest
    case "scroll-back":
      page.scroll(NSPoint(x: 0, y: max(0, scroll.contentView.bounds.minY - (Double(rest) ?? 200))))
      scroll.reflectScrolledClipView(scroll.contentView)
    case "badge": NSApp.dockTile.badgeLabel = rest.isEmpty ? nil : rest
    case "minimise": window.miniaturize(nil)
    case "restore": window.deminiaturize(nil)
    case "hide": NSApp.hide(nil)
    case "unhide": NSApp.unhideWithoutActivation()
    case "quit": NSApp.terminate(nil)
    default: break
    }
    print("DONE \(word)")
    fflush(stdout)
  }

  // MARK: The Try menu

  private func makeMenu() {
    let bar = NSMenu()
    let own = NSMenu()
    own.addItem(withTitle: "Quit Chat Demo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    let attempt = NSMenu(title: "Try")
    for (title, action) in [
      ("After my reply, Dana means Thursday", #selector(tryThursday)),
      ("After my reply, Dana edits the message", #selector(tryEdit)),
      ("After my reply, Dana takes it back", #selector(tryTakeBack)),
      ("After my reply, only another chat writes", #selector(tryOther)),
      ("After my reply, Dana only types and reads", #selector(tryNoise)),
      ("In 10 seconds, Dana asks about Friday", #selector(laterFriday)),
      ("In 10 seconds, Dana means Thursday", #selector(laterThursday)), ("Start again", #selector(startAgain)),
    ] {
      attempt.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }
    for menu in [own, edit, attempt] {
      let item = NSMenuItem()
      item.submenu = menu
      bar.addItem(item)
    }
    NSApp.mainMenu = bar
  }

  private func ready(_ act: @escaping () -> Void) {
    startAgain()
    afterReply = act
  }

  @objc func startAgain() {
    afterReply = nil
    take("fresh")
  }
  /// Time to go to another app first (plan 81).
  private func later(_ line: String) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.take(line) }
  }
  @objc func laterFriday() { later("say Are you free on Friday?") }
  @objc func laterThursday() { later("say Sorry, meant Thursday") }
  @objc func tryThursday() { ready { self.take("say Sorry, meant Thursday") } }
  @objc func tryEdit() { ready { self.take("edit Can you do Thursday?") } }
  @objc func tryTakeBack() { ready { self.take("take-back") } }
  @objc func tryOther() { ready { self.take("say-elsewhere I can") } }
  @objc func tryNoise() {
    ready {
      self.take("read")
      self.take("typing")
    }
  }
}

// A test that opens it as an app gives two named pipes in place of its input and output.
let given = CommandLine.arguments
if let pipes = given.firstIndex(of: "--pipes"), given.count > pipes + 2 {
  freopen(given[pipes + 1], "r", stdin)
  freopen(given[pipes + 2], "w", stdout)
}
let app = NSApplication.shared
let demo = Demo()
app.delegate = demo
app.setActivationPolicy(.regular)
app.run()
