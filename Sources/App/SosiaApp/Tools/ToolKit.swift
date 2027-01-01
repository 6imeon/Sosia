import AXKit
import AppKit
import Brain
import Eyes
import Foundation
import Hands
import Overlay
import Safety
import Synchronization

/// Eyes, Hands and Safety put together for the talk loop (docs/plan/06-eyes-hands-safety.md).
struct ToolKit {
  let host: SosiaToolHost
  let stop: StopController
  let heard: SpokenWords
  let presenter: ToolPresenter
  let watcher: InputWatcher
  let gate: TurnGate
  let warmer: AppWarmer
  let pace: PaceSetting
  let approvals: ApprovalsSetting
  let hiddenApps: HiddenAppsSetting
  let doors: DoorsSetting
  /// What the owner asked to be remembered (plan 68).
  let notebook: NotebookSetting?
  /// What Sosia has done (plan 70).
  let diary: JobDiary
  /// The owner's routines (plan 71).
  let routines: RoutineBook?
  /// The owner's standing orders (plan 75).
  let orders: OrderBook?
  /// Looks out for messages while a standing order asks for it (plan 81).
  let messages: MessageWatch?
  /// The line to the owner's home, and what looks out there for a standing order (plan 82).
  let home = HomeLink()
  let homeWatch: HomeWatch?
  /// "Use this screen only" (plan 28), and the screens' names it is shown with.
  let fence: ScreenFenceSetting
  let screenDetails: ScreenDetails
  /// Waits while the owner does a step Sosia showed (plan 26).
  let ownerTurn: OwnerTurn
  /// The tasks beside the island (plan 29).
  let jobs: JobDesk
  /// The background tasks' sessions (plan 30).
  let runner: JobRunner
  /// Where new projects go, for a job handed over (plan 87).
  let projects: ProjectHome
  let jobsAtOnce: JobsAtOnce
  /// The conductor's turn and the tasks working in front: a background task waits for the conductor's turn, and
  /// switches apps only once the foreground is quiet (plans 30 and 34).
  let foreground: Foreground
  let review: ReviewTalk
  let shows: ShowDesk
  /// Each coding program's hook: the owner's answer, and the socket its notices come to (plan 31).
  let hookOffers: [HookOffer]

  /// `transcript` shows or hides the transcript box when the model asks, and saves the choice. `replies` is the
  /// reply mode the `replies` tool sets, and `calling` the name and call by name the `call` tool sets (plan 35).
  /// `voice` is the voice the `voice` tool sets.
  /// `makeTaskBrain` makes a background task's brain for its own host, with the bundled prompt it names: `task`
  /// (plan 30), or `research` for a research session (plan 32). `lentBy` names the connection used in place of one
  /// that can't search the web (plan 51).
  /// `hookAnswers` are the owner's saved answers about each coding program's hook, and `saveHook` keeps a new one
  /// (plan 31).
  /// `tasksLeft` is told when a background task's session leaves, and whether it ended by itself (plan 37).
  /// `taskNews` is told when a task's own session finishes, fails or needs the owner (plan 38).
  init(
    overlay: Overlay, transcript: @escaping @MainActor @Sendable (Bool) -> Void = { _ in },
    replies: ReplyModeSetting = ReplyModeSetting(), calling: CallSetting = CallSetting(),
    voice: VoiceSetting = VoiceSetting(),
    approvals: ApprovalsSetting = ApprovalsSetting(), hiddenApps: HiddenAppsSetting = HiddenAppsSetting(),
    doors: DoorsSetting = DoorsSetting(), projects: ProjectHome = ProjectHome(),
    jobsAtOnce: JobsAtOnce = JobsAtOnce(),
    notebook: NotebookSetting? = nil, diary: JobDiary = JobDiary(),
    routines: RoutineBook? = nil, orders: OrderBook? = nil, shows book: ShowBook = ShowBook(),
    makeTaskBrain:
      @escaping @Sendable (SosiaToolHost, _ purpose: BrainPurpose) async throws -> (brain: any Brain, lentBy: String?) =
      {
        _, _ in
        throw BrainFailure("Background tasks aren't set up.")
      },
    hookAnswers: [CodingTool: HookOffer.Answer] = [:],
    saveHook: @escaping @Sendable (CodingTool, HookOffer.Answer) -> Void = { _, _ in },
    tasksLeft: @escaping @Sendable (_ id: Int, _ byItself: Bool) -> Void = { _, _ in },
    taskNews: @escaping @Sendable ([JobNews]) -> Void = { _ in }
  ) {
    let gate = TurnGate()
    let pace = PaceSetting { [weak overlay] setting in
      Task { @MainActor in
        // Read the pace here, not when the change was made, so changes that race show the latest one.
        let pace = setting.current
        overlay?.setPace(pointerScale: pace.pointerScale)
      }
    }
    let screenDetails = ScreenDetails()
    screenDetails.refresh()
    let fence = ScreenFenceSetting { [weak overlay] setting in
      Task { @MainActor in
        // Read here, not when the change was made, so changes that race show the latest one.
        let displays = Displays.current()
        let fence = setting.current
        overlay?.setFence(tag: fence?.tag(in: displays), screen: fence?.display(in: displays)?.frame)
      }
    }
    let jobs = JobDesk(
      shown: { [weak overlay] desk in
        // Read here, not when the change was made, so changes that race show the latest one.
        Task { @MainActor in overlay?.setJobs(desk.current.jobs.map(\.card)) }
      }, news: taskNews)
    let ax = AXService()
    let stop = StopController()
    let excluded: @Sendable () -> Set<String> = { hiddenApps.current }
    let makeSnapshotter: @Sendable (AXService) -> Snapshotter = { ax in
      Snapshotter(
        ax: ax,
        isRisky: { node, app in
          RiskRules.wouldConfirmPress(
            TargetFacts(
              bundleID: app.bundleID, appName: app.name, role: node.axRole, label: node.label,
              identifier: node.identifier))
        }, excluded: excluded)
    }
    let snapshotter = makeSnapshotter(ax)
    let presenter = ToolPresenter(overlay: overlay)
    // Its own way to look, so that a review never waits behind the model's looks (plan 106).
    let review = ReviewTalk(
      desk: ReviewDesk { _ in Task { @MainActor in presenter.review?.changed() } },
      sight: .real(makeSnapshotter(AXService()), isBrowser: Browsers.isOne), film: WindowReel())
    self.review = review
    let sight = review.sight
    let shows = ShowDesk(book: book) { app in
      guard let frame = sight.window(app.pid, nil)?.frame else { return ShowDesk.Window() }
      async let read = sight.read(app, frame)
      async let area = sight.area(app, frame)
      let (words, page) = await (read, area)
      return ShowDesk.Window(title: words.title, address: words.address, area: page.rect)
    }
    self.shows = shows
    let broker = ConfirmBroker { request in presenter.present(request) }
    presenter.broker = broker
    let heard = SpokenWords()
    let log = ActionLog(folder: ActionLog.standardFolder())
    // The user's own input halts Sosia (SPEC §11): the tap's thread only flips the stop controller, first. Keys and
    // clicks that answer a confirm question are not a takeover. During a guided step the input is also the owner's
    // answer to the wait (plan 26); the wait has handed over, so it is a takeover only if Sosia is acting.
    let ownerTurn = OwnerTurn()
    // The background tasks pause on the owner's input too, and wait until they have been idle a while (plan 30).
    let pauses = TaskPauses()
    // Sosia's own shortcuts, such as mute (plan 44), still pause a step, but are not the owner doing a guided one.
    let watch = HotKeyCenter.watch
    let cardTouch = overlay.cardTouch
    let typing = overlay.typingTouch
    let appUse = AppUse(pauses.idle)
    let watcher = InputWatcher(
      isShortcut: { code, flags in watch.isOwn(KeyCombo(keyCode: code, flags: flags)) },
      isToSosia: { code, flags in typing.isOn || watch.isToSosia(KeyCombo(keyCode: code, flags: flags)) }
    ) { input in
      // The idle clock hears every input, even an answer to a question: a task waits until the owner is quiet.
      pauses.idle.input(mayReachAnApp: input.mayReachAnApp)
      appUse.input(input, isForSosia: broker.isAnswering || input.kind == .click && cardTouch.isOn)
      guard !broker.isAnswering else { return }
      pauses.input()
      // A click or a key in an app is the owner stepping in. Moving the mouse isn't: a presenter's hand rests on it.
      if let now = shows.now, !now.isOver, [.click, .key].contains(input.kind), !input.isToSosia, !input.isShortcut,
        input.kind != .click || !cardTouch.isOn
      {
        Task { @MainActor in presenter.shows?.touched() }
      }
      // Words typed to Sosia (plan 69) steer the turn, and aren't the step it showed. A step that is acting still
      // stops at any key.
      if input.isToSosia, !stop.isActing { return }
      let tookOver = stop.userInput(
        isTyping: input.kind == .key && !input.isToSosia && !input.isShortcut && !input.isSwitch)
      // A press on one of Sosia's own cards isn't the step it showed (plan 63).
      if input.kind != .click || !cardTouch.isOn { ownerTurn.input(input) }
      guard tookOver else { return }
      Task { await log.write(ActionLogEntry(kind: "pause_by_user", result: "paused")) }
      Task { @MainActor in presenter.tookOver() }
    }
    let screen = SosiaToolHost.Screen(
      point: { [weak overlay] point, label in overlay?.point(at: point, label: label) },
      highlight: { [weak overlay] rect, label, sticky, tag in
        overlay?.highlight(rect, label: label, sticky: sticky, tag: tag)
      },
      clearMarks: { [weak overlay] in overlay?.clearMarks() },
      makeRoom: { await presenter.review?.makeRoom() ?? false },
      needs: { need in presenter.needs(need) },
      movePointer: { [weak overlay] point in await overlay?.movePointer(to: point) },
      click: { [weak overlay] in overlay?.click() },
      draw: { [weak overlay] drawing in overlay?.draw(drawing) },
      write: { [weak overlay] writing in overlay?.write(writing) ?? nil },
      transcript: transcript,
      changeMarks: { [weak overlay] changes, busy in overlay?.changeMarks(changes, busy: busy) ?? MarkReport() },
      showPlan: { [weak overlay] list in overlay?.setPlan(list) },
      note: { [weak overlay] request in overlay?.note(request) },
      startNote: { [weak overlay] request in overlay?.startNote(request) ?? false },
      writeNote: { [weak overlay] id, words in overlay?.writeNote(id, words) },
      endNote: { [weak overlay] id, words in overlay?.endNote(id, words) ?? false },
      cutNote: { [weak overlay] id in overlay?.cutNote(id) },
      readyReply: { [weak overlay] in overlay?.readyReply() }, paused: { presenter.paused($0) },
      clearWidgets: { [weak overlay] in overlay?.clearWidgets() },
      resizeCards: { which, change in presenter.widgets?.resize(which, change) },
      paper: { presenter.widgets?.paper(from: $0) }, openStory: { presenter.widgets?.openStory($0) },
      readAloud: { await presenter.conversation?.readAloud($0) ?? false },
      storySites: { presenter.widgets?.storySites ?? [] },
      watch: WatchWays(
        start: { await presenter.watching?.start($0) ?? .gone }, look: { presenter.watching?.look(about: $0) },
        line: { presenter.watching.flatMap(SosiaToolHost.watchLine) },
        finish: { presenter.watching?.finish() ?? false }),
      camera: { camera in await presenter.cameras?.show(camera) ?? .gone },
      hideCameras: { names, room in presenter.cameras?.hide(names, room: room) ?? 0 },
      agents: { sessions in presenter.agents?.show(sessions) ?? false },
      setUp: { agent, need, wish in presenter.setup?.offer(agent, need, wish: wish) ?? false },
      isSetUp: { presenter.setup?.isReady($0) },
      connect: { id in await presenter.connect?(id) ?? .failed("it can't be connected here") },
      showConnectors: { name in presenter.showConnectors?(name) },
      helpNow: { presenter.helpNow?() ?? HelpNow() },
      showHelp: { place in
        // Stop may have come on the way here.
        if stop.halted == nil { presenter.showHelp?(place) }
      }, helpCard: { stop.halted == nil && presenter.helpCard?() == true },
      receipt: { job in presenter.widgets?.receipt(job) },
      picture: { picture, project in
        presenter.widgets?.picture(
          picture.data, shape: picture.shape, named: "\(picture.name), \(picture.age)", of: project) ?? false
      })
    let notes = NotesShown()
    overlay.onNotesChanged = { shown in notes.set(shown) }
    overlay.onNoteClosed = { id in notes.closed(id) }
    let foreground = Foreground()
    let sharing = SosiaToolHost.HandsSharing(lock: HandsLock(), idle: pauses.idle, foreground: foreground)
    let usingPointer: @Sendable (Bool) async -> Void = { await presenter.usingPointer($0) }
    let taskUsage = TaskUsage()
    // A task's host has its own accessibility service, snapshots, hands and stop controller; it shares the confirm
    // row, the log, the settings and the ghost pointer. It draws no marks of its own.
    let taskScreen = SosiaToolHost.Screen(
      point: { _, _ in }, highlight: { _, _, _, _ in }, clearMarks: {},
      makeRoom: { await presenter.review?.makeRoom() ?? false },
      needs: { need in presenter.needs(need) },
      movePointer: { [weak overlay] point in await overlay?.movePointer(to: point) },
      click: { [weak overlay] in overlay?.click() })
    // Research sessions (plan 32) and their guides; the tasks and the conductor share them.
    let researcher = Researcher(desk: jobs)
    let conversations = TaskConversations()
    // The tabs Sosia opened are one list, whoever opened them, so they are all read through one service (plan 109).
    let openedTabs = OpenedTabs()
    let tabWays = Hands(ax: AXService(), stop: StopController()).map(SosiaToolHost.TabWays.init)
    let makeTaskHost: @Sendable (SosiaToolHost.TaskRole, StopController) -> SosiaToolHost = { role, taskStop in
      let ax = AXService()
      return SosiaToolHost(
        parts: SosiaToolHost.Parts(
          ax: ax, snapshotter: makeSnapshotter(ax), capture: ScreenCapture(excluded: excluded),
          hands: Hands(ax: ax, stop: taskStop, usingPointer: usingPointer, shortcuts: KeyCombo.ownShortcuts),
          broker: broker, log: log,
          stop: taskStop, excluded: excluded, userWords: { role.record.all }, willAct: { watcher.resetMovement() },
          canWatch: { watcher.isRunning }, screen: taskScreen, typingEnds: { await gate.typingEnds() },
          pace: pace, replies: replies, approvals: approvals,
          notebook: notebook, diary: diary, tabWays: tabWays, openedTabs: openedTabs,
          recentWords: { role.record.recent }, ownerTurn: OwnerTurn(), fence: fence,
          screenDetails: screenDetails,
          jobs: jobs, role: .task(role), sharing: sharing, conversations: conversations,
          researcher: role.research == nil ? researcher : nil))
    }
    let noteUsage: @Sendable (PlanUsage, String) -> Void = { usage, maker in
      guard taskUsage.note(usage, maker: maker) else { return }
      Task { @MainActor in presenter.notice(TalkWords.tasksUsage(maker)) }
    }
    let handovers = Handovers(
      desk: jobs, records: HandedRecords(),
      trouble: { agent in await agent.trouble() },
      isOpen: { agent, session in await agent.isOpen(session) }, most: { jobsAtOnce.current },
      prepare: { folder in
        try ProjectFolder.make(folder)
        await Repository.begin(folder)
      }, keep: { folder, words in await Repository.keep(folder, words) },
      usage: { agent, usage in noteUsage(usage, agent.maker) }, left: tasksLeft,
      make: { start in try await start.agent.start(start) })
    let agents = AgentDesk.real.mapValues { $0.without(handovers.isOwn) }
    let runner = JobRunner(
      researched: { spec, end in researcher.researched(spec, end) }, leaving: tasksLeft, handovers: handovers
    ) { spec, ended in
      let record = OwnerRecord(spec.words)
      let taskStop = StopController()
      if let ask = spec.research {
        // A research session has no app, screen or hands: only its brain's web tools, `save_guide` and `report`.
        let research = ResearchRole(key: ask.key, app: spec.app, guides: researcher.guides)
        let role = SosiaToolHost.TaskRole(
          job: spec.id, app: spec.app, bundleID: spec.bundleID, record: record, research: research)
        let host = makeTaskHost(role, taskStop)
        let (brain, lentBy) = try await makeTaskBrain(host, .research)
        return JobSession(
          spec: researcher.beginReading(spec, lentBy: lentBy), brain: brain, host: host, stop: taskStop, record: record,
          desk: jobs, usage: noteUsage,
          ended: ended)
      }
      let role = SosiaToolHost.TaskRole(job: spec.id, app: spec.app, bundleID: spec.bundleID, record: record)
      let host = makeTaskHost(role, taskStop)
      let brain = try await makeTaskBrain(host, .task).brain
      let session = JobSession(
        spec: spec, brain: brain, host: host, stop: taskStop, record: record, desk: jobs, usage: noteUsage,
        foreground: foreground, ended: ended)
      pauses.add(spec.id, taskStop)
      let conversation = conversations.begin(spec.id)
      // `task start` refuses an app Sosia never looks at; one hidden since is as good as gone.
      let watching = await JobWatcher(
        find: { SosiaToolHost.runningApp(role).flatMap { excluded().contains($0.bundleID ?? "") ? nil : $0.pid } },
        settled: {
          Task {
            // The owner's own conversations in Codex change its window too (plan 52).
            if conversations.canRelyOnNotices(spec.id) { await session.wakeLater() } else { await session.wake() }
          }
        })
      await session.onEnd {
        pauses.remove(spec.id, taskStop)
        conversations.end(spec.id, conversation)
        await watching.stop()
      }
      return session
    }
    // A coding program's notices come to the task they are for (plan 31). Its socket is open while its hook is added.
    // They reach the sessions through one queue, in the order they came.
    let (notices, noticeFeed) = AsyncStream.makeStream(of: (id: Int, notice: HookNotice).self)
    Task.detached {
      for await (id, notice) in notices { await runner.heard(id, notice) }
    }
    let desk = HookDesk(
      tasks: { runner.hookTasks },
      titles: { pid in
        // Not even the titles of an app the owner hid while a task worked in it.
        let app = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        return app.map(excluded().contains) == true ? [] : HookDesk.windowTitles(pid)
      }, deliver: { id, notice in noticeFeed.yield((id: id, notice: notice)) },
      conversations: conversations,
      isHandedOver: handovers.owns,
      unclaimed: { notice in
        Task { @MainActor in presenter.waits?.heard(notice) }
      })
    // A first notice says that the program runs the hook: the offer keeps that (plan 50).
    let (cameFrom, cameFeed) = AsyncStream.makeStream(of: CodingTool.self)
    let hookOffers = CodingTool.allCases.map { tool in
      let hook = CodingHook.standard(tool)
      let listener = HookListener(tool: tool, socket: hook.socket) { notice in
        if notice.showsHookWorks { cameFeed.yield(tool) }
        desk.heard(notice)
      }
      return HookOffer(
        answer: hookAnswers[tool], hook: hook, saved: { saveHook(tool, $0) },
        listen: { on in
          guard on else {
            listener.stop()
            return false
          }
          do { try listener.start() } catch {
            let why = String(describing: error)
            Log.hooks.error("no \(tool.rawValue, privacy: .public) hook socket: \(why, privacy: .public)")
            return false
          }
          return true
        })
    }
    Task.detached {
      for await tool in cameFrom { hookOffers.first { $0.tool == tool }?.noticeCame() }
    }
    for offer in hookOffers { offer.listenIfAdded() }
    let messages = orders.map { orders in MessageWatch(excluded: excluded) { orders.wanted } }
    self.messages = messages
    let homeDesk = HomeDesk(home)
    homeWatch = orders.map { orders in HomeWatch(homeDesk, orders) { doors.current.home.leftOutIDs } }
    host = SosiaToolHost(
      parts: SosiaToolHost.Parts(
        ax: ax, snapshotter: snapshotter, capture: ScreenCapture(excluded: excluded),
        hands: Hands(ax: ax, stop: stop, usingPointer: usingPointer, shortcuts: KeyCombo.ownShortcuts),
        broker: broker, log: log, stop: stop,
        excluded: excluded, userWords: { heard.all },
        willAct: { watcher.resetMovement() }, canWatch: { watcher.isRunning }, screen: screen,
        turnConfirmed: { await gate.confirmed() }, typingEnds: { await gate.typingEnds() }, turnSeen: { gate.seen() },
        tell: { words in await presenter.conversation?.tell(words) ?? .begun },
        pace: pace, replies: replies,
        calling: calling, voice: voice, approvals: approvals, notebook: notebook, diary: diary, routines: routines,
        doors: doors, tabWays: tabWays, openedTabs: openedTabs, orders: orders, home: homeDesk, agents: agents,
        projects: projects,
        recentWords: { heard.recent },
        notes: notes,
        ownerTurn: ownerTurn,
        fence: fence,
        screenDetails: screenDetails, jobs: jobs, sharing: sharing,
        pause: SosiaToolHost.PauseWays(isTalking: { gate.hearsOwner }), runner: runner, latestWords: { heard.latest },
        lastSaid: { heard.last($0) }, review: review, present: shows,
        showWays: ShowWays(
          open: { presenter.shows?.window.show($0) },
          begin: { id, mode, scene in
            guard let shows = presenter.shows else { return "unavailable: Sosia can't present here" }
            return shows.begin(id, mode, scene)
          },
          goOn: { await presenter.shows?.goOn(from: $0, isShort: $1) }, pause: { presenter.shows?.pause() },
          back: { presenter.shows?.back() }, skip: { presenter.shows?.skip(isInvited: true) },
          end: { presenter.shows?.end() },
          wrapUp: { presenter.shows?.wrapUp() ?? false },
          show: { await presenter.shows?.show(place: $0, slide: $1) },
          draw: { presenter.shows?.draw($0) ?? false }, isDrawn: { presenter.shows?.isDrawn ?? false },
          acting: { presenter.shows?.acting() }, looking: { presenter.shows?.window.line }, choose: ShowDirector.choose),
        taskUsage: taskUsage, hookOffers: hookOffers, researcher: researcher,
        messageSent: { text, to, app in Task { @MainActor in messages?.sent(text, to: to, in: app) } }))
    researcher.attach(runner)
    overlay.quietSpace = { [host] screen in await host.busyMap(of: screen) }
    overlay.screenHolds = { [host] in host.screenHolds() }
    self.hookOffers = hookOffers
    self.runner = runner
    (self.projects, self.jobsAtOnce) = (projects, jobsAtOnce)
    self.foreground = foreground
    self.ownerTurn = ownerTurn
    self.gate = gate
    self.pace = pace
    self.approvals = approvals
    self.hiddenApps = hiddenApps
    self.doors = doors
    self.notebook = notebook
    self.diary = diary
    self.routines = routines
    self.orders = orders
    self.fence = fence
    self.screenDetails = screenDetails
    self.jobs = jobs
    warmer = AppWarmer(snapshotter: snapshotter)
    self.stop = stop
    self.heard = heard
    self.presenter = presenter
    self.watcher = watcher
  }
}

/// What the tools show and ask on the main actor: the confirm row, permission prompts and the paused notice.
final class ToolPresenter {
  private let overlay: Overlay
  var broker: ConfirmBroker?
  var conversation: Conversation?
  weak var widgets: WidgetHost?
  weak var cameras: CameraCards?
  /// The video that is followed (plan 119).
  weak var watching: WatchDesk?
  weak var agents: AgentCards?
  /// Gets a coding agent ready (plan 92).
  weak var setup: AgentSetup?
  /// Says that a session of the owner's waits for them (plan 87).
  weak var waits: AgentWaits?
  /// How a review stands (plan 106).
  weak var review: ReviewSign?
  /// Runs a presentation (plan 111).
  weak var shows: ShowDirector?
  /// Signs in to a service, and shows the connectors' window (plan 85).
  var connect: ((String) async -> ConnectEnd)?
  var showConnectors: ((String?) -> Void)?
  /// How Sosia is now, for its handbook, and the way to a place in its windows (plan 95).
  var helpNow: (() -> HelpNow)?
  var showHelp: ((HelpPlace) -> Void)?
  var helpCard: (() -> Bool)?
  /// Offers to ask for everything missing in one go (plan 79).
  var askAll: (() -> Void)?
  private var asked: Set<PermissionKind> = []

  init(overlay: Overlay) {
    self.overlay = overlay
  }

  /// Shows a confirm question, or (nil) takes it away. Only the user's own Return or click answers yes.
  func present(_ request: ConfirmRequest?) {
    // Sosia was stopped: a step's question that was on its way is a no, and the one about the jobs stays (plan 104).
    if let request, overlay.asksToStop {
      broker?.answer(.cancelled, to: request.id)
      return
    }
    let conversation = conversation
    // A click made by VoiceOver can't be told from a program's, so there the keys answer as ever.
    let isByClick = request?.isByClick == true && !NSWorkspace.shared.isVoiceOverEnabled
    Task { await conversation?.confirm(pending: request?.summary, isByClick: isByClick) }
    guard let request else {
      // The step's own is gone already when Stop asks about the jobs at work (plan 104).
      if !overlay.asksToStop { overlay.hideConfirm() }
      return
    }
    let card = ConfirmCard(
      summary: request.summary, facts: request.facts, button: request.button, frame: request.frame, isByClick: isByClick
    )
    overlay.showConfirm(card) { [weak self] yes in
      self?.broker?.answer(yes ? .confirmed : .cancelled, to: request.id)
    }
  }

  /// A permission the tools need: the reason first, then the system's prompt, once per launch.
  func needs(_ need: SosiaToolHost.Need) {
    ask(need == .accessibility ? .accessibility : .screenRecording)
  }

  /// Shows why, then asks for all that is missing, once per launch: one restart serves them all (plan 79).
  func ask(_ kind: PermissionKind) {
    guard Permissions.check(kind) != .granted, asked.insert(kind).inserted else { return }
    let conversation = conversation
    let askAll = askAll
    if askAll != nil { asked.formUnion(PermissionKind.allCases) }
    Task {
      await conversation?.notice(kind.reason)
      if let askAll { askAll() } else { _ = await Permissions.request(kind) }
    }
  }

  func tookOver() {
    let conversation = conversation
    Task { await conversation?.notice(TalkWords.tookOver) }
  }

  /// What becomes of the job their input paused (plan 118).
  func paused(_ news: SosiaToolHost.PauseNews) {
    let conversation = conversation
    Task { await conversation?.paused(news) }
  }

  /// A click or scroll is about to move the user's own pointer, or has done. The overlay's cards are out of its way
  /// once this returns.
  func usingPointer(_ using: Bool) async {
    await overlay.usePointer(using)
    guard using else { return }
    let conversation = conversation
    Task { await conversation?.usingPointer() }
  }

  /// A line on the island, such as the tasks' high usage (plan 30).
  func notice(_ words: String) {
    let conversation = conversation
    Task { await conversation?.notice(words) }
  }
}
