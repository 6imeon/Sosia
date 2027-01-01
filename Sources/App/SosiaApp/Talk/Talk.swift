import AXKit
import AppKit
import AudioIO
import Brain
import Hands
import Listener
import Overlay
import Safety
import Speaker
import SpeechModels
import WidgetFacts
import os

/// The talk loop's parts, made and warmed at launch (SPEC §9 point 7), and what wake and sleep do with them. Wake
/// only turns the microphone on: the brain, the voice and the speech models are already running.
final class Talk {
  let conversation: Conversation
  private let microphone: Microphone
  private let speaker: SpeakQueue
  /// The voice, which Settings and the `voice` tool change.
  private let voice: VoiceSetting
  private let brain: LaunchingBrain
  private let tools: ToolKit
  /// Makes the widgets in the model's reply (plan 57).
  private let widgets: WidgetHost
  private let cameras: CameraCards
  private let watching: WatchDesk
  private let agents: AgentCards
  private let waits: AgentWaits
  private let reviewSign: ReviewSign
  private let shows: ShowDirector
  private let setup: AgentSetup
  private let inputs: AsyncStream<ListenerInput>.Continuation
  private let inputStream: AsyncStream<ListenerInput>
  private var listening: ListeningLoop?
  private var listenerFailed = false
  /// Whether the user wants Sosia awake; wakes and sleeps run in order, each after the one before.
  private var wanted = false
  /// The settings changed while awake: the brain is made again at the next sleep, so the next wake uses them.
  private var brainStale = false
  private var last: Task<Void, Never>?
  /// The tools' own wakes and sleeps, in order, so a late wake can't leave the frame stream running while asleep.
  private var toolsLast: Task<Void, Never>?
  private let overlay: Overlay
  /// The settings, read at each wake and sleep for the chosen pace, and at each wake for the reply mode.
  private let store: SettingsStore
  /// Spoken or on-screen replies: the conversation and the `replies` tool share it.
  private let replies: ReplyModeSetting
  /// The owner's name for Sosia and call by name (plan 35): the conversation, the `call` tool and the microphone
  /// asleep share it.
  private let calling: CallSetting
  /// The name heard while Sosia slept, for the wake it starts: what came with it is the first turn.
  private var calledWith: NameCall?
  /// Wakes the app when the name is heard asleep (plan 35). The app delegate sets it: the session is its own.
  var wakeByName: (() -> Void)?
  /// The user pressed Mute on the island: the listener hears nothing until they press it again or Sosia sleeps.
  private var muted = false
  /// A voice sample is playing in Settings (plan 46): the listener hears nothing, so it can't take the sample for the
  /// owner, or wake by the name in it.
  private var hushed = false
  /// How Sosia is going to sleep, for the note the model gets on the next wake (plan 36). The app delegate sets it
  /// just before each sleep; the sleep reads it and puts it back.
  var sleepReason: SleepReason = .other
  /// When Sosia last slept keeping the conversation, while it is still kept (plan 36).
  private var keptSince: ContinuousClock.Instant?
  /// Forgets the kept conversation once the time set in Settings runs out asleep (plan 36).
  private var forgetTask: Task<Void, Never>?
  /// Asleep while background tasks run on, or a card that ended asleep is still up (plan 37): the island stays small
  /// with the task icons and Stop, and the stop keys and the input tap stay on.
  private(set) var dozing = false
  /// Told when dozing ends asleep: the app delegate hides the island and disarms the stop keys.
  var dozeEnded: (() -> Void)?
  /// The tasks whose sessions ran on at the last sleep, for the next wake's note (plan 37).
  private var ranOnAtSleep: Set<Int> = []
  /// Tasks whose sessions ended by themselves while Sosia dozed: their cards keep the island up until cleared.
  private var endedAsleep: Set<Int> = []
  /// The voices' raw levels for the overlay: the microphone's and Sosia's own.
  let levels: () -> (mic: Float, playback: Float)
  private nonisolated static let log = Logger(subsystem: "app.sosia", category: "talk")

  /// `store` is read again each time a brain is made. `settingsChanged` makes one again, so a change of brain
  /// applies from the next wake. `transcript` shows or hides the transcript box when the model asks.
  /// `settingsSaved` is told when a setting was changed outside the settings window (the voice by asking, a widget from its
  /// card), so an open one shows it.
  init(
    store: SettingsStore, overlay: Overlay, catalog: ModelCatalog = ModelCatalog(defaults: nil),
    transcript: @escaping @MainActor @Sendable (Bool) -> Void,
    settingsSaved: @escaping @MainActor @Sendable () -> Void = {},
    showSettings: @escaping @MainActor @Sendable (WidgetKind) -> Void = { _ in }
  ) {
    let settings = store.settings
    self.store = store
    let playback = Playback()
    self.overlay = overlay
    // The model's `replies` tool saves its change, as the transcript tool does, and the island follows it (plan 22).
    let replies = ReplyModeSetting(
      settings.replies,
      saved: { mode in
        Task { @MainActor in
          store.settings.replies = mode
          overlay.setQuiet(mode == .onScreen)
        }
      }, shown: { mode in Task { @MainActor in overlay.setQuiet(mode == .onScreen) } })
    // The `call` tool saves its change too (plan 35); the settings window reads it again when it next opens.
    let calling = CallSetting(settings.calling) { new in
      Task { @MainActor in store.settings.calling = new }
    }
    self.calling = calling
    let speaker = SpeakQueue(voice: settings.voiceChoice.make(), playback: playback)
    self.speaker = speaker
    let voice = VoiceSetting(
      settings.voiceChoice,
      load: { choice, atOnce in
        let voice = choice.make()
        do { try await speaker.change(to: voice, atOnce: atOnce) } catch {
          Self.log.error("The new voice didn't get ready: \(String(describing: error), privacy: .private)")
        }
        return (voice as? FallbackVoice)?.usingFallback != true
      },
      saved: { choice in
        Task { @MainActor in
          store.settings.voice = choice.rawValue
          settingsSaved()
        }
      })
    self.voice = voice
    let (called, callSink) = AsyncStream.makeStream(of: NameCall.self)
    let (tasksLeft, leftSink) = AsyncStream.makeStream(of: (id: Int, byItself: Bool).self)
    let (taskNews, newsSink) = AsyncStream.makeStream(of: [JobNews].self)
    // Each background task gets a brain of its own, with the task prompt and its own folder (plan 30); a research
    // session's has the research prompt and web tools (plan 32).
    let tools = ToolKit(
      overlay: overlay, transcript: transcript, replies: replies, calling: calling, voice: voice,
      approvals: ApprovalsSetting(settings.approvals), hiddenApps: HiddenAppsSetting(settings.hiddenApps),
      doors: DoorsSetting(settings.doors), projects: ProjectHome(settings.projects),
      jobsAtOnce: JobsAtOnce(settings.jobsAtOnce),
      notebook: NotebookSetting(
        on: settings.notebook,
        saved: { on in
          Task { @MainActor in
            store.settings.notebook = on
            settingsSaved()
          }
        }),
      diary: JobDiary(kept: settings.diary),
      routines: RoutineBook(
        isOn: settings.routines, marks: settings.routineMarks,
        saved: { on, marks in
          Task { @MainActor in
            (store.settings.routines, store.settings.routineMarks) = (on, marks)
            settingsSaved()
          }
        }),
      orders: OrderBook(
        isOn: settings.orders,
        saved: { on in
          Task { @MainActor in
            store.settings.orders = on
            settingsSaved()
          }
        }),
      shows: ShowBook(
        marks: settings.showMarks, saved: { marks in Task { @MainActor in store.settings.showMarks = marks } },
        sources: settings.showSources,
        savedSources: { sources in Task { @MainActor in store.settings.showSources = sources } }),
      makeTaskBrain: { host, purpose in
        guard purpose == .research else {
          return (try await Self.makeBrain(store, catalog, host: host, purpose: purpose), nil)
        }
        return try await Self.makeResearchBrain(store, catalog, host: host)
      },
      hookAnswers: settings.hookAnswers,
      saveHook: { tool, answer in Task { @MainActor in store.settings.hookAnswers[tool] = answer } },
      tasksLeft: { id, byItself in leftSink.yield((id: id, byItself: byItself)) },
      taskNews: { news in newsSink.yield(news) })
    self.tools = tools
    self.replies = replies
    brain = LaunchingBrain { [host = tools.host] in
      try await Self.makeBrain(store, catalog, host: host)
    }
    let stop = tools.stop
    let widgets = WidgetHost(
      screen: WidgetHost.Screen(
        start: { overlay.startWidget() }, show: { id, card, isOpen in overlay.showWidget(id, card, isOpen: isOpen) },
        close: { overlay.closeWidget($0) }, open: { NSWorkspace.shared.open($0) },
        settings: { kind in showSettings(kind) }, resize: { overlay.resizeWidget($0, $1) },
        resizeAll: { change in
          var size = change.size(from: store.settings.cardSize)
          let biggest = overlay.setCardSize(size, everyCard: true)
          // Held back by the screen's edge, it is as big as it shows: "smaller" goes on from there.
          if case (.by, .times(let asked)) = (change, size), let biggest, biggest < asked {
            size = .times(biggest)
            overlay.setCardSize(size)
          }
          store.settings.cardSize = size
          settingsSaved()
          return size
        }),
      maker: WidgetMaker(
        flights: WidgetMaker.flightAware { APIKeyStore.widget(.flight).read() },
        fares: { ask in try await FareSearch { try await Self.makeFareBrain(store, catalog) }.find(ask) },
        news: NewsReader(setting: { await store.settings.news }, address: { APIKeyStore.news($0).read() })),
      choices: { store.settings.widgets },
      save: { choices in
        store.settings.widgets = choices
        settingsSaved()
      }, isStopped: { stop.halted == .stopped }, hasKey: { !$0.needsKey || APIKeyStore.widget($0).hasKey },
      news: { store.settings.news },
      saveNews: { news in
        store.settings.news = news
        settingsSaved()
      })
    self.widgets = widgets
    tools.presenter.widgets = widgets
    let cameras = CameraCards(
      screen: CameraCards.Screen(
        start: { overlay.startWidget() }, show: { [widgets] id, card in widgets.put(id, card) },
        close: { overlay.closeWidget($0) }, player: { overlay.setWidgetPlayer($0, $1) }),
      line: tools.home,
      isAllowed: { id in
        let home = store.settings.doors.home
        return home.inUse != nil && !home.leftOutIDs.contains(id)
      }, isAway: { CameraCards.isScreenAway() })
    cameras.endWhenAway()
    self.cameras = cameras
    tools.presenter.cameras = cameras
    // The video the owner watches with Sosia (plan 119).
    let watching = WatchDesk(
      screen: WatchDesk.Screen(
        start: { overlay.startWidget() }, show: { id, card in overlay.showWidget(id, card) },
        close: { overlay.closeWidget($0) }, beside: { overlay.setWidgetBeside($0, $1) }),
      ear: AppEar(),
      checker: ClaimChecker(
        isReady: { try await Self.searcher(store)?.name },
        makeBrain: { try await Self.makeWatchBrain(store, catalog) }),
      world: WatchDesk.World(
        isHidden: { [host = tools.host] app in host.parts.excluded().contains(app.bundleID ?? "") },
        isStopped: { stop.halted == .stopped }))
    self.watching = watching
    tools.presenter.watching = watching
    let agentScreen = CardScreen(on: overlay)
    let desks = tools.host.parts.agents
    let hidden: () -> Set<String> = { [host = tools.host] in host.parts.excluded() }
    let agents = AgentCards(
      screen: agentScreen, desk: AgentDesk.all(desks),
      own: { [jobs = tools.jobs] in jobs.current.jobs.filter(\.state.isOpen).map(\.agentRow) },
      open: { target in
        switch target {
        case .session(let session): Task { [hidden = hidden()] in await AgentDesk.open(session, hidden: hidden) }
        case .own(let id): overlay.onJobAction?(id, .show)
        }
      })
    self.agents = agents
    tools.presenter.agents = agents
    let waits = AgentWaits(
      screen: agentScreen, desk: desks[CodeAgent.waiting] ?? .none, isOn: { store.settings.agentWaits },
      isInFront: { session in await AgentDesk.isInFront(session, hidden: hidden()) },
      // One soft bell: a timer's three are an alarm.
      ring: { NSSound(named: "Glass")?.play() },
      open: { session in Task { [hidden = hidden()] in await AgentDesk.open(session, hidden: hidden) } })
    self.waits = waits
    tools.presenter.waits = waits
    let setup = AgentSetup(screen: agentScreen, ring: { NSSound(named: "Glass")?.play() })
    self.setup = setup
    tools.presenter.setup = setup
    conversation = Conversation(
      brain: brain, speaker: speaker, playback: playback, heard: tools.heard, gate: tools.gate,
      timingLog: TimingLog(folder: ActionLog.standardFolder()), pace: tools.pace,
      replies: replies, calling: calling, onCalled: { call in callSink.yield(call) },
      onTurn: { [host = tools.host] words in
        stop.resume()
        return [TalkWords.today(.now), await host.newTurn(words), await widgets.turnLine().map(HowTo.disarmed)]
          .compactMap { $0 }
          .joined(separator: "\n")
      },
      onTurnSent: { [host = tools.host] in host.turnSent() },
      onSteer: { [host = tools.host] words in await host.steerNote(words) },
      onHearing: { [warmer = tools.warmer] words in warmer.heard(words) },
      onUserSpoke: { [ownerTurn = tools.ownerTurn] in ownerTurn.spoke() },
      onUserBegan: { [host = tools.host, review = tools.review] in
        host.ownerBegan()
        review.began()
      },
      review: ReviewEar(tools.review, turnBegins: { stop.resume() }),
      show: ShowEar(
        isOn: { [shows = tools.shows] in shows.isOn },
        cut: { [shows = tools.shows, presenter = tools.presenter] in
          shows.cut()
          Task { @MainActor in presenter.shows?.cut() }
        },
        called: { [presenter = tools.presenter] isSaying in
          Task { @MainActor in presenter.shows?.called(isSaying: isSaying) }
        }), watch: WatchEar(watching.words, calling: calling, finish: { @MainActor in _ = watching.finish() }),
      isPaused: { stop.halted == .userTookOver },
      onCut: { [host = tools.host] in host.replyCut() },
      onFinish: { [host = tools.host] in await host.drawingFinishes() },
      onOver: { [host = tools.host] in host.replyOver() },
      onLong: { [brain, host = tools.host] in
        guard await host.canStartAfresh(), let spare = await brain.spare() else { return nil }
        return FreshStart(
          use: {
            brain.use(spare)
            host.startedAfresh()
          }, letGo: { Task { await spare.shutdown() } })
      },
      onNote: { [host = tools.host] piece in await host.replyNote(piece) },
      onCard: { piece in await widgets.take(piece) })
    tools.presenter.conversation = conversation
    let reviewSign = ReviewSign(
      overlay: overlay, review: tools.review,
      isLooking: { [foreground = tools.foreground] in foreground.reviewing($0) },
      began: { [conversation] in
        _ = watching.finish()
        guard !store.settings.reviewed else { return }
        store.settings.reviewed = true
        Task { await conversation.notice(TalkWords.reviewSends) }
      },
      agent: { [runner = tools.runner, projects = tools.projects] review in
        guard let handovers = runner.handovers else { return nil }
        let project = SosiaToolHost.project(of: review, in: handovers.projects(in: projects.current))
        return project?.last?.agent.name ?? "an agent"
      })
    self.reviewSign = reviewSign
    tools.presenter.review = reviewSign
    shows = ShowDirector(
      overlay: overlay, desk: tools.shows, host: tools.host, conversation: conversation,
      window: ShowWindow(model: ShowModel(book: tools.shows.book), colour: { store.settings.orbColour }),
      isOnStage: { [foreground = tools.foreground] in foreground.reviewing($0) })
    tools.presenter.shows = shows
    watching.changed = { [conversation] on in
      replies.hush(on)
      if !on { Task { await conversation.watchEnded() } }
    }
    widgets.tell = { [conversation] words in await conversation.chose(words) }
    (inputStream, inputs) = AsyncStream.makeStream(of: ListenerInput.self)
    let microphone = Microphone(playback: playback, inputs: inputs)
    self.microphone = microphone
    levels = { [level = microphone.level] in (level.value, playback.level.value) }
    overlay.onWidgetAction = { [weak self, widgets, cameras, agents, waits, setup] id, action in
      switch action {
      case .idea(let row): self?.ideas?.clicked(id, row)
      case .camera: cameras.again(id)
      // The owner's own click, on a line that shows the site it goes to.
      case .source(let page): NSWorkspace.shared.open(page)
      case .agent(let row):
        agents.clicked(id, row)
        waits.clicked(id)
        setup.clicked(id, row)
      default: widgets.clicked(id, action)
      }
    }
    overlay.onWidgetClosed = { [weak self, widgets, cameras, agents, waits, setup] id in
      self?.ideas?.closed(id)
      widgets.closed(id)
      cameras.closed(id)
      watching.closed(id)
      agents.closed(id)
      waits.closed(id)
      setup.closed(id)
    }
    // The main queue runs the block on the main thread, where this object lives.
    screensObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.screensChanged() } }
    overlay.onJobAction = { [weak self] id, action in self?.jobClicked(id, action) }
    shows.wake = { [weak self] in self?.wakeByName?() }
    shows.name = { [calling] in calling.current.matcher.name }
    // Anybody in the room may ask, by its name: "Only my voice" waits until the presentation is over (plan 111).
    shows.hearsRoom = { [weak self, calling] on in
      guard let self else { return }
      if on { _ = watching.finish() }
      let isCalled: @Sendable (String) -> Bool = {
        calling.current.matcher.contains($0) || CallName.sosia.contains($0)
      }
      inputs.yield(.onlyVoice(on ? nil : ownVoice))
      inputs.yield(.waitForName(on ? isCalled : nil))
    }
    shows.window.model.name = { [calling] in calling.current.matcher.name }
    shows.window.model.ask = { [weak self, conversation, stop = tools.stop] words in
      guard await self?.goOn(words) == true else { return .notTold }
      // Until its turn is over: by then the script has changed, or it has asked something.
      repeat {
        try? await Task.sleep(for: .milliseconds(400))
      } while await !conversation.isAnswered && !Task.isCancelled
      return await conversation.isAwake && stop.halted == nil ? .done : .stopped
    }
    reviewSign.ask = { [weak self] words in Task { _ = await self?.goOn(words) } }
    setup.resume = { [weak self] agent, wish in await self?.goOn(TalkWords.agentReady(agent, wish)) ?? false }
    // Jobs Sosia was quit in the middle of (plan 87).
    tools.runner.handovers?.restore()
    Task { [weak self] in
      for await call in called { self?.heardName(call) }
    }
    Task { [weak self] in
      for await left in tasksLeft { self?.taskLeft(left.id, byItself: left.byItself) }
    }
    // The home (plan 82): the line opens with the app, so that a question needs no waiting and an order made hears of it.
    Task { [home = tools.home, account = settings.doors.home.inUse] in
      await home.use(account)
      for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification) {
        await home.nudge()
      }
    }
    if let orders = tools.orders {
      Task { [weak self] in await orders.run { [weak self] news in await self?.ordersCame(news) } }
      tools.messages?.start { [weak self] order, message in await self?.messageCame(order, message) }
      tools.homeWatch?.start { [weak self] news in
        _ = await self?.ordersCame([OrderNews(say: news.order.say, wasDue: news.wasDue)])
      }
    }
    // One loop, each batch awaited, so news keeps its order.
    Task { [weak self] in
      for await news in taskNews { await self?.taskNewsArrived(news) }
    }
  }

  /// Somebody wrote whom the owner wants to hear from (plan 81).
  private func messageCame(_ order: String, _ message: MessageNews) async {
    guard tools.orders?.wanted.contains(where: { $0.order == order }) == true else { return }
    // First, so that an answer given at once is held against it.
    tools.host.messageCame(message)
    if await ordersCame([OrderNews(say: message.said, message: message)]) { tools.host.messageGiven(message) }
  }

  /// What a standing order was waiting for has come (plan 75). Its card shows, awake or asleep; asleep, with a bell.
  @discardableResult private func ordersCame(_ news: [OrderNews]) async -> Bool {
    // Awake, but not listening yet or just gone: it rings then too.
    let isSaid = wanted ? await conversation.taskNews(news.map(JobNews.init)) : false
    for one in news { widgets.told(one, rings: !isSaid) }
    return isSaid
  }

  /// Quitting: what was dropped from a finished list goes; the rest is on disk already.
  func endReview() { tools.review.desk.close() }

  /// Sosia quits: nobody listens to the video any more.
  func endWatching() { watching.end() }

  /// A task's own news (plan 38): awake, Sosia tells the owner at the next quiet moment, and the model in the next
  /// turn's note. Asleep, the card opens by itself and the wake note says where each task is (plan 37).
  private func taskNewsArrived(_ news: [JobNews]) async {
    // A task's words may come from the app or the web: an address in them still asks.
    news.flatMap { [$0.tell, $0.question].compactMap { $0 } }.forEach(tools.host.pasted)
    guard wanted else { return }
    await conversation.taskNews(news)
  }

  // MARK: - Call by name (plan 35)

  /// Asleep, the owner said the name: wake, and what they said with it is the first turn.
  private func heardName(_ call: NameCall) {
    guard !wanted, calling.current.byName else { return }
    calledWith = call
    wakeByName?()
  }

  /// The owner changed the name or call by name in Settings. Asleep, the microphone follows at once: turned on, it
  /// asks for the microphone if it was never asked.
  func callChanged(_ new: Calling) {
    calling.reset(to: new)
    guard !wanted else { return }
    run { [self] in
      if new.byName, Permissions.check(.microphone) == .notDetermined {
        _ = await Permissions.request(.microphone)
      }
      await listenAsleep()
    }
  }

  /// Asleep, the microphone listens for the name when call by name is on, the speech models are loaded and the
  /// microphone is allowed; never asked for here. Otherwise it is off.
  private func listenAsleep() async {
    guard !wanted else { return }
    guard calling.current.byName, listening != nil, Permissions.check(.microphone) == .granted else {
      await microphone.stop()
      return
    }
    do {
      let muted = listenerMuted
      try await microphone.start(.listen, muted: muted) { _ in }
      muteAgain(after: muted)
    } catch {
      Self.log.error("The microphone didn't start for the name: \(String(describing: error), privacy: .private)")
    }
  }

  // MARK: - Only my voice (plan 83)

  /// The voice that counts from the next sound, or everybody's with nil.
  func setOwnVoice(_ voice: VoicePrint?) {
    ownVoice = voice
    if !shows.isOn { inputs.yield(.onlyVoice(voice)) }
  }
  private var ownVoice: VoicePrint?

  /// Ends a reading. In the queue with waking and sleeping.
  func stopReadingVoice() async {
    let mine = readings
    run { [self] in
      let wasForReading = await microphone.stopReading()
      // Another reading may have been asked for since, and must not be heard as talk.
      if mine == readings { setReadingVoice(false) }
      if wasForReading, wanted { await hear(nil) } else if !wanted { await listenAsleep() }
    }
    await last?.value
  }

  /// Gives the microphone's sound to the owner's reading. Sosia doesn't listen meanwhile. False when there is no
  /// microphone.
  func readVoice(_ take: @escaping @Sendable ([Float]) -> Void) async -> Bool {
    var isOn = false
    readings += 1
    let mine = readings
    setReadingVoice(true)
    run { [self] in
      if Permissions.check(.microphone) == .notDetermined { _ = await Permissions.request(.microphone) }
      guard Permissions.check(.microphone) == .granted else { return }
      do {
        try await microphone.startReading(take)
        isOn = true
      } catch {
        Self.log.error("The microphone didn't start for a reading: \(String(describing: error), privacy: .private)")
      }
    }
    await last?.value
    if !isOn, mine == readings { setReadingVoice(false) }
    return isOn
  }

  /// The owner is reading for "Only my voice": nothing they read is for Sosia.
  private var readingVoice = false
  /// How many readings have been asked for.
  private var readings = 0

  private func setReadingVoice(_ on: Bool) {
    guard on != readingVoice else { return }
    readingVoice = on
    inputs.yield(.mute(listenerMuted))
    let conversation = conversation
    Task { await conversation.reading(on) }
  }

  // MARK: - Tasks (plan 29)

  /// The conductor's phase: a background task waits while it hears, works or speaks, and while it waits on the
  /// owner, for a question or a step it showed (plan 30).
  func conductorPhase(_ phase: OverlayPhase) {
    tools.foreground.conductor(busy: [.hearing, .working, .speaking, .waiting].contains(phase))
  }

  private let launcher = AppLauncher()
  private var trying: Task<Bool, Never>?

  /// The owner clicked a button on a task's card. Show brings its app to the front; Stop ends that task: its session
  /// (plan 30), or for a task without one, the step under way if it was working, as its work ran in Sosia's turn
  /// (plan 29); Clear takes it off; an answer the task still offers goes to its session, or else to the brain, as
  /// the owner's choice.
  private func jobClicked(_ id: Int, _ action: JobAction) {
    let jobs = tools.jobs
    guard let job = jobs.current.jobs.first(where: { $0.id == id }) else { return }
    if let work = job.work, handedClicked(job, work, action) { return }
    switch action {
    case .show:
      let url =
        job.bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        ?? launcher.find(job.app)
      guard let url else { return }
      let launcher = launcher
      Task {
        do { _ = try await launcher.open(app: url) } catch { Self.log.error("show: the task's app didn't open") }
      }
    case .stop:
      let wasWorking = job.state == .working
      _ = try? jobs.change { board throws(JobBoard.Failure) in try board.stop(job.name) }
      let runner = tools.runner
      // One still being made, or waiting its turn, too (plan 55).
      if runner.ids.contains(id) {
        runner.halt(id)
      } else if wasWorking {
        tools.host.halt()
      }
    case .clear:
      jobs.remove(id)
      checkDoze()
    case .answer(let answer):
      guard job.offers(answer) else { return }
      let runner = tools.runner
      if runner.session(id) != nil {
        Task { await runner.answer(id, answer) }
        return
      }
      let conversation = conversation
      let words = TalkWords.choseAnswer(task: job.name, title: job.title, answer: answer)
      Task { await conversation.chose(words) }
    // A handed-over job's, done above.
    case .tryIt, .folder, .openAgent, .carryOn, .reply: break
    }
  }

  /// A button on a handed-over job's card (plan 87). False for one that works as any task's does.
  private func handedClicked(_ job: Job, _ work: HandedWork, _ action: JobAction) -> Bool {
    let handovers = tools.runner.handovers
    switch action {
    case .show, .folder: NSWorkspace.shared.open(work.folder)
    case .openAgent:
      Task {
        do { try await work.agent.open(work.session.text, in: work.folder) } catch {
          Self.log.error("a job's conversation didn't open")
        }
      }
    case .carryOn: Task { try? await handovers?.carryOn(job.id) }
    case .reply(let answer, let question): handovers?.answer(job.id, answer, to: question)
    case .tryIt: tryIt(job, work)
    case .clear:
      handovers?.cleared(job)
      return false
    case .stop, .answer: return false
    }
    return true
  }

  /// "Try it for me": what was made opens at once, as the owner's click asked, and the conversation is told to try it, awake
  /// or not. Sleep and Stop end it.
  private func tryIt(_ job: Job, _ work: HandedWork) {
    if !wanted { wakeByName?() }
    let conversation = conversation
    trying?.cancel()
    trying = Task {
      let built = await Task.detached { ProjectFolder.built(in: work.folder) }.value
      guard !Task.isCancelled else { return false }
      let isOpen = built.map { NSWorkspace.shared.open($0) } ?? false
      return await Self.ask(
        conversation,
        TalkWords.tryIt(
          job, folder: ProjectFolder.shown(work.folder), opened: isOpen ? built?.lastPathComponent : nil))
    }
  }

  /// "Start", on the card of an agent that is ready at last (plan 92). As with "Try it for me", Sosia wakes for it.
  private func goOn(_ words: String) async -> Bool {
    if !wanted { wakeByName?() }
    trying?.cancel()
    let work = Task { [conversation] in await Self.ask(conversation, words) }
    trying = work
    return await work.value
  }

  /// Waking takes a moment, and a question on the screen comes first.
  private static func ask(_ conversation: Conversation, _ words: String) async -> Bool {
    let end = ContinuousClock.now + tryingWait
    while ContinuousClock.now < end, !Task.isCancelled {
      if await conversation.chose(words) { return true }
      try? await Task.sleep(for: .milliseconds(250))
    }
    if !Task.isCancelled { log.error("a click on a card found no moment to be asked") }
    return false
  }

  private static let tryingWait: Duration = .seconds(20)

  /// Sosia is quitting: the jobs handed over end, and can be carried on after the next start.
  func endHandovers() { tools.runner.handovers?.haltAll() }

  /// The presentations' window, from the menu (plan 111).
  func showPresentations() { shows.window.show() }

  /// "Tell me when Claude Code needs me", where new projects go, or how many jobs run at once, changed (plan 87).
  func codingSettingsChanged() {
    tools.projects.set(store.settings.projects)
    tools.jobsAtOnce.set(store.settings.jobsAtOnce)
    if !store.settings.agentWaits { waits.end() }
  }

  // MARK: - Dozing (plan 37)

  /// A background task's session left. One that ended by itself while Sosia dozed keeps its card, and the island, up
  /// until the owner clears it or wakes Sosia.
  private func taskLeft(_ id: Int, byItself: Bool) {
    if dozing, byItself { endedAsleep.insert(id) }
    // It asked about this one too: it asks afresh about the others, or not at all.
    if overlay.asksToStop, askedAbout != handedAtWork {
      overlay.hideConfirm()
      askAboutJobs()
    }
    checkDoze()
  }

  /// Dozing ends once no session runs and no card that ended asleep is left.
  private func checkDoze() {
    guard dozing, !wanted, tools.runner.ids.isEmpty, !tools.jobs.current.holdsDoze(endedAsleep: endedAsleep) else {
      return
    }
    endDoze()
  }

  /// Dozing is over. Asleep, the island goes, and a kept conversation whose time ran out while it dozed goes too.
  private func endDoze() {
    dozing = false
    endedAsleep = []
    tools.jobs.release()
    guard !wanted else { return }
    tools.watcher.stop()
    dozeEnded?()
    forgetNow()
  }

  /// Esc twice or Stop while Sosia dozes: each task's step halts and its confirm is cancelled at once and locally
  /// (SPEC §11), its card is stopped, and the sessions end.
  ///
  /// `sparingHanded` leaves the jobs handed over at work, for `askAboutJobs`.
  func stopTasks(sparingHanded: Bool = false) {
    let spared = sparingHanded ? handedAtWork : []
    endTasks(sparingHanded: !spared.isEmpty)
    _ = try? tools.jobs.change { board throws(JobBoard.Failure) in board.stopAll(sparing: spared) }
    if dozing, spared.isEmpty { endDoze() }
  }

  private var handedAtWork: Set<Int> { tools.runner.handovers?.ids ?? [] }

  /// The jobs the question after Stop names.
  private var askedAbout: Set<Int> = []

  /// After Esc twice or Stop: Sosia itself has stopped, and the jobs handed over, which have no part of the screen, work on
  /// until the owner says (plan 104). Return or a click ends them; anything else leaves them.
  func askAboutJobs() {
    let handed = handedAtWork
    guard !overlay.asksToStop,
      let card = StopQuestion.card(for: tools.jobs.current.jobs.filter { handed.contains($0.id) })
    else { return }
    askedAbout = handed
    overlay.askToStop(card) { [weak self] yes in if yes { self?.stopTasks() } }
  }

  /// Each task's step halts and its confirm is cancelled at once and locally (SPEC §11); the sessions then end.
  private func endTasks(sparingHanded: Bool = false) {
    tools.runner.haltAll(sparingHanded: sparingHanded)
    let runner = tools.runner
    Task { await runner.endAll() }
  }

  /// Watches for screens coming and going (plan 28).
  private var screensObserver: (any NSObjectProtocol)?
  /// Whether the screen Sosia is limited to was plugged in when the screens last changed, so its going is noticed
  /// once, not at every later change.
  private var fencedScreenOnline = false

  /// A screen came or went: the names and the island's tag follow. If the screen Sosia is limited to was just
  /// unplugged while awake, Sosia stops acting at once, locally, and says why; the limit stays for when it comes
  /// back. A monitor that goes to sleep is still plugged in, so it doesn't count.
  private func screensChanged() {
    tools.screenDetails.refresh()
    tools.fence.screensChanged()
    let fence = tools.fence.current
    let online = fence.map { ScreenDetails.online().contains($0.id) } ?? false
    let unplugged = fencedScreenOnline && !online
    fencedScreenOnline = online
    // Dozing with no screen left, the island and its Stop can't be seen: the tasks end (SPEC §10).
    if dozing, NSScreen.screens.isEmpty {
      stopTasks()
      return
    }
    guard wanted, unplugged, let fence else { return }
    tools.host.halt()
    let conversation = conversation
    Task { await conversation.notice(Self.fencedScreenGone(fence.name)) }
  }

  /// The owner's default limit at a wake or sleep. A saved screen whose ID changed (after a restart or a replug) is
  /// found again by its name, and saved so.
  private func resetFence() {
    let saved = store.settings.screenFence
    let fence = saved?.rematched(names: tools.screenDetails.current.mapValues(\.name), in: Displays.current())
    if fence != saved { store.settings.screenFence = fence }
    tools.fence.set(fence)
    fencedScreenOnline = fence.map { ScreenDetails.online().contains($0.id) } ?? false
  }

  static func fencedScreenGone(_ name: String) -> String {
    "The screen \(name) was disconnected, so I've stopped. Plug it back in, or tell me to use the other screens."
  }

  /// The coding programs' hooks, for Settings (plan 31).
  var hookOffers: [HookOffer] { tools.hookOffers }

  /// What the owner asked Sosia to remember, for Settings (plan 68).
  var notebook: NotebookSetting? { tools.notebook }

  /// The owner's routines, for Settings (plan 71).
  var routines: RoutineBook? { tools.routines }
  /// Their standing orders (plan 75).
  var orders: OrderBook? { tools.orders }

  /// What Sosia did, for Settings (plan 70).
  var diary: JobDiary { tools.diary }

  /// How a conversation connects a service, and shows the window with the connectors (plan 85).
  func connectors(connect: @escaping (String) async -> ConnectEnd, show: @escaping (String?) -> Void) {
    (tools.presenter.connect, tools.presenter.showConnectors) = (connect, show)
  }

  /// How things are until Sosia sleeps, for questions about itself (plan 95).
  var pace: Pace { tools.pace.current }
  var isOnOneScreen: Bool { tools.fence.current != nil }
  var replyMode: ReplyMode { replies.current }
  var isModelForNextWake: Bool { brainStale }

  /// Questions about Sosia itself (plan 95).
  func help(now: @escaping () -> HelpNow, show: @escaping (HelpPlace) -> Void) {
    (tools.presenter.helpNow, tools.presenter.showHelp) = (now, show)
    let overlay = overlay
    ideas = IdeaCards(
      screen: CardScreen(on: overlay),
      now: now, say: { [weak self] click, words in self?.clickedIdea(click, words) ?? false }, go: show)
    tools.presenter.helpCard = { [weak self] in self?.ideas?.show() ?? false }
  }

  /// The card with things to say (plan 96).
  private(set) var ideas: IdeaCards?
  /// Wakes Sosia, for a click on a card that outlived its wake. Quietly: the room isn't heard.
  var wakeUp: ((_ quietly: Bool) -> Void)?
  /// What hears the owner has loaded.
  var canHear: Bool { listening != nil }

  private func clickedIdea(_ click: Idea.Click, _ words: String) -> Bool {
    switch click {
    case .say:
      if !wanted { wakeUp?(false) }
      // An open field would hold the steps of what they clicked. What is in it is kept.
      if overlay.isTyping { overlay.toggleTyping() }
      typed(TypedWords(text: words, isClicked: true))
      return true
    case .begin(let beginning):
      if !wanted { wakeUp?(true) }
      return overlay.startTyping(beginning)
    }
  }

  /// Sosia is quitting: no connector outlives it (plan 74).
  func endConnectors() { tools.host.endConnectors() }

  /// The line to the owner's home, for Settings (plan 82).
  var home: HomeLink { tools.home }

  func setDoors(_ doors: Doors) {
    tools.doors.set(doors)
    Task { [host = tools.host] in await host.doorsChanged() }
  }
  /// The apps Sosia never looks at changed in Settings (plan 65): from the next look on.
  func setHiddenApps(_ apps: [HiddenApp]) { tools.hiddenApps.set(apps) }

  /// The owner changed which steps ask first: it applies from the next step, even mid-task.
  func setApprovals(_ approvals: Approvals) {
    tools.approvals.set(approvals)
  }

  /// The owner chose another voice in Settings: it loads beside the one in use, and speaks from the next reply.
  func setVoice(_ choice: VoiceChoice) {
    Task { [voice] in await voice.choose(choice) }
  }

  /// A setting was saved. Asleep, the brain is made again now, warm for the next wake. Awake, the conversation
  /// keeps its brain until it sleeps.
  func settingsChanged() {
    guard !wanted else {
      brainStale = true
      return
    }
    // A kept conversation (plan 36): the new brain gets the recap. One kept past its time goes now. In the serial
    // queue, so the next wake's first turn goes to the new brain.
    let (conversation, brain) = (conversation, brain)
    if keptSince != nil {
      if keptRemaining != nil {
        run { [host = tools.host] in
          await conversation.oweRecap()
          host.startedAfresh()
        }
      } else {
        dropKept()
        run { await conversation.forget() }
      }
    }
    run { await brain.startOver() }
  }

  /// "Remember after sleep" or "Sleep when quiet" changed (plans 36 and 37). Asleep, a shorter time or Off applies
  /// at once; a longer one waits. The quiet spell's new length applies at once.
  func conversationSettingsChanged() {
    forgetNow()
    let (conversation, quiet) = (conversation, store.settings.quietSleep.duration)
    Task { await conversation.sleepWhenQuiet(after: quiet) }
  }

  // MARK: - Typing, and holding to talk (plan 69)

  /// Woken to be typed to, or by the hold-to-talk key: the room isn't heard until the owner unmutes or holds the key.
  func wakeQuietly() {
    guard !wanted else { return }
    muted = true
  }

  /// The typed messages, in order. They don't wait for the microphone, which may be asking for its permission.
  private var typedLast: Task<Void, Never>?
  /// Set at each wake: the conversation and the tools are ready.
  private var ready: Task<Void, Never>?

  /// The field opened or closed without a message. The steps wait from this moment, in every session.
  func typing(_ open: Bool) {
    if open { tools.host.ownerBegan() }
    holdSteps(open)
    let conversation = conversation
    inTypedOrder { await conversation.typing(open) }
  }

  func typed(_ words: TypedWords) {
    let (conversation, host) = (conversation, tools.host)
    inTypedOrder { [self] in
      if wanted {
        words.pasted.forEach(host.pasted)
        await conversation.typed(words)
      }
      // Only now: the steps under way must hear the words first. The field may be open again.
      holdSteps(overlay.isTyping)
    }
  }

  private func holdSteps(_ on: Bool) {
    tools.gate.typing(on)
    tools.foreground.typing(on)
  }

  private func inTypedOrder(_ work: @escaping @MainActor () async -> Void) {
    let (previous, ready) = (typedLast, ready)
    typedLast = Task { [self] in
      await previous?.value
      await ready?.value
      await toolsLast?.value
      await work()
    }
  }

  /// How long after the key is let go the microphone still counts: sound takes a moment to come through, and people let go
  /// on the last word.
  private static let holdTail: Duration = .milliseconds(250)

  /// The hold-to-talk key went down or up. The microphone hears while it is down, muted or not. In the queue with waking,
  /// so a press that wakes Sosia counts once the microphone is on.
  func hold(_ down: Bool) {
    if down {
      guard wanted, !holdDown else { return }
      holdDown = true
      overlay.setMuted(false)
    } else {
      guard holdDown else { return }
      holdDown = false
    }
    let conversation = conversation
    run { [self] in
      if down {
        guard wanted, !hushed, !readingVoice, listening != nil else { return }
        held = true
        await conversation.holdingToTalk()
        if muted { inputs.yield(.mute(listenerMuted)) }
        inputs.yield(.hold(true))
        return
      }
      // Let go, whatever came between: a question may have hushed the microphone meanwhile, which ended the hold's turn.
      if held, listening != nil {
        try? await Task.sleep(for: Self.holdTail)
        inputs.yield(.hold(false))
      }
      held = false
      guard wanted else { return }
      if muted { inputs.yield(.mute(listenerMuted)) }
      if !holdDown { overlay.setMuted(muted) }
    }
  }

  /// Mute on the island. Muted, the listener drops what it has heard and hears nothing more.
  func toggleMute() {
    muted.toggle()
    inputs.yield(.mute(listenerMuted))
    overlay.setMuted(muted)
  }

  /// A voice sample starts or has ended in Settings (plan 46). The owner's own Mute is kept, and asleep the listener
  /// goes back to hearing the name only if call by name is on.
  func hush(_ on: Bool) {
    guard on != hushed else { return }
    hushed = on
    inputs.yield(.mute(listenerMuted))
    // What was being said is dropped without an end, so the conversation must not wait for one.
    guard on, wanted else { return }
    let conversation = conversation
    Task { await conversation.listeningRestarted() }
  }

  /// The microphone started with `muted`, read before it stopped the engine running. If that has changed meanwhile, it
  /// is said again, or the old value would stand.
  private func muteAgain(after muted: Bool) {
    if listenerMuted != muted { inputs.yield(.mute(listenerMuted)) }
  }

  /// The hold-to-talk key is down, and the listener has been told so.
  private var holdDown = false
  private var held = false

  private var listenerMuted: Bool {
    Self.listenerMuted(
      muted: muted && !held, hushed: hushed || readingVoice, awake: wanted,
      byName: calling.current.byName)
  }

  /// Whether the listener should hear nothing now.
  static func listenerMuted(muted: Bool, hushed: Bool, awake: Bool, byName: Bool) -> Bool {
    hushed || (awake ? muted : !byName)
  }

  /// The last wake left the microphone off, with no speech models to hear it.
  private var leftOff = false

  /// The speech models have just been downloaded (plan 78): Sosia hears from now, without a restart.
  func hearingArrived() {
    guard listening == nil else { return }
    Task {
      listenerFailed = false
      await loadListener()
      guard !listenerFailed, leftOff else { return }
      run { [self] in await hear(nil) }
    }
  }

  /// The voice has: it is loaded in place of Apple's, from the next reply.
  func voiceArrived() { setVoice(voice.current) }

  /// Starts the brain, readies the voice and loads the speech models, each in the background.
  func warm() {
    inputs.yield(.mute(true))
    let (speaker, brain) = (speaker, brain)
    Task.detached {
      do { try await speaker.prepare() } catch {
        Self.log.error("The voice didn't get ready: \(String(describing: error), privacy: .private)")
      }
    }
    Task.detached {
      // A failure here is said on the first turn, in the brain's own words.
      do { try await brain.prepare() } catch {
        Self.log.error("The brain didn't start at launch: \(String(describing: error), privacy: .private)")
      }
    }
    Task { await loadListener() }
  }

  private func loadListener() async {
    do {
      let loop = try await Task.detached(priority: .userInitiated) {
        let models = try SpeechModelSet.load(store: try ModelStore.standard())
        return try ListeningLoop(models: models)
      }.value
      listening = loop
      let (inputStream, conversation) = (inputStream, conversation)
      Task.detached { await loop.run(inputStream) }
      Task.detached { await conversation.run(listening: loop.events) }
      // With call by name on, the name can wake Sosia from launch (plan 35).
      run { [self] in await listenAsleep() }
    } catch {
      listenerFailed = true
      Self.log.error("The speech models didn't load: \(String(describing: error), privacy: .private)")
    }
  }

  func wake() {
    // A conversation kept past its time (the timer didn't get to run, say with the Mac asleep) is forgotten first.
    let expired = keptSince != nil && keptRemaining == nil
    // It may be hours since anybody spoke. The microphone takes longer to start than this does.
    inputs.yield(.getReady)
    // Awake first, so a doze that ends here leaves the island and the stop keys alone.
    wanted = true
    // Background tasks that ran on while Sosia slept (plan 37): the note says where they are now, read before a
    // forget clears the board. The done ones leave after their tick has shown again.
    let tasksAsleep = tools.jobs.current.line(only: ranOnAtSleep)
    ranOnAtSleep = []
    if expired { dropKept() } else { stopForgetTimer() }
    if dozing { endDoze() }
    let first = calledWith
    calledWith = nil
    tools.pace.reset(to: store.settings.pace)
    resetFence()
    if muted { overlay.setMuted(true) }
    replies.reset(to: store.settings.replies)
    overlay.setQuiet(store.settings.replies == .onScreen)
    run { [self] in
      // Before the guard, so a sleep meanwhile can't skip it.
      if expired { await forgetAndStartOver() }
      // A sleep may have come while this waited its turn.
      guard wanted else { return }
      await conversation.sleepWhenQuiet(after: store.settings.quietSleep.duration)
      await conversation.wake(tasksAsleep: tasksAsleep)
      guard wanted else { return }
      startTools()
    }
    ready = last
    run { [self] in await hear(first) }
  }

  /// Turns the microphone on, unless Sosia went back to sleep. `first` is what woke it by name.
  private func hear(_ first: NameCall?) async {
    leftOff = false
    guard wanted else { return }
    if listenerFailed {
      // Nothing would hear the microphone: leave it off.
      leftOff = true
      await conversation.notice(Self.modelsMissing)
      return
    }
    if listening == nil { await conversation.notice(Self.gettingReady) }
    guard await microphoneAllowed(), wanted else { return }
    do {
      let conversation = conversation
      let muted = listenerMuted
      try await microphone.start(muted: muted) { running in await conversation.audio(running: running) }
      muteAgain(after: muted)
    } catch {
      Self.log.error("Audio didn't start: \(String(describing: error), privacy: .private)")
      await conversation.notice(TalkWords.audioStopped)
    }
    // Listening for the name asleep, the microphone switched mode: a turn it had begun is gone (plan 35).
    await conversation.listeningRestarted()
    // Woken by name (plan 35): what came with it is the first turn, once the tools are awake; the name alone
    // frees the next turn at once.
    guard let first else { return }
    if first.request != nil { await toolsLast?.value }
    guard wanted else { return }
    await conversation.called(first)
  }

  /// Stops speech and the brain at once, without waiting for a wake still under way (it may be asking for the
  /// microphone), then turns the microphone off. The conversation is kept for the time set in Settings (plan 36);
  /// otherwise one that had turns, or whose settings changed, gets a fresh, warm brain for the next wake.
  ///
  /// A quiet spell or the shortcut leaves background tasks running (plan 37): Sosia dozes, and this returns true.
  /// Stop and Esc twice end them, all but the jobs handed over, which the owner is asked about (plan 104). A sleep with no
  /// screen for the island ends those too.
  @discardableResult
  func sleep() -> Bool {
    let wasAwake = wanted
    wanted = false
    muted = false
    (held, holdDown) = (false, false)
    calledWith = nil
    trying?.cancel()
    let why = sleepReason
    sleepReason = .other
    // Hands halts and any confirm is cancelled first, at once and locally (SPEC §11). Unless they run on, the
    // tasks end with it, so none comes back stale on the next wake.
    tools.host.halt()
    watching.end()
    shows.end()
    tools.foreground.conductor(busy: false)
    // Stop ends a review and takes its list away; any other sleep pauses it. What was noted is on disk (plan 106).
    if why == .stop { tools.host.parts.openedTabs.stopped() }
    // So is what Sosia was changing itself, and the list it had put aside comes back when asked for (plan 110).
    let desk = tools.review.desk
    if why == .stop || desk.current?.isAside == true { desk.close() } else if desk.isOn { try? desk.pause(true) }
    // Only now: nothing new begins once the host has halted.
    let running = why.keepsTasks ? tools.runner.ids : why == .stop ? handedAtWork : []
    let tasksRunOn = wasAwake && !running.isEmpty
    if !tasksRunOn || !why.keepsTasks { endTasks(sparingHanded: tasksRunOn) }
    tools.pace.reset(to: store.settings.pace)
    resetFence()
    // The input tap stays on while tasks run on: the owner's input pauses them (SPEC §11).
    if !tasksRunOn { tools.watcher.stop() }
    tools.warmer.sleep()
    let host = tools.host
    // A wake that failed (no screen for the island) never woke the conversation: what is kept stays as it was, and
    // its time still runs from the sleep before (plan 36). With no island, tasks can't run on (SPEC §10).
    guard wasAwake else {
      if dozing {
        _ = try? tools.jobs.change { board throws(JobBoard.Failure) in board.stopAll() }
        ranOnAtSleep = []
        endDoze()
      }
      let keeping = keptSince != nil
      inToolsOrder { await host.sleep(keeping: keeping) }
      run { [self] in await listenAsleep() }
      return false
    }
    // Kept for the time set in Settings (plan 36): open tasks stay on the board, stopped. Otherwise they go. Tasks
    // that run on keep their cards either way (plan 37).
    let spared = tasksRunOn ? running : []
    let keep = keptFor
    var stoppedTasks: [String] = []
    if keep != nil {
      stoppedTasks = (try? tools.jobs.change { $0.stopForSleep(sparing: spared) }) ?? []
    } else {
      tools.jobs.clear(sparing: spared)
    }
    ranOnAtSleep = spared
    if tasksRunOn {
      dozing = true
      endedAsleep = []
      tools.jobs.hold()
    }
    inToolsOrder {
      // After Stop nothing more is done, not even this.
      if why != .stop { await host.tidyTabs(asleep: true) }
      await host.sleep(keeping: keep != nil)
    }
    let (conversation, brain, stale) = (conversation, brain, brainStale)
    brainStale = false
    if let keep {
      Task { await conversation.sleep(remember: true, why: why, stoppedTasks: stoppedTasks) }
      // The same brain carries on at the next wake, unless a setting changed or its connection starts over at every
      // sleep: then a new one gets the recap. In the serial queue, so the next wake's first turn goes to the new
      // brain.
      // So does a talk that got long (plan 100), unless a checklist or a diagram is kept with it.
      let mustStartOver = stale || Self.chosen(store).startsOverAtSleep
      run {
        if !mustStartOver {
          guard await conversation.isLong, await host.canStartAfresh() else { return }
        }
        await conversation.oweRecap()
        host.startedAfresh()
        await brain.startOver()
      }
      keptSince = .now
      scheduleForget(after: keep)
    } else {
      Task {
        if await conversation.sleep() || stale { Task.detached { await brain.startOver() } }
      }
    }
    // Off, or listening for the name with call by name on (plan 35).
    run { [self] in await listenAsleep() }
    return tasksRunOn
  }

  /// How long a conversation is kept after sleep (plan 36), or nil when it isn't.
  private var keptFor: Duration? { store.settings.remember.duration }

  /// What is left of the time the conversation is kept, or nil when none is kept or the time has run out.
  private var keptRemaining: Duration? {
    guard let since = keptSince, let keep = keptFor else { return nil }
    let left = keep - (.now - since)
    return left > .zero ? left : nil
  }

  private func scheduleForget(after wait: Duration) {
    forgetTask?.cancel()
    forgetTask = Task { [weak self] in
      // The continuous clock counts time the Mac is asleep, so this comes due on time across a closed lid.
      try? await Task.sleep(for: wait)
      guard !Task.isCancelled else { return }
      self?.forgetNow()
    }
  }

  /// The time set ran out asleep (plan 36): the board and the conversation go, and the brain starts over, warm for
  /// the next wake, which is a new conversation. The owner may have changed the time since the sleep: a longer one
  /// waits again.
  private func forgetNow() {
    // Not while Sosia dozes, with tasks running or a card that ended asleep up: the doze's end calls this again
    // (plan 37).
    guard !wanted, keptSince != nil, !dozing else { return }
    if let left = keptRemaining {
      scheduleForget(after: left)
      return
    }
    dropKept()
    run { [self] in await forgetAndStartOver() }
  }

  private func stopForgetTimer() {
    forgetTask?.cancel()
    forgetTask = nil
    keptSince = nil
  }

  /// No conversation is kept any more: the timer, the board and what the tools kept for it go. Running tasks keep
  /// their cards, and so do those that ended while Sosia dozed (plan 37).
  private func dropKept() {
    stopForgetTimer()
    tools.jobs.clear(sparing: tools.jobs.current.keptAtForget(running: tools.runner.ids, endedAsleep: endedAsleep))
    checkDoze()
    let host = tools.host
    inToolsOrder { host.forget() }
  }

  /// Forgets what the conversation kept and, if there was anything, starts the brain over. Awaited in the serial
  /// queue, so the next wake's first turn goes to the new brain.
  private func forgetAndStartOver() async {
    guard await conversation.forget() else { return }
    await brain.startOver()
  }

  /// What the tools ask for when a permission is missing: all of them in one go (plan 79).
  func askPermissions(with ask: @escaping () -> Void) { tools.presenter.askAll = ask }

  /// Accessibility was given while awake: Sosia notices the owner's own input from now, not from the next wake.
  /// macOS can take a moment to let the watch in.
  func accessibilityGiven() {
    Task {
      for _ in 0..<10 {
        guard wanted, !tools.watcher.start() else { return }
        try? await Task.sleep(for: .milliseconds(500))
      }
    }
  }

  /// The frame stream, and the tap that notices the user's own input (what it lacks is asked for on the first wake).
  private func startTools() {
    if !tools.watcher.start() {
      tools.presenter.ask(Permissions.check(.accessibility) == .granted ? .inputMonitoring : .accessibility)
    }
    tools.warmer.wake()
    Task { [home = tools.home] in await home.nudge() }
    let host = tools.host
    inToolsOrder { await host.wake() }
  }

  private func inToolsOrder(_ work: @escaping @Sendable () async -> Void) {
    let previous = toolsLast
    toolsLast = Task.detached {
      await previous?.value
      await work()
    }
  }

  /// Asks for the microphone on the first wake, with the reason shown first.
  private func microphoneAllowed() async -> Bool {
    switch Permissions.check(.microphone) {
    case .granted:
      return true
    case .notDetermined:
      await conversation.notice(PermissionKind.microphone.reason)
      if await Permissions.request(.microphone) == .granted { return true }
    case .denied, .notGranted:
      break
    }
    await conversation.notice(TalkWords.microphoneRefused)
    return false
  }

  private func run(_ work: @escaping @MainActor () async -> Void) {
    let previous = last
    last = Task {
      await previous?.value
      await work()
    }
  }

  static let modelsMissing =
    "Sosia can't hear yet. Settings, This Mac, downloads what it needs. You can type to it now."
  static let gettingReady = "Getting ready to listen…"
}

extension CardScreen {
  fileprivate init(on overlay: Overlay) {
    self.init(
      start: { overlay.startWidget() }, show: { id, card in overlay.showWidget(id, card) },
      close: { overlay.closeWidget($0) })
  }
}
