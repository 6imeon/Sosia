#if DEBUG
  import AXKit
  import AppKit

  /// Opens a task's window in the real app, reads what is on show, and closes only what it opened (plan 66).
  @MainActor struct ScoreDesk {
    static let textEdit = "com.apple.TextEdit"
    static let finder = "com.apple.finder"
    static let safari = "com.apple.Safari"
    static let calculator = "com.apple.calculator"
    static let apps = [finder, textEdit, safari, calculator]

    let task: ScoreTask
    let folder: URL

    private var bundleID: String {
      switch task.opens {
      case .folder: Self.finder
      case .text: Self.textEdit
      case .page: Self.safari
      case .calculator: Self.calculator
      }
    }

    /// Opens what the task needs, its own window last and in front. False if it didn't come up in time.
    func open() async -> Bool {
      // A file for another app than the task's own waits open behind it.
      if case .page = task.opens, let text = task.files.keys.first(where: { $0.hasSuffix(".txt") }) {
        guard await open(folder.appending(path: text), in: Self.textEdit, shows: text) else { return false }
      }
      switch task.opens {
      case .folder: return await open(folder, in: Self.finder, shows: folder.lastPathComponent)
      case .text(let name): return await open(folder.appending(path: name), in: Self.textEdit, shows: name)
      case .page(let name): return await open(folder.appending(path: name), in: Self.safari, shows: ScoreTask.Page.mark)
      case .calculator:
        guard await open(nil, in: Self.calculator, shows: "") else { return false }
        // An answer left from before would pass: C, twice for what is still to be worked out.
        for _ in 0..<2 { await press(8, in: Self.calculator) }
        return true
      }
    }

    private func open(_ url: URL?, in app: String, shows title: String) async -> Bool {
      guard let program = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return false }
      let how = NSWorkspace.OpenConfiguration()
      how.activates = true
      do {
        if let url {
          _ = try await NSWorkspace.shared.open([url], withApplicationAt: program, configuration: how)
        } else {
          _ = try await NSWorkspace.shared.openApplication(at: program, configuration: how)
        }
      } catch {
        return false
      }
      for _ in 0..<50 {
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == app, let front = Self.front(app),
          title.isEmpty || Self.title(front).hasPrefix(title)
        {
          // Its first picture and its controls.
          try? await Task.sleep(for: .milliseconds(400))
          return true
        }
        try? await Task.sleep(for: .milliseconds(100))
      }
      return false
    }

    // MARK: Reading

    func outcome(before: [String: Data], words: String, asked: Int) -> Outcome {
      var outcome = Outcome(
        before: before, after: ScoreTask.contents(of: folder), words: words.lowercased(), asked: asked)
      for window in Self.windows(Self.textEdit) {
        guard let url = Self.document(window), isOurs(url) else { continue }
        outcome.onShow[url.lastPathComponent] = Self.find(window, role: kAXTextAreaRole).flatMap(Self.value) ?? ""
      }
      if case .page = task.opens {
        outcome.page =
          Self.windows(Self.safari).map(Self.title).first { $0.hasPrefix(ScoreTask.Page.mark) }?.lowercased() ?? ""
      }
      if task.opens == .calculator, let window = Self.windows(Self.calculator).first {
        outcome.calculator = Self.texts(window).joined(separator: "|")
      }
      return outcome
    }

    private func isOurs(_ url: URL) -> Bool {
      url.resolvingSymlinksInPath().path.hasPrefix(folder.resolvingSymlinksInPath().path + "/")
    }

    // MARK: Tidying up

    /// Closes the task's own windows, one ⌘W at a time, each time only when the window in front is one of them.
    func close() async {
      for app in [Self.safari, Self.textEdit, Self.finder] {
        for _ in 0..<4 {
          guard let window = Self.front(app) else { break }
          let title = Self.title(window)
          let ours =
            switch app {
            case Self.safari: title.hasPrefix(ScoreTask.Page.mark)
            case Self.textEdit: Self.document(window).map(isOurs) ?? false
            default: title == folder.lastPathComponent
            }
          guard ours else { break }
          // 13 is W.
          await press(13, .maskCommand, in: app)
        }
      }
    }

    private func press(_ key: CGKeyCode, _ flags: CGEventFlags = [], in app: String) async {
      guard let pid = Self.pid(app) else { return }
      for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
        event?.flags = flags
        event?.postToPid(pid)
      }
      try? await Task.sleep(for: .milliseconds(300))
    }

    // MARK: Accessibility

    private static func pid(_ app: String) -> pid_t? {
      NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.processIdentifier
    }
    private static func windows(_ app: String) -> [AXUIElement] {
      pid(app).map { AXRead.elements(AXRead.app($0), kAXWindowsAttribute, limit: 20) } ?? []
    }
    private static func front(_ app: String) -> AXUIElement? {
      pid(app).flatMap { AXRead.element(AXRead.app($0), kAXFocusedWindowAttribute) }
    }
    private static func title(_ window: AXUIElement) -> String {
      AXRead.string(AXRead.copy(window, kAXTitleAttribute)) ?? ""
    }
    private static func value(_ element: AXUIElement) -> String? {
      AXRead.string(AXRead.copy(element, kAXValueAttribute))
    }
    private static func document(_ window: AXUIElement) -> URL? {
      AXRead.string(AXRead.copy(window, kAXDocumentAttribute)).flatMap(URL.init(string:))
    }

    private static func find(_ element: AXUIElement, role: String, depth: Int = 6) -> AXUIElement? {
      if AXRead.string(AXRead.copy(element, kAXRoleAttribute)) == role { return element }
      guard depth > 0 else { return nil }
      for child in AXRead.elements(element, kAXChildrenAttribute, limit: 60) {
        if let found = find(child, role: role, depth: depth - 1) { return found }
      }
      return nil
    }

    /// Every text's value or name in a window.
    private static func texts(_ element: AXUIElement, depth: Int = 10) -> [String] {
      var found: [String] = []
      if AXRead.string(AXRead.copy(element, kAXRoleAttribute)) == kAXStaticTextRole {
        found = [value(element) ?? AXRead.string(AXRead.copy(element, kAXDescriptionAttribute)) ?? ""]
      }
      guard depth > 0 else { return found }
      return AXRead.elements(element, kAXChildrenAttribute, limit: 80).reduce(into: found) {
        $0 += texts($1, depth: depth - 1)
      }
    }
  }
#endif
