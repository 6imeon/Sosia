import AppKit

// A window with a known accessibility tree, for Eyes and Hands tests (SPEC §12; docs/research/eyes-hands-safety.md
// §11). Every control writes `did:<identifier>` into the status label, which the tests read back over accessibility.
// Test only: never bundled.

final class Fixture: NSObject, NSApplicationDelegate, NSTableViewDataSource {
  let window = NSWindow(
    contentRect: NSRect(x: 200, y: 200, width: 520, height: 420), styleMask: [.titled, .closable],
    backing: .buffered, defer: false)
  let status = NSTextField(labelWithString: "ready")
  let rows = ["Alpha", "Bravo", "Charlie"]

  func applicationDidFinishLaunching(_ notification: Notification) {
    window.title = "Sosia Fixture"
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)

    let name = NSTextField(string: "")
    name.placeholderString = "Name"
    name.setAccessibilityIdentifier("fx.name")
    name.target = self
    name.action = #selector(acted(_:))
    let secureField = NSSecureTextField(string: "")
    secureField.placeholderString = "Password"
    secureField.setAccessibilityIdentifier("fx.password")
    for field in [name, secureField] { field.widthAnchor.constraint(equalToConstant: 240).isActive = true }

    let send = button("Send", "fx.send")
    let save = button("Save draft", "fx.save")
    let delete = button("Delete", "fx.delete")
    let remember = NSButton(checkboxWithTitle: "Remember me", target: self, action: #selector(acted(_:)))
    remember.setAccessibilityIdentifier("fx.remember")
    let size = NSPopUpButton(frame: .zero, pullsDown: false)
    size.addItems(withTitles: ["Small", "Medium", "Large"])
    size.setAccessibilityIdentifier("fx.size")
    size.target = self
    size.action = #selector(acted(_:))
    let unlabelled = NSButton(
      image: NSImage(systemSymbolName: "star", accessibilityDescription: nil) ?? NSImage(), target: self,
      action: #selector(acted(_:)))
    unlabelled.setAccessibilityIdentifier("fx.unlabelled")
    unlabelled.setAccessibilityLabel("")

    let table = NSTableView()
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
    column.title = "Name"
    table.addTableColumn(column)
    table.dataSource = self
    table.setAccessibilityIdentifier("fx.table")
    table.target = self
    table.action = #selector(acted(_:))
    let scroll = NSScrollView()
    scroll.documentView = table
    scroll.heightAnchor.constraint(equalToConstant: 90).isActive = true
    scroll.widthAnchor.constraint(equalToConstant: 240).isActive = true
    NotificationCenter.default.addObserver(
      self, selector: #selector(selectionChanged), name: NSTableView.selectionDidChangeNotification, object: table)

    status.setAccessibilityIdentifier("fx.status")

    let buttons = NSStackView(views: [send, save, delete, unlabelled])
    for view in [name, secureField, buttons, remember, size, scroll, status] { stack.addArrangedSubview(view) }
    window.contentView = stack
    window.center()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
  }

  private func button(_ title: String, _ identifier: String) -> NSButton {
    let button = NSButton(title: title, target: self, action: #selector(acted(_:)))
    button.setAccessibilityIdentifier(identifier)
    return button
  }

  @objc func acted(_ sender: NSView) {
    status.stringValue = "did:\(sender.accessibilityIdentifier())"
  }

  @objc func selectionChanged() {
    status.stringValue = "did:fx.table"
  }

  func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

  func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? { rows[row] }
}

let app = NSApplication.shared
let fixture = Fixture()
app.delegate = fixture
app.setActivationPolicy(.regular)
app.run()
