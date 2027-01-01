import AppKit
import Brain
import Overlay

/// The menu-bar shell: status item, wake shortcut, stop keys and the overlay.
final class AppDelegate: NSObject, NSApplicationDelegate {
  private static let wakeHotKeyID = HotKeyCenter.ID.wake
  private static let muteHotKeyID = HotKeyCenter.ID.mute
  /// The shortcuts for typing and for holding to talk that didn't register, most likely because another app has them.
  private var quietShortcutsFailed: Set<UInt32> = []
  /// The colour orb's size in the menu bar: a little larger than the template disc, as it has no outline.
  private static let menuBarOrbPoints: CGFloat = 16

  private let settingsStore = SettingsStore()
  private let modelCatalog = ModelCatalog(added: { SettingsStore().settings.connections(after: []) })
  private let session = Session()
  private let overlay = Overlay()
  private var statusItem: NSStatusItem?
  private var wakeItem: NSMenuItem?
  private var transcriptItem: NSMenuItem?
  /// The wake shortcut as shown in the menu: nil when it is not registered or the system takes it first.
  private var workingShortcut: KeyCombo?
  /// The mute shortcut didn't register at the last wake, most likely because another app has it.
  private var muteShortcutFailed = false
  private lazy var stopKeys = StopKeys(
    onStop: { [weak self] in self?.stop() }, onTaken: { [weak self] in self?.overlay.leaveJobsAtWork() })
  private lazy var talk: Talk = Talk(
    store: settingsStore, overlay: overlay, catalog: modelCatalog,
    transcript: { [weak self] shown in self?.setTranscript(shown) },
    settingsSaved: { [weak self] in self?.settingsWindow.refresh() },
    showSettings: { [weak self] kind in self?.settingsWindow.show(kind) })
  private lazy var settingsWindow: SettingsWindow = SettingsWindow(
    store: settingsStore, shortcut: { [weak self] in self?.workingShortcut },
    muteFailed: { [weak self] in self?.muteShortcutFailed ?? false },
    quietFailed: { [weak self] in self?.quietShortcutsFailed ?? [] },
    changed: { [weak self] in self?.talk.settingsChanged() },
    transcript: { [weak self] shown in self?.setTranscript(shown) },
    recordings: { [weak self] shown in self?.overlay.setShownInRecordings(shown) },
    colour: { [weak self] colour in self?.setOrbColour(colour) },
    cardSize: { [weak self] size in self?.overlay.setCardSize(size) },
    voice: { [weak self] voice in self?.talk.setVoice(voice) },
    approvals: { [weak self] approvals in self?.talk.setApprovals(approvals) },
    hidden: { [weak self] apps in self?.talk.setHiddenApps(apps) },
    doors: { [weak self] doors in self?.talk.setDoors(doors) },
    calling: { [weak self] calling in self?.talk.callChanged(calling) },
    conversationChanged: { [weak self] in self?.talk.conversationSettingsChanged() },
    codingChanged: { [weak self] in self?.talk.codingSettingsChanged() },
    hookOffers: { [weak self] in self?.talk.hookOffers ?? [] }, guides: .standard,
    notebook: { [weak self] in self?.talk.notebook }, diary: { [weak self] in self?.talk.diary },
    routines: { [weak self] in self?.talk.routines }, orders: { [weak self] in self?.talk.orders },
    showConnectors: { [weak self] in self?.connectorsWindow.show($0) }, ownVoice: ownVoice,
    catalog: modelCatalog,
    art: overlay.orbArt, hush: { [weak self] on in self?.talk.hush(on) },
    maySample: { [weak self] in self?.overlay.phase != .speaking },
    allowAll: { [weak self] in self?.permissionWalk.start() }, speech: speechSetup)
  /// The services Sosia may use, and the owner's home (plan 85).
  private lazy var connectorsWindow: ConnectorsWindow = ConnectorsWindow(
    model: ConnectorsModel(
      store: settingsStore,
      use: { [weak self] doors in
        self?.talk.setDoors(doors)
        self?.settingsWindow.refresh()
      }, home: HomeForm(link: { [weak self] in self?.talk.home }),
      newsSaved: { [weak self] in self?.settingsWindow.refresh() }),
    colour: { [settingsStore] in settingsStore.settings.orbColour })
  /// The owner's voice, for "Only my voice" (plan 83).
  private lazy var ownVoice: OwnVoice = OwnVoice(
    isOn: settingsStore.settings.onlyMyVoice,
    save: { [weak self] in self?.settingsStore.settings.onlyMyVoice = $0 },
    use: { [weak self] in self?.talk.setOwnVoice($0) },
    record: { [weak self] in await self?.talk.readVoice($0) ?? false },
    stopRecording: { [weak self] in await self?.talk.stopReadingVoice() })
  /// The hello or the hint on its way (plan 96), and whether anything has been said or shown since the wake.
  private var greeting: Task<Void, Never>?
  private var hasActivity = false
  /// The words the island asks about: were they the owner's?
  private var askedWords: String?
  /// Downloads what hearing and the voice need (plan 78).
  private let speechSetup = SpeechSetup()
  /// Asks for every missing permission in one go, with a card that says where it is (plan 79).
  private let permissionWalk = PermissionWalk()
  private let permissionPanel = PermissionPanel()
  private let trustRecheck = TrustRecheck()
  /// Debug builds only: wake at launch, so scripts can check the overlay without pressing keys.
  private let wakeOnLaunch: Bool

  init(wakeOnLaunch: Bool = false) {
    self.wakeOnLaunch = wakeOnLaunch
  }

  /// The last job gets its line in the diary (plan 70).
  func applicationWillTerminate(_ notification: Notification) {
    // Before the rest: macOS may be quitting Sosia for the restart the walk needs.
    permissionWalk.willQuit()
    talk.diary.closeAll()
    talk.endConnectors()
    talk.endHandovers()
    talk.endReview()
    talk.endWatching()
    settingsWindow.willQuit()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    // Before the menu bar orb is drawn, so it is drawn in the owner's colour.
    overlay.setOrbColour(settingsStore.settings.orbColour)
    overlay.setCardSize(settingsStore.settings.cardSize)
    buildStatusItem()
    // A key's model list, so the first brain knows the chosen model's efforts (plan 42).
    let (catalog, id) = (modelCatalog, settingsStore.settings.connection)
    Task { await catalog.refresh(id, key: { APIKeyStore.store(for: id).read() }) }
    overlay.onStop = { [weak self] in self?.stop() }
    // Dozing (plan 37): a click on the orb wakes Sosia; and once no task keeps the island up, it goes.
    overlay.onWake = { [weak self] in self?.session.wake() }
    talk.dozeEnded = { [weak self] in self?.hideIsland() }
    overlay.onTyping = { [weak self] open in self?.talk.typing(open) }
    overlay.onTyped = { [weak self] text, pasted in self?.talk.typed(TypedWords(text: text, pasted: pasted)) }
    overlay.onCaptionButton = { [weak self] in
      guard let self, let words = askedWords else { return }
      let conversation = talk.conversation
      Task { await conversation.thatWasMe(words) }
    }
    overlay.onMuteToggle = { [weak self] in self?.talk.toggleMute() }
    overlay.levelSource = talk.levels
    // Asleep with call by name on, the name wakes Sosia (plan 35).
    talk.wakeByName = { [weak self] in self?.session.wake() }
    setTranscript(settingsStore.settings.transcript)
    overlay.setShownInRecordings(settingsStore.settings.inRecordings)
    talk.connectors(
      connect: { [weak self] id in await self?.connectorsWindow.connect(id) ?? .failed("Sosia is closing") },
      show: { [weak self] name in self?.connectorsWindow.show(name) })
    talk.wakeUp = { [weak self] quietly in quietly ? self?.wakeQuietly() : self?.session.wake() }
    talk.help(
      now: { [weak self] in self?.helpFacts.now ?? HelpNow() },
      show: { [weak self] place in
        switch place {
        case .settings(let tab, let spot): self?.settingsWindow.show(tab, ring: spot)
        case .connectors(let name): self?.connectorsWindow.show(name)
        }
      })
    overlay.onWidgetsGone = { [weak self] in
      guard let self, self.session.state == .asleep, !self.talk.dozing else { return }
      self.stopKeys.disarm()
    }
    session.onChange = { [weak self] state in self?.sessionChanged(state) }
    registerWakeShortcut()
    registerQuietShortcuts()
    updateWakeTitle()
    preparePermissionWalk()
    prepareSpeechSetup()
    talk.setOwnVoice(ownVoice.voice)
    if ownVoice.isOn, ownVoice.problem == .lost {
      let conversation = talk.conversation
      Task { await conversation.hearsEveryone() }
    }
    talk.warm()
    let updates = talk.conversation.updates
    Task { [weak self] in
      for await update in updates { self?.show(update) }
    }
    let statusWindow = statusItem?.button?.window?.windowNumber ?? -1
    Log.app.info("ready; status item window \(statusWindow, privacy: .public)")
    if wakeOnLaunch {
      session.wake()
    } else if let record = settingsStore.settings.allowing, record.carriesOn() {
      // The restart that Screen Recording needs: on with what is left, or show that all is done.
      permissionWalk.carryOn(record)
    } else if !settingsStore.settings.welcomed {
      // The first launch: say how to begin. The window marks the welcome seen (plan 10).
      settingsWindow.show()
    }
  }

  /// How Sosia is now, for a question about itself (plan 95).
  private var helpFacts: HelpFacts {
    let settings = settingsStore.settings
    let connection = Connections.with(settings.connection, in: settings.connections())
    let pick = settings.pick(for: connection)
    let offers = talk.hookOffers.filter { $0.hook.state == .added }.map(\.tool)
    return HelpFacts(
      settings: settings, wake: workingShortcut,
      failedKeys: quietShortcutsFailed.union(muteShortcutFailed ? [HotKeyCenter.ID.mute] : []),
      permissions: Dictionary(uniqueKeysWithValues: PermissionKind.allCases.map { ($0, Permissions.check($0)) }),
      model: modelCatalog.entry(for: pick.model, on: connection.id)?.label ?? pick.model,
      // One the owner added is named by its address.
      connection: connection.added == nil ? connection.name : "a connection the user added",
      isModelForNextWake: talk.isModelForNextWake, pace: talk.pace, isOnOneScreen: talk.isOnOneScreen,
      replies: talk.replyMode,
      hasLearntVoice: !ownVoice.readings.isEmpty, login: MainAppLoginItem().state, speech: speechSetup.stage,
      isAtHome: HomeFolder.isLasting,
      usage: modelCatalog.usage(on: connection.id).map { window in
        let words = UsageWords(window)
        return [words.title, words.detail].compactMap(\.self).joined(separator: ", ")
      }, notices: offers.map(\.name), hearsWaits: CodeAgent.waiting.tool.map(offers.contains) ?? false,
      guides: AppGuides.standard.count,
      version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "in development")
  }

  private func prepareSpeechSetup() {
    speechSetup.onFetching = { [weak self] in self?.settingsStore.settings.fetchingSpeech = $0 }
    speechSetup.onHearing = { [weak self] in self?.talk.hearingArrived() }
    speechSetup.onVoice = { [weak self] in self?.talk.voiceArrived() }
    // Quit half way, say by the restart Screen Recording needs: the owner has already said yes to it.
    if settingsStore.settings.fetchingSpeech { speechSetup.start() } else { Task { await speechSetup.look() } }
  }

  private func preparePermissionWalk() {
    trustRecheck.start()
    talk.askPermissions { [weak self] in self?.permissionWalk.offer() }
    permissionWalk.onRecord = { [weak self] in self?.settingsStore.settings.allowing = $0 }
    permissionWalk.onShown = { [weak self] shown in
      guard let self else { return }
      if shown {
        permissionPanel.show(permissionWalk, colour: settingsStore.settings.orbColour)
      } else {
        permissionPanel.hide()
        settingsWindow.refresh()
      }
    }
    permissionWalk.onGiven = { [weak self] kind in
      guard let self else { return }
      settingsWindow.refresh()
      if kind == .accessibility, session.state == .awake {
        // Esc twice keeps the way it has worked since the wake, which needs no permission.
        talk.accessibilityGiven()
      }
    }
    permissionWalk.onDone = { [weak self] in
      guard let self, session.state == .asleep else { return }
      settingsWindow.showPermissions()
    }
  }

  private func buildStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = StatusIcon.image()
    let menu = NSMenu()
    func add(_ title: String, _ action: Selector, key: String = "", to menu: NSMenu) -> NSMenuItem {
      let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
      item.target = self
      menu.addItem(item)
      return item
    }
    let wake = add("Wake", #selector(toggleFromMenu), to: menu)
    _ = add("Settings…", #selector(openSettings), key: ",", to: menu)
    // What can be asked for aloud, or has a shortcut or a switch of its own too (plan 117).
    let more = NSMenu()
    let type = add("Type to Sosia…", #selector(typeToSosia), key: "w", to: more)
    type.keyEquivalentModifierMask = [.control, .option]
    let transcript = add("Show Transcript", #selector(toggleTranscript), to: more)
    _ = add("What Can Sosia Do?", #selector(showIdeas), to: more)
    more.addItem(.separator())
    _ = add("Presentations…", #selector(openPresentations), to: more)
    _ = add("Connectors…", #selector(openConnectors), to: more)
    menu.addItem(withTitle: "More", action: nil, keyEquivalent: "").submenu = more
    menu.addItem(.separator())
    menu.addItem(withTitle: "Quit Sosia", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    item.menu = menu
    statusItem = item
    wakeItem = wake
    transcriptItem = transcript
    // The colour orb, drawn once by the overlay's shader (plan 13). The template disc stays if Metal is missing.
    drawOrb()
  }

  /// Sosia wakes for it, so that a line of it can be said, and a new owner sees where Sosia lives.
  @objc private func showIdeas() {
    if session.state != .awake { session.wake() }
    guard session.state == .awake else { return }
    greeting?.cancel()
    talk.ideas?.show()
  }

  @objc private func toggleTranscript() {
    setTranscript(!overlay.transcriptShown)
  }

  /// Shows or hides the transcript box, from the menu, Settings or the model's `transcript` tool, and saves it.
  private func setTranscript(_ shown: Bool) {
    if settingsStore.settings.transcript != shown { settingsStore.settings.transcript = shown }
    overlay.setTranscriptShown(shown)
    transcriptItem?.state = shown ? .on : .off
    settingsWindow.refresh()
  }

  /// Shows a new orb colour from Settings at once, and draws the menu bar orb again in it (plan 22).
  private func setOrbColour(_ colour: OrbColour) {
    overlay.setOrbColour(colour)
    drawOrb()
  }

  /// For the menu bar, and for the page a sign-in ends on.
  private func drawOrb() {
    Task { [weak self] in
      guard let self, let orb = await overlay.menuBarOrb(points: Self.menuBarOrbPoints) else { return }
      statusItem?.button?.image = orb
      if let picture = await overlay.orbPicture(pixels: 380) { AnswerDesk.orb.withLock { $0 = picture } }
    }
  }

  @objc private func openPresentations() { talk.showPresentations() }

  @objc private func openConnectors() {
    connectorsWindow.show()
  }

  @objc private func openSettings() {
    settingsWindow.show()
  }

  /// ⌃Space toggles: it wakes Sosia, and pressed again while awake it sleeps, like Stop.
  private func registerWakeShortcut() {
    let combo = settingsStore.settings.wakeShortcut
    do {
      try HotKeyCenter.shared.register(combo, id: Self.wakeHotKeyID) { [weak self] in self?.toggle() }
    } catch {
      Log.keys.error("could not register the wake shortcut: \(String(describing: error), privacy: .public)")
      workingShortcut = nil
      return
    }
    switch SystemShortcuts.inputSourceShortcutClashes(with: combo) {
    case true?:
      Log.keys.warning("the system's input-source shortcut also uses the wake shortcut and takes it first")
      workingShortcut = nil
    case nil:
      Log.keys.info("the system's input-source shortcut is not recorded; it may take the wake shortcut")
      workingShortcut = combo
    case false?:
      workingShortcut = combo
    }
  }

  /// ⌃⌥W opens a field to type in, and ⌃⌥H talks while it is held (plan 69). Each wakes Sosia with the microphone muted, so
  /// they work where talking or being overheard doesn't.
  private func registerQuietShortcuts() {
    func register(_ combo: KeyCombo, _ id: UInt32, released: @escaping () -> Void = {}, _ action: @escaping () -> Void)
    {
      do { try HotKeyCenter.shared.register(combo, id: id, released: released, action: action) } catch {
        Log.keys.error(
          "could not register \(combo.display, privacy: .public): \(String(describing: error), privacy: .public)")
        quietShortcutsFailed.insert(id)
      }
    }
    register(.controlOptionW, HotKeyCenter.ID.type) { [weak self] in self?.typeToSosia() }
    register(.controlOptionH, HotKeyCenter.ID.hold, released: { [weak self] in self?.talk.hold(false) }) {
      [weak self] in
      guard let self else { return }
      self.wakeQuietly()
      self.talk.hold(true)
    }
  }

  @objc private func typeToSosia() {
    wakeQuietly()
    overlay.toggleTyping()
  }

  private func wakeQuietly() {
    guard session.state != .awake else { return }
    talk.wakeQuietly()
    session.wake()
  }

  /// While awake only, so the front app has the keys the rest of the time.
  private func registerMuteShortcut() {
    do {
      try HotKeyCenter.shared.register(settingsStore.settings.muteShortcut, id: Self.muteHotKeyID) { [weak self] in
        guard let self, self.session.state == .awake else { return }
        self.talk.toggleMute()
      }
      setMuteShortcutFailed(false)
    } catch {
      Log.keys.error("could not register the mute shortcut: \(String(describing: error), privacy: .public)")
      setMuteShortcutFailed(true)
    }
  }

  private func setMuteShortcutFailed(_ failed: Bool) {
    guard failed != muteShortcutFailed else { return }
    muteShortcutFailed = failed
    settingsWindow.refresh()
  }

  @objc private func toggleFromMenu() {
    toggle()
  }

  /// The shortcut or the menu: wakes, or sleeps.
  private func toggle() {
    if session.state == .awake { sleep(.shortcut) } else { session.wake() }
  }

  /// Esc twice or Stop: awake, everything of Sosia's stops and it sleeps; dozing, the tasks that ran on stop (plan 37).
  /// Only then are the jobs handed over asked about (plan 104).
  private func stop() {
    settingsWindow.stopSample()
    overlay.clearWidgets()
    if session.state == .awake { sleep(.stop) } else { talk.stopTasks(sparingHanded: true) }
    talk.askAboutJobs()
  }

  /// Every sleep goes through here, so the next wake can tell the model how Sosia went to sleep (plan 36).
  private func sleep(_ why: SleepReason) {
    talk.sleepReason = why
    session.sleep()
  }

  /// The first wake's hello with a few things to say, or in the first days a line when nothing has been said (plan 96).
  private func greetSoon() {
    greeting?.cancel()
    hasActivity = false
    let isFirst = settingsStore.settings.firstDays.isFirstWake
    greeting = Task { [weak self] in
      try? await Task.sleep(for: isFirst ? .milliseconds(1200) : FirstDays.quiet)
      // Nothing can be said to it until it listens.
      while !Task.isCancelled, let self, !talk.canHear, !hasActivity { try? await Task.sleep(for: .milliseconds(300)) }
      guard !Task.isCancelled, let self, session.state == .awake, !hasActivity, !overlay.isTyping, !overlay.hasWidgets
      else { return }
      let now = helpFacts.now
      let name = settingsStore.settings.byName ? settingsStore.settings.name : nil
      // Somebody who still has something to put right needs that, not a hint.
      guard now.isReady else { return }
      if isFirst {
        settingsStore.settings.firstDays.begin()
        // The line first: the card goes under it.
        overlay.showCaption(Caption(.sosia, FirstDays.hello))
        talk.ideas?.show(first: true)
      } else if let line = settingsStore.settings.firstDays.next(.now, now, name: name) {
        overlay.showCaption(Caption(.sosia, line))
      }
    }
  }

  private func updateWakeTitle() {
    let verb = session.state == .awake ? "Sleep" : "Wake"
    wakeItem?.title = workingShortcut.map { "\(verb) (\($0.display))" } ?? verb
  }

  /// What the conversation shows. What is said goes to the transcript; the island shows notices only, and most stay
  /// until the user speaks or another replaces them. With replies on screen, the reply is a note of its own (plan 56).
  private func show(_ update: Conversation.Update) {
    // The transcript keeps what was said even as Sosia goes to sleep: the last line's final words, or its drop,
    // come after Stop, and the box shows them again on the next wake.
    switch update {
    case .line(let line):
      overlay.putTranscriptLine(line)
      if line.source == .you, session.state == .awake { overlay.showCaption(nil) }
      return
    case .dropLine(let id):
      overlay.dropTranscriptLine(id)
      return
    default: break
    }
    guard session.state == .awake else { return }
    switch update {
    case .notice(nil), .notice(Talk.gettingReady), .wasThatYou(nil), .phase(.listening, _, _), .phase(.idle, _, _):
      break
    default: hasActivity = true
    }
    switch update {
    case .line, .dropLine: break
    case .phase(let phase, let step, let isOwners):
      // Only one voice speaks (SPEC §6.4): Sosia's own comes first.
      if phase == .speaking { settingsWindow.stopSample() }
      overlay.setPhase(phase, step: step, isOwners: isOwners)
      talk.conductorPhase(phase)
    case .notice(let text):
      askedWords = nil
      overlay.showCaption(text.map { Caption(.sosia, $0) })
    case .wasThatYou(let words?):
      askedWords = words
      overlay.showCaption(Caption(.sosia, "Was that you? “\(words)”", button: "Yes, that was me"))
    case .wasThatYou(nil):
      if askedWords != nil { overlay.showCaption(nil) }
      askedWords = nil
    case .reply(let reply): overlay.showReply(reply)
    case .announce(let text): overlay.announce(text)
    // Background tasks run on while Sosia sleeps (plan 37), so nothing holds it awake.
    case .idle: sleep(.idle)
    }
  }

  private func sessionChanged(_ state: SessionState) {
    settingsWindow.stopSample()
    switch state {
    case .awake:
      // No screen to show the island (and its Stop) on: don't stay awake without a visible Stop (SPEC §10).
      guard overlay.wake() else {
        sleep(.other)
        return
      }
      stopKeys.arm()
      registerMuteShortcut()
      talk.wake()
      greetSoon()
    case .asleep:
      greeting?.cancel()
      // Asleep or dozing there is nothing to mute: ⌃⌥M goes back to the front app (plan 44).
      HotKeyCenter.shared.unregister(id: Self.muteHotKeyID)
      // Speech and the brain stop first, at once and without the model (SPEC §11). With background tasks running
      // on, Sosia dozes: the island stays small with them and Stop, and the stop keys stay armed (plan 37).
      if talk.sleep() { overlay.doze() } else { hideIsland() }
    }
    updateWakeTitle()
    Log.app.info("session \(String(describing: state), privacy: .public)")
  }

  /// Fully asleep: the island goes and the stop keys are off, unless a widget is still up for them to take away.
  private func hideIsland() {
    if !overlay.hasWidgets { stopKeys.disarm() }
    overlay.sleep()
  }
}
