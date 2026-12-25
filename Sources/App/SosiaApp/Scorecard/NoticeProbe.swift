#if DEBUG
  import AXKit
  import AppKit
  import ApplicationServices
  import Eyes
  import Brain
  import Foundation
  import Hands
  import Safety
  import Synchronization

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
      lines += await told(demo)
      lines += await replies(demo)
    }

    // MARK: The whole way: told, then answered

    /// The watch itself, with a standing order for Dana in the demo app, and one for a made-up name anywhere.
    private static func told(_ demo: ChatProbe.DemoApp) async -> [String] {
      let mark = "Sosia test \(Int.random(in: 1_000...9_999))"
      var news: [MessageNews] = []
      let watch = MessageWatch(excluded: { Exclusions.defaults }) {
        [
          MessageWatch.Wanted(order: "demo", from: "Dana", app: "Chat Demo"),
          MessageWatch.Wanted(order: "any", from: mark, app: nil),
        ]
      }
      watch.start { _, message in news.append(message) }
      defer { watch.stop() }
      func wait(_ from: String, _ text: String) async -> String {
        let start = ContinuousClock.now
        while .now - start < .seconds(8) {
          if let one = news.first(where: { $0.from == from && $0.text == text }) {
            return "after \((ContinuousClock.now - start).wholeMilliseconds) ms: \(one.said)"
          }
          try? await Task.sleep(for: .milliseconds(50))
        }
        return "FAIL, not told"
      }
      await demo.tell("fresh")
      try? await Task.sleep(for: .seconds(4))
      var lines: [String] = []
      if !news.isEmpty { lines.append("told: FAIL, \(news.count) told before anything came") }
      await demo.tell("say Sorry, meant Thursday")
      lines.append("told from the window, notifications or not: " + (await wait("Dana", "Sorry, meant Thursday")))
      await demo.tell("say-elsewhere I can")
      await demo.tell("open 1")
      await demo.tell("typing")
      try? await Task.sleep(for: .milliseconds(3_500))
      lines.append("another chat writes and opens: \(news.count == 1 ? "nothing told" : "FAIL, \(news.count) told")")
      let post = Process()
      post.executableURL = URL(filePath: "/usr/bin/osascript")
      post.arguments = ["-e", "display notification \"Friday?\" with title \"\(mark)\""]
      try? post.run()
      lines.append("told from a notification: " + (await wait(mark, "Friday?")).replacing(mark, with: "the test name"))
      try? await Task.sleep(for: .seconds(2))
      lines.append("told once each: \(news.count == 2 ? "yes" : "FAIL, \(news.count)")")
      return lines
    }

    /// The `reply` tool, as the model calls it, with the questions answered here.
    private static func replies(_ demo: ChatProbe.DemoApp) async -> [String] {
      struct Try {
        var name: String
        var to = "Dana"
        var before: [String] = []
        var during: [String] = []
        var answers: [ConfirmAnswer] = [.confirmed]
        /// What the result begins with, and what must be in the last question.
        var result = "sent to"
        var says = ""
        var after: [String] = []
      }
      let tries = [
        Try(name: "reply", says: "Send “Yep” to Dana in Chat Demo?"),
        Try(name: "reply, hidden", before: ["hide"], after: ["unhide"]),
        Try(name: "reply, minimised", before: ["minimise"], after: ["restore"]),
        Try(name: "reply to a chat that isn't open", to: "Football", says: "“Who's bringing the ball?”"),
        Try(
          name: "they change their mind, no", during: ["say Sorry, meant Thursday"], answers: [.confirmed, .cancelled],
          result: "cancelled_by_user", says: "New: “Sorry, meant Thursday”\nStill send “Yep” to Dana"),
        Try(
          name: "they change their mind, yes", during: ["say Sorry, meant Thursday"],
          answers: [.confirmed, .confirmed], says: "New: “Sorry, meant Thursday”"),
        Try(name: "half-written words", before: ["draft I was going to"], answers: [], result: "half_written"),
        Try(name: "nobody of that name", to: "Alice", answers: [], result: "not_found"),
      ]
      let front = Apps.front()?.pid
      var lines: [String] = []
      for one in tries {
        await demo.tell("fresh")
        for line in one.before { await demo.tell(line) }
        try? await Task.sleep(for: .milliseconds(one.before.isEmpty ? 200 : 900))
        let asked = Mutex<[ConfirmRequest]>([])
        let answerer = Mutex<ConfirmBroker?>(nil)
        let broker = ConfirmBroker(timeout: .seconds(8)) { request in
          guard let request else { return }
          let turn = asked.withLock { asked in
            asked.append(request)
            return asked.count - 1
          }
          Task {
            if turn == 0 { for line in one.during { await demo.tell(line) } }
            try? await Task.sleep(for: .milliseconds(200))
            answerer.withLock { $0 }?.answer(
              one.answers.indices.contains(turn) ? one.answers[turn] : .cancelled, to: request.id)
          }
        }
        answerer.withLock { $0 = broker }
        let (ax, stop) = (AXService(), StopController())
        let screen = SosiaToolHost.Screen(
          point: { _, _ in }, highlight: { _, _, _, _ in }, clearMarks: {}, needs: { _ in }, movePointer: { _ in },
          click: {})
        let host = SosiaToolHost(
          parts: SosiaToolHost.Parts(
            ax: ax, snapshotter: Snapshotter(ax: ax, excluded: { Exclusions.defaults }),
            capture: ScreenCapture(excluded: { Exclusions.defaults }), hands: Hands(ax: ax, stop: stop),
            broker: broker,
            log: ActionLog(folder: FileManager.default.temporaryDirectory.appending(path: "sosia-chat-log")),
            stop: stop, excluded: { Exclusions.defaults }, userWords: { "Yep" }, willAct: {}, canWatch: { true },
            screen: screen, ownerTurn: OwnerTurn()))
        let before = demo.sent.count
        let start = ContinuousClock.now
        let result = await host.call(
          ToolCall(
            id: "reply", name: "reply",
            arguments: ["app": "Chat Demo", "to": .string(one.to), "text": "Yep", "because": "user"]))
        let took = (ContinuousClock.now - start).wholeMilliseconds
        let words = result.content.compactMap { if case .text(let text) = $0 { text } else { nil } }.joined()
        try? await Task.sleep(for: .milliseconds(200))
        let questions = asked.withLock { $0 }
        var trouble: [String] = []
        if !words.hasPrefix(one.result) { trouble.append("result: \(words.prefix(160))") }
        if (demo.sent.count > before) != (one.result == "sent to") {
          trouble.append("sent: \(demo.sent.count - before)")
        }
        if demo.sent.count > before, demo.sent.last?.contains("| \(one.to) |") != true { trouble.append("wrong chat") }
        if questions.count != one.answers.count { trouble.append("\(questions.count) questions") }
        if !one.says.isEmpty, questions.last?.summary.contains(one.says) != true {
          trouble.append("asked: \(questions.last?.summary ?? "nothing")")
        }
        if questions.contains(where: { !$0.isByClick }) { trouble.append("a question took the keyboard") }
        if Apps.front()?.pid == demo.app.processIdentifier { trouble.append("it came forward") }
        if Apps.front()?.pid != front { trouble.append("another app is in front (it may have been you)") }
        lines.append(
          "\(trouble.isEmpty ? "pass" : "FAIL"): \(one.name), \(took) ms" + trouble.map { "\n    \($0)" }.joined())
        for line in one.after { await demo.tell(line) }
        try? await Task.sleep(for: .milliseconds(400))
      }
      return lines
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
