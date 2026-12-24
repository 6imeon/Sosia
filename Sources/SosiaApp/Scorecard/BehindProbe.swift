#if DEBUG
  import AXKit
  import AppKit
  import ApplicationServices

  /// `--debug-behind <file>`: whether presses, values, menus and keys reach an app that isn't in front, and whether it
  /// stays behind (plan 76). It uses TextEdit, with a file of its own, and Calculator and Dictionary if they aren't
  /// running, and closes what it opened.
  enum BehindProbe {
    static func run(to out: String) async {
      var lines: [String] = []
      let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
      func note(_ what: String, _ worked: Bool, _ took: Duration) {
        let stayed = NSWorkspace.shared.frontmostApplication?.processIdentifier == front
        lines.append(
          "\(what): \(worked ? "worked" : "nothing"), \(took.wholeMilliseconds) ms, \(stayed ? "stayed behind" : "CAME FORWARD")"
        )
      }
      func act(_ what: String, _ read: () -> String?, _ body: () -> Void) async {
        let before = read()
        let start = ContinuousClock.now
        body()
        var took = ContinuousClock.now - start
        for _ in 0..<30 where read() == before {
          try? await Task.sleep(for: .milliseconds(20))
          took = ContinuousClock.now - start
        }
        note(what, read() != before, took)
      }
      let file = FileManager.default.temporaryDirectory.appending(path: "sosia-behind.txt")
      try? Data("one".utf8).write(to: file)
      for (id, opens) in [
        ("com.apple.TextEdit", file as URL?), ("com.apple.calculator", nil), ("com.apple.Dictionary", nil),
      ] {
        let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
        guard !wasRunning, let place = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
          lines.append("\(id): left alone, it is in use")
          continue
        }
        let how = NSWorkspace.OpenConfiguration()
        how.activates = false
        let app =
          opens == nil
          ? try? await NSWorkspace.shared.openApplication(at: place, configuration: how)
          : try? await NSWorkspace.shared.open([file], withApplicationAt: place, configuration: how)
        guard let app else { continue }
        let root = AXRead.app(app.processIdentifier)
        for _ in 0..<50 where AXRead.elements(root, kAXWindowsAttribute, limit: 3).isEmpty {
          try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(500))
        note("\(id) opened", true, .zero)
        guard let window = AXRead.elements(root, kAXWindowsAttribute, limit: 3).first else {
          lines.append("\(id): no window")
          app.terminate()
          continue
        }
        switch id {
        case "com.apple.TextEdit":
          let text = find(window) { role($0) == kAXTextAreaRole }
          let read = { text.flatMap { AXRead.string(AXRead.copy($0, kAXValueAttribute)) } }
          if let text {
            await act("TextEdit set value", read) {
              AXUIElementSetAttributeValue(text, kAXValueAttribute as CFString, "two" as CFString)
            }
            AXUIElementSetAttributeValue(text, kAXFocusedAttribute as CFString, kCFBooleanTrue)
          }
          await act("TextEdit typed keys", read) { type("abc", app.processIdentifier) }
          await act("TextEdit ⌘A then a key", read) {
            press(0, .maskCommand, app.processIdentifier)
            type("z", app.processIdentifier)
          }
          await act("TextEdit menu Edit → Undo", read) {
            pressMenu(root, "Edit", "Undo")
          }
          await act("TextEdit ⌘S", { (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } }) {
            press(1, .maskCommand, app.processIdentifier)
          }
        case "com.apple.calculator":
          let read = { texts(window).joined(separator: "|") }
          for name in ["5", "7"] {
            let key = find(window) {
              role($0) == kAXButtonRole && AXRead.string(AXRead.copy($0, kAXDescriptionAttribute)) == name
                || AXRead.string(AXRead.copy($0, kAXIdentifierAttribute)) == ["5": "Five", "7": "Seven"][name]
            }
            await act("Calculator press \(name)", read) {
              if let key { AXUIElementPerformAction(key, kAXPressAction as CFString) }
            }
          }
          await act("Calculator typed keys", read) { type("8", app.processIdentifier) }
        default:
          let read = {
            find(window) { role($0) == kAXTextFieldRole }.flatMap { AXRead.string(AXRead.copy($0, kAXValueAttribute)) }
          }
          await act("Dictionary typed keys", read) { type("cat", app.processIdentifier) }
        }
        app.terminate()
        try? await Task.sleep(for: .milliseconds(400))
      }
      try? FileManager.default.removeItem(at: file)
      try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
    }

    private static func role(_ element: AXUIElement) -> String? {
      AXRead.string(AXRead.copy(element, kAXRoleAttribute))
    }

    private static func find(_ element: AXUIElement, depth: Int = 10, _ fits: (AXUIElement) -> Bool) -> AXUIElement? {
      if fits(element) { return element }
      guard depth > 0 else { return nil }
      for child in AXRead.elements(element, kAXChildrenAttribute, limit: 80) {
        if let found = find(child, depth: depth - 1, fits) { return found }
      }
      return nil
    }

    private static func pressMenu(_ app: AXUIElement, _ menu: String, _ item: String) {
      guard let bar = AXRead.element(app, kAXMenuBarAttribute),
        let top = find(bar, depth: 1, { AXRead.string(AXRead.copy($0, kAXTitleAttribute)) == menu }),
        let row = find(top, depth: 2, { AXRead.string(AXRead.copy($0, kAXTitleAttribute))?.hasPrefix(item) == true })
      else { return }
      AXUIElementPerformAction(row, kAXPressAction as CFString)
    }

    private static func texts(_ element: AXUIElement, depth: Int = 10) -> [String] {
      var found =
        role(element) == kAXStaticTextRole ? [AXRead.string(AXRead.copy(element, kAXValueAttribute)) ?? ""] : []
      guard depth > 0 else { return found }
      for child in AXRead.elements(element, kAXChildrenAttribute, limit: 80) { found += texts(child, depth: depth - 1) }
      return found
    }

    private static func press(_ key: CGKeyCode, _ flags: CGEventFlags, _ pid: pid_t) {
      for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
        event?.flags = flags
        event?.postToPid(pid)
        usleep(20_000)
      }
    }

    private static func type(_ text: String, _ pid: pid_t) {
      for letter in text {
        for down in [true, false] {
          let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
          var units = Array(String(letter).utf16)
          event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
          event?.postToPid(pid)
          usleep(10_000)
        }
      }
    }
  }
#endif
