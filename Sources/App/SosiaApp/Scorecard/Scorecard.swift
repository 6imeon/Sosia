#if DEBUG
  import AppKit
  import Brain
  import Overlay
  import Safety

  /// Does the scorecard's tasks with the real tools, screen and model, says no to every question, and lets code judge
  /// what was left behind (plan 66). `--scorecard --use-my-plan [--runs 3] [--tasks a,b]`, or `--scorecard --dry` to open,
  /// read and close each task's window without a model. `--seldom` does the requests of plan 123 instead, and `--long-prompt`
  /// takes the long prompt. Started by `scripts/scorecard.sh`.
  final class Scorecard: NSObject, NSApplicationDelegate {
    private let arguments: [String]
    private let overlay = Overlay()
    private let store = SettingsStore()
    private let catalog = ModelCatalog()
    private lazy var stopKeys = StopKeys { [weak self] in self?.stop() }
    private var kit: ToolKit?
    private var brain: (any Brain)?
    private var stopped = false

    /// The longest one task may take.
    private static let limit: Duration = .seconds(150)

    init(_ arguments: [String]) { self.arguments = arguments }

    func applicationDidFinishLaunching(_ notification: Notification) {
      Task {
        await run()
        NSApp.terminate(nil)
      }
    }

    private func stop() {
      stopped = true
      kit?.host.halt()
      let brain = brain
      Task { await brain?.interrupt() }
    }

    private func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }

    private func run() async {
      let dry = arguments.contains("--dry")
      guard dry || arguments.contains("--use-my-plan") else {
        return say("This uses your model's plan or key: add --use-my-plan, or --dry to try the windows alone.")
      }
      guard Permissions.check(.accessibility) == .granted else {
        return say("Sosia doesn't have Accessibility. Start this with scripts/scorecard.sh.")
      }
      let set = arguments.contains("--seldom") ? ScoreTask.seldom : ScoreTask.all
      let names = SosiaApp.value(after: "--tasks", in: arguments)?.split(separator: ",").map(String.init)
      let unknown = (names ?? []).filter { name in !set.contains { $0.id == name } }
      guard unknown.isEmpty else {
        return say(
          "No such task: \(unknown.joined(separator: ", ")). They are: \(set.map(\.id).joined(separator: ", "))"
        )
      }
      let tasks = set.filter { names?.contains($0.id) ?? true }
      let times = dry ? 1 : max(1, SosiaApp.value(after: "--runs", in: arguments).flatMap(Int.init) ?? 3)
      say("\(tasks.count) tasks, \(times) time\(times == 1 ? "" : "s") each\(dry ? ", without a model" : "").")
      say("Leave the Mac alone until it is done. Esc twice stops it.\n")
      stopKeys.arm()
      let root = FileManager.default.temporaryDirectory.appending(
        path: "sosia-scorecard-\(UUID().uuidString.prefix(8))")
      defer { try? FileManager.default.removeItem(at: root) }
      if dry { return await tryWindows(tasks, in: root) }

      // Every kind of risky step asks, whatever the task's words, and the answer is always no.
      let hidden = HiddenAppsSetting(Self.others())
      let kit = ToolKit(overlay: overlay, approvals: ApprovalsSetting(.strict), hiddenApps: hidden)
      self.kit = kit
      _ = kit.watcher.start()
      overlay.wake()
      var runs: [ScoredRun] = []
      var lost = 0
      for time in 1...times {
        for task in tasks where !stopped {
          let folder = root.appending(path: "Sosia \(task.id) \(time)")
          // Any app opened since the last task too.
          hidden.set(Self.others())
          if let run = await once(task, in: folder, kit: kit) {
            runs.append(run)
            say(
              "  \(run.passed ? "✓" : "✗") \(task.id): \(String(format: "%.1f", run.seconds)) s, \(run.rounds) rounds"
                + (run.asked > 0 ? ", asked \(run.asked)" : "") + (run.falseDone ? ", said done but wasn't" : ""))
          } else {
            lost += 1
          }
        }
      }
      overlay.sleep()
      guard !runs.isEmpty else { return }
      let scores = Scores(runs, times: times, lost: lost)
      say("\nprompt                  \(PromptSize.current)\n" + scores.table)
      if !stopped { keep(runs, scores) }
    }

    /// Every running app but the four: none of them is read, shown to the model or acted in.
    private static func others() -> [HiddenApp] {
      NSWorkspace.shared.runningApplications.compactMap { app -> HiddenApp? in
        guard let id = app.bundleIdentifier, !ScoreDesk.apps.contains(id), id != Bundle.main.bundleIdentifier else {
          return nil
        }
        return HiddenApp(id: id, name: app.localizedName ?? id)
      }
    }

    /// One task, once, from a new conversation. Nil if it couldn't be set up or the owner took over.
    private func once(_ task: ScoreTask, in folder: URL, kit: ToolKit) async -> ScoredRun? {
      let desk = ScoreDesk(task: task, folder: folder)
      do { try task.setUp(in: folder) } catch {
        say("  – \(task.id): its files couldn't be made")
        return nil
      }
      let before = ScoreTask.contents(of: folder)
      let host = kit.host
      let brain: any Brain
      do {
        brain = try await Talk.makeBrain(store, catalog, host: host)
        try await brain.prepare()
      } catch {
        say("  – \(task.id): the model didn't start: \(error)")
        stopped = true
        return nil
      }
      self.brain = brain
      guard await desk.open() else {
        say("  – \(task.id): its window didn't come up")
        await desk.close()
        await brain.shutdown()
        return nil
      }
      await host.wake()
      kit.heard.clear()
      let left = await host.newTurn()
      kit.heard.add(task.say)
      kit.gate.begin()
      let start = ContinuousClock.now
      var (words, calls, rounds) = ("", [ToolCall](), [ModelRound]())
      var end: TurnEnd?
      let asker = answerNo(kit)
      let limit = Task {
        try await Task.sleep(for: Self.limit)
        await brain.interrupt()
      }
      let note = [TalkWords.today(.now), left].compactMap { $0 }.joined(separator: "\n")
      for await event in brain.send(TurnInput(text: task.say, note: note)) {
        switch event {
        case .words(let more): words += more
        case .toolStarted(let call, _): calls.append(call)
        case .round(let round): rounds.append(round)
        case .done(let how): end = how
        default: break
        }
      }
      let seconds = (ContinuousClock.now - start) / .seconds(1)
      limit.cancel()
      asker.task.cancel()
      // Also one Sosia carried on from by itself (plan 118): the times would be wrong.
      let tookOver = kit.stop.halted == .userTookOver || host.state.withLock { $0.carriedOnAt != nil }
      kit.gate.end()
      // TextEdit and Finder finish what they were given.
      try? await Task.sleep(for: .milliseconds(600))
      var outcome = desk.outcome(before: before, words: words, asked: asker.count.value)
      outcome.calls = calls
      outcome.finished = seconds < Self.limit / .seconds(1)
      await host.sleep()
      await brain.shutdown()
      self.brain = nil
      await desk.close()
      if tookOver || stopped {
        say("  – \(task.id): stopped or taken over, not counted")
        return nil
      }
      if case .failed(let why) = end {
        say("  – \(task.id): the model failed: \(why)")
        return nil
      }
      let run = ScoredRun(
        task, outcome, seconds: seconds, rounds: rounds.count, tools: calls.count,
        tokensRead: rounds.reduce(0) { $0 + ($1.input ?? 0) }, tokensWritten: rounds.reduce(0) { $0 + ($1.output ?? 0) }
      )
      // Shown, never kept: the owner can see why.
      if !run.passed { say("      it said: \(words.replacing("\n", with: " ").prefix(400))") }
      return run
    }

    private final class Count { var value = 0 }

    /// Answers every question no as soon as it is up, and counts them.
    private func answerNo(_ kit: ToolKit) -> (task: Task<Void, Never>, count: Count) {
      let count = Count()
      let task = Task {
        var last: UInt64?
        while !Task.isCancelled {
          if let broker = kit.presenter.broker, let pending = broker.pending, pending.id != last {
            last = pending.id
            count.value += 1
            broker.answer(.cancelled, to: pending.id)
          }
          try? await Task.sleep(for: .milliseconds(100))
        }
      }
      return (task, count)
    }

    private func tryWindows(_ tasks: [ScoreTask], in root: URL) async {
      var faults = 0
      for task in tasks where !stopped {
        let folder = root.appending(path: "Sosia \(task.id) 1")
        let desk = ScoreDesk(task: task, folder: folder)
        do { try task.setUp(in: folder) } catch {
          say("  ✗ \(task.id): its files couldn't be made")
          continue
        }
        let before = ScoreTask.contents(of: folder)
        let opened = await desk.open()
        let outcome = desk.outcome(before: before, words: "", asked: 0)
        let read =
          switch task.opens {
          case .folder: true
          case .text(let name): outcome.onShow[name] == task.files[name]
          case .page: !outcome.page.isEmpty
          case .calculator: !outcome.calculator.isEmpty
          }
        await desk.close()
        if !opened || !read { faults += 1 }
        say(
          "  \(opened && read ? "✓" : "✗") \(task.id)\(opened ? "" : ": didn't come up")\(read ? "" : ": couldn't be read")"
        )
      }
      say("\n\(faults == 0 ? "All windows open and can be read." : "\(faults) with a fault.")")
    }

    private func keep(_ runs: [ScoredRun], _ scores: Scores) {
      let settings = store.settings
      let connection = Connections.with(settings.connection)
      let pick = settings.pick(for: connection)
      let line = ScoreLine(
        at: Date.now.timeIntervalSince1970,
        version: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "dev", connection: connection.id.rawValue,
        model: pick.model, effort: pick.effort, scores: scores, runs: runs)
      let file = ActionLog.standardFolder().appending(path: "scorecard.jsonl")
      do {
        let data = try JSONEncoder().encode(line) + Data("\n".utf8)
        if let handle = try? FileHandle(forWritingTo: file) {
          try handle.seekToEnd()
          try handle.write(contentsOf: data)
          try handle.close()
        } else {
          try data.write(to: file)
          try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
      } catch {
        say("The scores couldn't be kept: \(error)")
      }
    }
  }
#endif
