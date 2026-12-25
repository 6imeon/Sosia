#if DEBUG
  import AXKit
  import AppKit
  import ApplicationServices
  import Brain
  import Eyes
  import Foundation
  import Hands
  import Safety
  import Synchronization

  /// `--debug-chat <file> --chat-demo <app>`: messages sent into the demo chat app through Sosia's own tools, called
  /// as its model calls them, while the chat changes under them (plan 80). The questions are answered here, so none
  /// shows. It uses the keyboard in that app for about half a minute.
  enum ChatProbe {
    /// One try: what is in the field, what happens once Sosia has asked, and what must come of it.
    private struct Try {
      var name: String
      /// Lines for the demo app, sent at each question before it is answered: the first at the first, and so on.
      var during: [[String]] = []
      var answers: [ConfirmAnswer] = [.confirmed]
      /// How many questions there must be.
      var questions = 1
      var isSent = true
      /// Words the last question must have.
      var says: [String] = []
      var way = Way.key
      var approvals = Approvals.strict
      /// Lines sent after Sosia wrote the message, before it sends it.
      var between: [String] = []
    }

    private enum Way { case key, button, askConfirm, writeThenKey }

    private static let letThrough = Approvals([.messages: .justDoIt])

    private static let tries: [Try] = [
      Try(name: "nothing changes", says: ["Send “Yep”", "“Can you do Friday?”"]),
      Try(
        name: "a new message, and yes all the same", during: [["say Sorry, meant Thursday"]],
        answers: [.confirmed, .confirmed], questions: 2, says: ["New: “Sorry, meant Thursday”", "Still send “Yep”"]),
      Try(
        name: "a new message, and no", during: [["say Sorry, meant Thursday"]], answers: [.confirmed, .cancelled],
        questions: 2, isSent: false, says: ["Thursday"]),
      Try(
        name: "the message is edited", during: [["edit Can you do Thursday?"]], answers: [.confirmed, .cancelled],
        questions: 2, isSent: false, says: ["New: “Can you do Thursday?”"]),
      Try(
        name: "the message is taken back", during: [["take-back"]], answers: [.confirmed, .cancelled], questions: 2,
        isSent: false, says: ["The chat has moved"]),
      Try(
        name: "another chat is opened", during: [["open 1"]], answers: [.confirmed, .cancelled], questions: 2,
        isSent: false, says: ["isn't the chat", "“Who's bringing the ball?”"]),
      Try(
        name: "the reply itself changes", during: [["draft Nope"]], answers: [.confirmed, .cancelled], questions: 2,
        isSent: false, says: ["The message has changed", "“Nope”"]),
      Try(name: "typing, read and offline", during: [["typing", "read", "offline"]]),
      Try(name: "only another chat writes", during: [["say-elsewhere I can"]]),
      Try(name: "scrolled back a little", during: [["scroll-back 30"]]),
      Try(
        name: "twice in a row", during: [["say Sorry, meant Thursday"], ["say No wait, Friday"]],
        answers: [.confirmed, .confirmed, .confirmed], questions: 3, says: ["New: “No wait, Friday”"]),
      Try(
        name: "the Send button", during: [["say Sorry, meant Thursday"]], answers: [.confirmed, .cancelled],
        questions: 2, isSent: false, says: ["Still send “Yep”"], way: .button),
      Try(
        name: "the model asks first", during: [["say Sorry, meant Thursday"]], answers: [.confirmed, .cancelled],
        questions: 2, isSent: false, says: ["Still send “Yep”"], way: .askConfirm),
      Try(name: "let through, nothing changes", questions: 0, way: .writeThenKey, approvals: letThrough),
      Try(
        name: "let through, a new message", answers: [.cancelled], isSent: false,
        says: ["New: “Sorry, meant Thursday”"], way: .writeThenKey, approvals: letThrough,
        between: ["say Sorry, meant Thursday"]),
    ]

    /// The demo app, told what to do and heard from through two named pipes: opened as a person would open it, so macOS
    /// lets it come to the front.
    final class DemoApp {
      let app: NSRunningApplication
      private let folder: URL
      private let into: FileHandle
      private let from: FileHandle
      private let heard: Mutex<[String]>

      init(_ place: URL, inFront: Bool = true) async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "sosia-chat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (toDemo, fromDemo) = (folder.appending(path: "in").path, folder.appending(path: "out").path)
        guard mkfifo(toDemo, 0o600) == 0, mkfifo(fromDemo, 0o600) == 0 else { throw CocoaError(.fileWriteUnknown) }
        // Open for both ways, so neither end waits for the other to come.
        let (one, two) = (Darwin.open(toDemo, O_RDWR), Darwin.open(fromDemo, O_RDWR))
        guard one >= 0, two >= 0 else { throw CocoaError(.fileReadUnknown) }
        into = FileHandle(fileDescriptor: one, closeOnDealloc: true)
        from = FileHandle(fileDescriptor: two, closeOnDealloc: true)
        heard = Mutex([])
        let how = NSWorkspace.OpenConfiguration()
        how.createsNewApplicationInstance = true
        how.activates = inFront
        how.arguments = ["--pipes", toDemo, fromDemo]
        app = try await NSWorkspace.shared.openApplication(at: place, configuration: how)
        let lines = Lines(heard: { [weak self] line in self?.heard.withLock { $0.append(line) } })
        from.readabilityHandler = { lines.take($0.availableData) }
      }

      func quit() {
        from.readabilityHandler = nil
        app.terminate()
        try? FileManager.default.removeItem(at: folder)
      }

      func tell(_ line: String) async {
        let word = "DONE " + line.prefix { $0 != " " }
        let before = heard.withLock { $0.count { $0 == word } }
        try? into.write(contentsOf: Data((line + "\n").utf8))
        for _ in 0..<100 where heard.withLock({ $0.count { $0 == word } }) == before {
          try? await Task.sleep(for: .milliseconds(10))
        }
      }

      var sent: [String] { heard.withLock { $0.filter { $0.hasPrefix("SENT ") } } }
    }

    /// Splits what comes in into lines.
    nonisolated final class Lines: Sendable {
      private let rest = Mutex(Data())
      private let heard: @Sendable (String) -> Void
      init(heard: @escaping @Sendable (String) -> Void) { self.heard = heard }

      func take(_ data: Data) {
        let lines = rest.withLock { rest -> [String] in
          rest.append(data)
          var lines: [String] = []
          while let end = rest.firstIndex(of: 10) {
            lines.append(String(decoding: rest[rest.startIndex..<end], as: UTF8.self))
            rest = Data(rest[rest.index(after: end)...])
          }
          return lines
        }
        for line in lines { heard(line) }
      }
    }

    static func run(demo path: String, to out: String) async {
      var lines: [String] = []
      defer { try? (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8) }
      guard AXIsProcessTrusted() else {
        lines.append("NOT RUN: this program has no Accessibility permission")
        return
      }
      guard let demo = try? await DemoApp(URL(filePath: path)) else {
        lines.append("NOT RUN: the demo app didn't start")
        return
      }
      defer { demo.quit() }
      let pid = demo.app.processIdentifier
      for _ in 0..<50 where Apps.front()?.pid != pid {
        try? await Task.sleep(for: .milliseconds(100))
      }
      var passed = 0
      for one in tries {
        guard Apps.front()?.pid == pid else {
          lines.append("STOPPED: the demo app isn't in front, so nothing more was typed")
          break
        }
        guard let trouble = await go(one, demo, pid) else {
          lines.append("STOPPED: another app came to the front, so nothing more was typed")
          break
        }
        passed += trouble.isEmpty ? 1 : 0
        lines.append("\(trouble.isEmpty ? "pass" : "FAIL"): \(one.name)" + trouble.map { "\n    \($0)" }.joined())
      }
      lines.append("\(passed) of \(tries.count) passed")
    }

    private static func go(_ one: Try, _ demo: DemoApp, _ pid: pid_t) async -> [String]? {
      await demo.tell(one.way == .writeThenKey ? "fresh" : "fresh Yep")
      try? await Task.sleep(for: .milliseconds(250))
      let asked = Mutex<[ConfirmRequest]>([])
      let answerer = Mutex<ConfirmBroker?>(nil)
      let broker = ConfirmBroker(timeout: .seconds(8)) { request in
        guard let request else { return }
        let turn = asked.withLock { asked in
          asked.append(request)
          return asked.count - 1
        }
        Task {
          for line in one.during.indices.contains(turn) ? one.during[turn] : [] { await demo.tell(line) }
          try? await Task.sleep(for: .milliseconds(250))
          let answer = one.answers.indices.contains(turn) ? one.answers[turn] : .cancelled
          answerer.withLock { $0 }?.answer(answer, to: request.id)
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
          capture: ScreenCapture(excluded: { Exclusions.defaults }), hands: Hands(ax: ax, stop: stop), broker: broker,
          log: ActionLog(folder: FileManager.default.temporaryDirectory.appending(path: "sosia-chat-log")), stop: stop,
          excluded: { Exclusions.defaults }, userWords: { "Yep" },
          // Somebody may switch apps at any moment: a key must never land in theirs.
          willAct: { if Apps.front()?.pid != pid { stop.stop() } }, canWatch: { true }, screen: screen,
          approvals: ApprovalsSetting(one.approvals), ownerTurn: OwnerTurn()))
      func call(_ tool: String, _ arguments: JSONValue) async -> String {
        let result = await host.call(ToolCall(id: tool, name: tool, arguments: arguments))
        return result.content.compactMap { if case .text(let text) = $0 { text } else { nil } }.joined(separator: "\n")
      }
      let before = demo.sent.count
      let look = await call("ui_snapshot", [:])
      guard look.hasPrefix("app Chat Demo") else { return nil }
      let start = ContinuousClock.now
      let result: String
      switch one.way {
      case .key: result = await call("key", ["keys": "return", "because": "user"])
      case .askConfirm:
        result = await call(
          "ask_confirm",
          [
            "summary": "Send the reply", "risk": "send",
            "action": ["tool": "key", "args": ["keys": "return", "because": "user"]],
          ])
      case .button:
        guard
          let id = look.split(separator: "\n").first(where: { $0.contains(" button \"Send\"") })?
            .split(separator: " ").first
        else { return ["no Send button in the look"] }
        result = await call("ui_act", ["action": "press", "id": .string(String(id)), "because": "user"])
      case .writeThenKey:
        _ = await call("type", ["text": "Yep", "because": "user"])
        for line in one.between { await demo.tell(line) }
        try? await Task.sleep(for: .milliseconds(200))
        result = await call("key", ["keys": "return", "because": "user"])
      }
      let took = ContinuousClock.now - start
      if stop.halted != nil { return nil }
      try? await Task.sleep(for: .milliseconds(200))
      let isSent = demo.sent.count > before
      let questions = asked.withLock { $0.map(\.summary) }
      var trouble: [String] = []
      if isSent != one.isSent { trouble.append(isSent ? "it was sent: \(demo.sent.last ?? "")" : "it wasn't sent") }
      if questions.count != one.questions { trouble.append("\(questions.count) questions, not \(one.questions)") }
      for words in one.says where questions.last?.contains(words) != true {
        trouble.append("the last question lacks: \(words)")
      }
      if !trouble.isEmpty {
        trouble.append("questions: " + questions.joined(separator: " // ").replacingOccurrences(of: "\n", with: " / "))
        trouble.append(look)
        trouble.append("result: \(result.prefix(160)), \(took.wholeMilliseconds) ms")
      }
      return trouble
    }
  }
#endif
