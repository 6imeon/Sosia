#if DEBUG
  import AXKit
  import AppKit
  import ApplicationServices
  import Eyes
  import Foundation
  import Hands
  import Safety

  /// `--debug-notices <file> --chat-demo <app>`: whether a new message can be seen and answered while the owner works in
  /// another app (plan 81). It posts one notification of its own and reads that one alone: the owner's others are neither
  /// written down nor counted.
  enum NoticeProbe {
    static func run(demo path: String, to out: String) async {
      var lines: [String] = []
      defer { try? (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8) }
      guard AXIsProcessTrusted() else {
        lines.append("NOT RUN: this program has no Accessibility permission")
        return
      }
      lines += await notice()
      guard let demo = try? await ChatProbe.DemoApp(URL(filePath: path), inFront: false) else {
        lines.append("the demo app didn't start")
        return
      }
      defer { demo.quit() }
      try? await Task.sleep(for: .milliseconds(1_200))
      lines += await badge(demo)
      lines += await behind(demo)
    }

    // MARK: A notification

    private static func notice() async -> [String] {
      let mark = "Sosia test \(Int.random(in: 1_000...9_999))"
      guard
        let center = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
          .first
      else { return ["notification: its program isn't running"] }
      let root = AXRead.app(center.processIdentifier)
      var changes = 0
      let observer = AppObserver(pid: center.processIdentifier) { changes += 1 }
      defer { observer?.stop() }
      let post = Process()
      post.executableURL = URL(filePath: "/usr/bin/osascript")
      post.arguments = ["-e", "display notification \"Can you do Friday?\" with title \"\(mark)\""]
      try? post.run()
      let start = ContinuousClock.now
      while ContinuousClock.now - start < .seconds(6) {
        if let found = find(root, mark, depth: 14) {
          let took = (ContinuousClock.now - start).wholeMilliseconds
          return [
            "notification: read after \(took) ms, \(changes) changes told, observed: \(observer != nil)"
          ] + found.map { "    " + $0 }
        }
        try? await Task.sleep(for: .milliseconds(100))
      }
      return [
        "notification: not found in 6 s, \(changes) changes told, observed: \(observer != nil), windows: "
          + "\(AXRead.elements(root, kAXWindowsAttribute, limit: 9).count)"
      ]
    }

    /// The way down to the element that says `mark`, by roles, and what that one holds.
    private static func find(_ element: AXUIElement, _ mark: String, depth: Int) -> [String]? {
      let texts = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXIdentifierAttribute]
        .map { name in (name, AXRead.string(AXRead.copy(element, name as String))) }
      let role =
        [kAXRoleAttribute, kAXSubroleAttribute].compactMap { AXRead.string(AXRead.copy(element, $0 as String)) }
        .joined(separator: "/")
      if texts.contains(where: { $0.1?.contains(mark) == true }) {
        let said = texts.compactMap { name, text in text.map { "\(name)=“\($0)”" } }.joined(separator: " ")
        let children = AXRead.elements(element, kAXChildrenAttribute, limit: 12).map { child in
          "  child "
            + [kAXRoleAttribute, kAXIdentifierAttribute, kAXValueAttribute, kAXDescriptionAttribute]
            .compactMap { AXRead.string(AXRead.copy(child, $0 as String)) }.joined(separator: " | ")
        }
        return ["\(role) \(said)"] + children
      }
      guard depth > 0 else { return nil }
      for child in AXRead.elements(element, kAXChildrenAttribute, limit: 40) {
        if let found = find(child, mark, depth: depth - 1) { return [role] + found }
      }
      return nil
    }

    // MARK: The Dock's badge

    private static func badge(_ demo: ChatProbe.DemoApp) async -> [String] {
      guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
        return ["badge: no Dock"]
      }
      func read() -> String? {
        for list in AXRead.elements(AXRead.app(dock.processIdentifier), kAXChildrenAttribute, limit: 5) {
          for item in AXRead.elements(list, kAXChildrenAttribute, limit: 200)
          where AXRead.string(AXRead.copy(item, kAXTitleAttribute)) == "Chat Demo" {
            return AXRead.string(AXRead.copy(item, "AXStatusLabel")) ?? "none"
          }
        }
        return nil
      }
      let before = read() ?? "no such app in the Dock"
      await demo.tell("badge 3")
      try? await Task.sleep(for: .milliseconds(500))
      let start = ContinuousClock.now
      let after = read() ?? "no such app in the Dock"
      return ["badge: \(before), then \(after), read in \((ContinuousClock.now - start).wholeMilliseconds) ms"]
    }

    // MARK: Behind the owner's app

    private static func behind(_ demo: ChatProbe.DemoApp) async -> [String] {
      var lines: [String] = []
      let pid = demo.app.processIdentifier
      guard let app = Apps.info(pid: pid) else { return ["behind: the demo app is gone"] }
      let front = Apps.front()?.pid
      for (name, before, after) in [
        ("behind", nil, nil), ("hidden", "hide", "unhide"), ("minimised", "minimise", "restore"),
      ] as [(String, String?, String?)] {
        await demo.tell("fresh")
        if let before { await demo.tell(before) }
        try? await Task.sleep(for: .milliseconds(900))
        let (ax, stop) = (AXService(), StopController())
        let looker = Snapshotter(ax: ax)
        await demo.tell("say Sorry, meant Thursday")
        try? await Task.sleep(for: .milliseconds(200))
        let seen = await looker.peek(at: app).map { ChatView($0, target: TargetFacts()) }
        var words = "\(name): newest read “\(seen?.newest ?? "nothing")”"
        let sent = demo.sent.count
        if let hands = Hands(ax: ax, stop: stop), let look = try? await looker.snapshot(of: app),
          let field = look.nodes.first(where: { $0.axRole == "AXTextField" }),
          let send = look.nodes.first(where: { $0.label == "Send" })
        {
          let typed = try? await hands.act(field.id, .setValue("Thursday works"))
          let pressed = try? await hands.act(send.id, .press)
          try? await Task.sleep(for: .milliseconds(300))
          words += ", field \(typed == nil ? "refused" : "set"), Send \(pressed == nil ? "refused" : "pressed")"
          words += demo.sent.count > sent ? ", SENT" : ", not sent"
        } else {
          words += ", no field or button found"
        }
        words += Apps.front()?.pid == pid ? ", CAME FORWARD" : ", stayed behind"
        words += Apps.front()?.pid == front ? "" : ", the front app changed"
        lines.append(words)
        if let after { await demo.tell(after) }
        try? await Task.sleep(for: .milliseconds(500))
      }
      return lines
    }
  }
#endif
