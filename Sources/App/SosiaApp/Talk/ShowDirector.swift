import AXKit
import AppKit
import Eyes
import Overlay
import Safety

/// Runs a presentation on the screen and in the voice (plan 111): the surround and the light, the buttons, and the way out to
/// a question and back.
final class ShowDirector {
  private let overlay: Overlay
  private let desk: ShowDesk
  private let host: SosiaToolHost
  private let conversation: Conversation
  /// Background tasks wait, or go on.
  private let isOnStage: (Bool) -> Void
  /// Wakes Sosia, for a click in the window while it sleeps.
  var wake: () -> Void = {}
  /// Everybody in the room is heard, or only whom the owner chose again.
  var hearsRoom: (Bool) -> Void = { _ in }
  /// What Sosia is called now.
  var name: () -> String = { CallName.standard }
  /// The script's window.
  let window: ShowWindow

  private var run: ShowRun?
  private var going: Task<Void, Never>?
  private var following: Task<Void, Never>?
  private var waiting: Task<Void, Never>?
  /// After its name alone: the floor isn't left open for whatever is said next.
  private var closing: Task<Void, Never>?
  /// Anybody may ask without its name just now.
  private var isFloorOpen = false
  /// The owner took the mouse or a key: it goes on only when they say so.
  private var isTheirs = false
  /// The window's place is followed, rather than a slide or a title.
  private var showsWindow = false
  /// The slide on show, to come back to when a question took the room into the product.
  private var slideShown: (number: Int, picture: CGImage)?
  /// What is lit in the window (Quartz), for the picture a check takes.
  private var lit: CGRect?
  private let camera = WindowCamera()
  /// Pictures this check has: the same page with the same thing lit needs only one.
  private var taken: Set<String> = []
  /// Of a check: what the page had before its last step.
  private var pageBefore: Set<String> = []
  /// The closing words are being said.
  private var isClosing = false
  /// Something else was brought on the screen for a question.
  private var isAway = false
  /// The owner's click, or their approval, covers the pages the script opens.
  private var mayOpen = false
  /// Which of the places was last in front.
  private var placed: Int?
  /// The display stays on for as long as it is on: people look at it and nobody touches the Mac.
  private var awakeScreen: (any NSObjectProtocol)?
  private var area: (window: CGRect, area: CGRect?, read: ContinuousClock.Instant)?

  private static let step: Duration = .milliseconds(200)
  /// How long after its name a question may take to begin.
  private static let askWait: Duration = .seconds(8)
  /// Between an answer and the script, as a person would.
  private static let breath: Duration = .milliseconds(900)
  /// How long the people there may take to answer what it asked.
  private static let roomWait: Duration = .seconds(4)
  /// After the last scene, how long a question needs no name: people have to think of the first one.
  private static let firstQuestion: Duration = .seconds(45)
  private static let nextQuestion: Duration = .seconds(12)
  /// The title, once the recorder runs.
  private static let recordingLead: Duration = .milliseconds(1_500)
  /// Until a page that was just changed is drawn.
  private static let settle: Duration = .milliseconds(350)
  private static let areaLife: Duration = .seconds(1)
  private static let wakeWait: Duration = .seconds(12)

  init(
    overlay: Overlay, desk: ShowDesk, host: SosiaToolHost, conversation: Conversation, window: ShowWindow,
    isOnStage: @escaping (Bool) -> Void
  ) {
    (self.overlay, self.desk, self.host, self.conversation) = (overlay, desk, host, conversation)
    (self.window, self.isOnStage) = (window, isOnStage)
    window.model.begin = { [weak self] id, mode, scene in
      if let trouble = self?.begin(id, mode, scene, isClick: true) { self?.window.model.message = trouble }
    }
    window.model.hear = { [weak self] in self?.hear($0) }
  }

  var isOn: Bool { run != nil }

  // MARK: - Begin and end

  /// Sets it going once Sosia has stopped talking; from a click, at once. What is wrong, or nil.
  func begin(_ id: String, _ mode: ShowRun.Mode, _ scene: Int, isClick: Bool = false) -> String? {
    guard run == nil else { return "One is on already." }
    guard let entry = desk.book.read(id) else { return "It isn't there any more." }
    if let trouble = entry.show.trouble { return trouble }
    guard mode != .show || entry.isApproved else { return "It has to be approved first." }
    let slides = entry.show.deck == nil ? nil : desk.book.slides(id)
    // A page the script opens is one the owner approved by its address, or clicked to try.
    mayOpen = isClick || entry.isApproved
    let run = ShowRun(entry.show, mode: mode, from: scene, hooks: hooks(slides))
    run.changed = { [weak self] in self?.changed() }
    self.run = run
    desk.set(ShowDesk.Now(id: id, show: entry.show, mode: mode, place: run.place))
    isOnStage(true)
    // In a recording only the owner is there.
    hearsRoom(!entry.show.isRecorded)
    (isClosing, isAway, placed, isTheirs, isFloorOpen) = (false, false, nil, false, false)
    desk.startAfresh()
    awakeScreen = ProcessInfo.processInfo.beginActivity(
      options: [.idleDisplaySleepDisabled, .userInitiated], reason: "Sosia is presenting")
    window.hide()
    taken = []
    showsWindow = false
    overlay.present(.title(entry.show.title, entry.show.audience.map { "For \($0)" }))
    follow()
    if mode == .show, entry.show.isRecorded {
      desk.cut()
      showBar(note: "Start your recording, then press Go on.")
      return nil
    }
    showBar()
    go(atOnce: isClick)
    return nil
  }

  private func go(atOnce: Bool) {
    (isTheirs, isFloorOpen) = (false, false)
    closing?.cancel()
    going?.cancel()
    going = Task { [weak self] in
      guard let self, let run else { return }
      if run.state == .ready, run.mode == .show, run.show.isRecorded { try? await Task.sleep(for: Self.recordingLead) }
      if atOnce { await awake() } else if run.state != .ready { try? await Task.sleep(for: Self.breath) }
      // Stopped meanwhile: that stands.
      guard self.run === run, !Task.isCancelled else { return }
      host.parts.stop.resume()
      if run.state == .ready { await getReady(run) }
      guard self.run === run, !Task.isCancelled else { return }
      guard await conversation.beginShow(atOnce: atOnce), !Task.isCancelled, self.run === run else {
        if self.run === run, !Task.isCancelled { showBar(note: "\(name()) couldn't begin. Press Go on.") }
        return
      }
      desk.change { ($0.isRunning, $0.trouble, $0.spot, $0.spotPlace, $0.asked) = (true, nil, nil, nil, nil) }
      comeBack()
      await run.run()
      guard self.run === run else { return }
      // The owner held it, or it goes on already: nothing more comes of this one.
      guard !Task.isCancelled else {
        if isTheirs { await noteSpot() }
        return
      }
      await stood(run)
    }
  }

  /// What was on before a question took the room elsewhere.
  private func comeBack() {
    if let slideShown, showsWindow || isAway {
      showsWindow = false
      overlay.light(nil)
      overlay.present(.slide(slideShown.picture))
    } else if isAway, placed != nil {
      showWindow()
    }
    isAway = false
  }

  /// Every product the script goes to is opened behind the title, each in its own tab, so that nobody watches one load. What
  /// can't be opened is said when the script gets there.
  private func getReady(_ run: ShowRun) async {
    let places = run.show.gone.map { run.show.stage.places[$0] }.filter { $0.sites != nil }
    guard !places.isEmpty else { return }
    for place in places {
      guard self.run === run, !Task.isCancelled, host.parts.stop.halted == nil else { return }
      _ = await host.showStep(ShowStep(fields: ["do": ShowStep.go, "to": place.label]), mayOpen: mayOpen)
    }
    await host.closeOldTabs()
  }

  private func awake() async {
    guard await !conversation.isAwake else { return }
    wake()
    let end = ContinuousClock.now + Self.wakeWait
    while await !conversation.isAwake, .now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
  }

  /// It paused, or every scene has been shown.
  private func stood(_ run: ShowRun, isInvited: Bool = false) async {
    switch run.state {
    case .paused(.room):
      let asked = run.show.lines(ofScene: run.place.scene).prefix(run.place.beat).last?.beat.say
      let before = run.show.lines(ofScene: run.place.scene - 1).last?.beat.say
      desk.change { $0.asked = asked ?? before }
      await noteSpot()
      showBar(note: "Your turn. No name needed.", isFree: true)
      guard !Task.isCancelled, await conversation.giveFloor() else { return }
      // They stepped in as it was given.
      guard self.run === run, !Task.isCancelled else { return await conversation.takeFloor() }
      goOnUnlessAsked(after: Self.roomWait)
    case .paused(let why):
      if why != .cut { await conversation.hushShow() }
      await noteSpot()
    case .over:
      // The last thing stays up until the owner ends it: there may be questions, and a recorder to stop.
      guard run.mode != .check else { return end() }
      let isLive = !run.show.isRecorded
      if isLive, !isInvited, !run.show.invites, await conversation.sayOfShow(ShowRun.questions) {
        _ = await conversation.toldIsHeard()
      }
      await conversation.endShow()
      guard self.run === run, !Task.isCancelled, !isClosing else { return }
      desk.change { ($0.isRunning, $0.isOver) = (false, true) }
      await noteSpot()
      showBar()
      if isLive { takeQuestions(run) }
    case .ready, .running: break
    }
  }

  /// After the last scene anybody may ask, and asks on, without its name. After a silence it needs the name again: by then
  /// people talk among themselves.
  private func takeQuestions(_ run: ShowRun) {
    waiting?.cancel()
    waiting = Task { [weak self, conversation] in
      var wait = Self.firstQuestion
      while !Task.isCancelled {
        // The answer before is over.
        while await !conversation.isAnswered, !Task.isCancelled { try? await Task.sleep(for: Self.step) }
        guard let self, !Task.isCancelled, self.run === run, run.state == .over else { return }
        if await conversation.giveFloor() {
          closing?.cancel()
          showBar(note: "Ask away. No name needed.", isFree: true)
          isFloorOpen = true
          let isQuiet = await isQuiet(for: wait)
          guard !Task.isCancelled else { return }
          isFloorOpen = false
          if isQuiet { await conversation.takeFloor() }
          showBar()
        }
        wait = Self.nextQuestion
        // Until the next is asked, by name.
        while await conversation.isAnswered, !Task.isCancelled { try? await Task.sleep(for: Self.step) }
      }
    }
  }

  /// Nobody said a thing for so long. False: something was asked, or it was cancelled.
  private func isQuiet(for wait: Duration) async -> Bool {
    var quiet = Duration.zero
    while quiet < wait {
      try? await Task.sleep(for: Self.step)
      guard !Task.isCancelled else { return false }
      switch await conversation.asking() {
      case .asked: return false
      case .speaking: quiet = .zero
      case .waiting: quiet += Self.step
      }
    }
    return true
  }

  /// The closing words, once there are no more questions. What was shown last stays. False: there are none, or they were said.
  @discardableResult func wrapUp(isClick: Bool = false) -> Bool {
    guard let run, run.state == .over, !run.show.isRecorded, !isClosing, desk.now?.isClosed == false,
      let close = run.show.close, !close.isEmpty
    else { return false }
    (isClosing, isFloorOpen) = (true, false)
    comeBack()
    waiting?.cancel()
    going?.cancel()
    if isClick { host.parts.stop.resume() }
    going = Task { [weak self, conversation] in
      _ = await self?.returnToSpot(run)
      var isSaid = false
      if await conversation.beginShow(atOnce: isClick), !Task.isCancelled, await conversation.sayOfShow(close) {
        isSaid = await conversation.toldIsHeard()
        await conversation.endShow()
      }
      guard let self, self.run === run, !Task.isCancelled else { return }
      isClosing = false
      if isSaid { desk.change { $0.isClosed = true } } else { takeQuestions(run) }
      showBar()
    }
    return true
  }

  /// Another of the places, or a slide, for a question. What was on comes back when the script goes on.
  func show(place: String?, slide: Int?) async -> String? {
    guard let run, run.state != .running, let id = desk.now?.id else {
      return "busy: the script is running; pause first"
    }
    if let slide {
      let (file, size) = (desk.book.slides(id), overlay.presentPixels)
      guard run.show.deck != nil,
        let picture = await Task.detached(operation: { Slides.picture(slide, of: file, fitting: size) }).value
      else { return "not_found: there is no slide \(slide)" }
      guard self.run === run else { return "not_found: it is over" }
      (isAway, showsWindow) = (true, false)
      overlay.light(nil)
      overlay.present(.slide(picture))
      return nil
    }
    isAway = true
    let went = await host.showStep(ShowStep(fields: ["do": ShowStep.go, "to": place ?? ""]), mayOpen: mayOpen)
    guard self.run === run else { return "not_found: it is over" }
    if case .trouble(let words) = went { return "not_there: \(words)" }
    guard went == .done else { return "cancelled_by_user: they took over" }
    arrived()
    return nil
  }

  /// A diagram that answers a question, in place of what was on. That comes back when the script goes on, or with the next step
  /// in the product.
  func draw(_ board: PresentBoard) -> Bool {
    guard let run, run.state != .running else { return false }
    (isAway, showsWindow) = (true, false)
    overlay.light(nil)
    overlay.present(.board(board))
    return true
  }

  var isDrawn: Bool { run != nil && overlay.showsBoard }

  /// The hole and the name follow at once.
  private func arrived() {
    area = nil
    if showsWindow { Task { await self.place() } } else { showWindow() }
  }

  /// A line of the script in Sosia's voice, for the owner reading it.
  private func hear(_ words: String) {
    guard run == nil else { return }
    going?.cancel()
    going = Task { [weak self, conversation] in
      guard let self else { return }
      await awake()
      guard await conversation.beginShow(atOnce: true), !Task.isCancelled else { return }
      _ = await conversation.sayOfShow(words)
      await conversation.endShow()
    }
  }

  func end() {
    guard let run else { return }
    self.run = nil
    // Esc leaves it before its end.
    let isFinished = run.state == .over
    run.end()
    going?.cancel()
    following?.cancel()
    waiting?.cancel()
    closing?.cancel()
    (going, following, waiting, closing, area, slideShown, lit) = (nil, nil, nil, nil, nil, nil, nil)
    // What is still being read or drawn must not come up after it.
    (showsWindow, isAway) = (false, false)
    let id = desk.now?.id
    desk.set(nil)
    if let awakeScreen { ProcessInfo.processInfo.endActivity(awakeScreen) }
    awakeScreen = nil
    isOnStage(false)
    hearsRoom(false)
    overlay.light(nil)
    overlay.present(nil)
    overlay.presentBar(nil)
    // Hushed before the window comes back: it may ask Sosia at once to put right what the check found, and that isn't to be cut.
    Task { [conversation] in
      await conversation.hushShow()
      await conversation.showEnded()
      back(from: run, id, isFinished: isFinished)
    }
  }

  /// To the script's window, after a check or a rehearsal.
  private func back(from run: ShowRun, _ id: String?, isFinished: Bool) {
    guard run.mode != .show, let id, self.run == nil else { return }
    let isWhole = run.place.scene >= run.show.scenes.count
    if run.mode == .check, isWhole {
      let show = run.show
      desk.book.pictures(id).keepOnly(
        Set(show.scenes.enumerated().flatMap { index, scene in scene.beats.indices.map { show.sight(index, $0) } }))
    }
    // Back to the script, with what the check found.
    window.show(id)
    if run.mode == .check {
      desk.setFound(run.troubles, id)
      window.model.checked(run.troubles, isWhole: isFinished)
    }
  }

  // MARK: - On the way

  /// The owner used the mouse or a key in an app: it is theirs until they press Go on.
  func touched() {
    guard let run, run.mode != .check else { return }
    switch run.state {
    case .running:
      isTheirs = true
      pause(.cut)
    case .paused:
      // It was about to go on by itself.
      isTheirs = true
      going?.cancel()
      waiting?.cancel()
      showBar()
      closeFloor()
    case .ready, .over: break
    }
  }

  func pause(_ why: ShowRun.Pause = .asked) {
    guard let run, run.state == .running else { return }
    run.pause(why)
    desk.cut()
    Task { [conversation] in await conversation.hushShow() }
  }

  /// Its reply was cut: the owner spoke.
  func cut() { run?.pause(.cut) }

  /// Somebody said its name and nothing more: it listens, and goes on by itself when no question comes.
  func called(isSaying: Bool) {
    guard let run else { return }
    if run.state != .over { run.pause(.cut) }
    // After the last scene it listens anyway for a while.
    guard !isFloorOpen else { return }
    showBar(note: "Listening. Ask away.")
    // Paused by hand, or at a step that wouldn't go, it doesn't go on by itself.
    if isSaying, !isTheirs, run.state == .paused(.cut) || run.state == .paused(.room) {
      return goOnUnlessAsked(after: Self.askWait)
    }
    closeFloor()
  }

  /// In a while its name is needed again, when nobody asks.
  private func closeFloor() {
    closing?.cancel()
    closing = Task { [weak self, conversation] in
      guard await self?.isQuiet(for: Self.askWait) == true else { return }
      await conversation.takeFloor()
      self?.showBar()
    }
  }

  /// The floor is theirs; when nobody takes it, on with the script.
  private func goOnUnlessAsked(after wait: Duration) {
    waiting?.cancel()
    waiting = Task { [weak self] in
      guard await self?.isQuiet(for: wait) == true else { return }
      guard let self, let run, !isTheirs, run.state == .paused(.cut) || run.state == .paused(.room) else { return }
      go(atOnce: true)
    }
  }

  /// On from where it stopped, or from a scene. `isClick`: the owner sees where it is and wants it; for the model it must be
  /// where it stopped.
  func goOn(from scene: Int? = nil, isShort: Bool = false, isClick: Bool = false) async -> String? {
    guard let run else { return "not_found: no presentation is on" }
    if isShort { run.shorten() }
    isTheirs = false
    if isClick { host.parts.stop.resume() }
    if let scene {
      guard run.show.scenes.indices.contains(scene) else { return "bad_args: there is no such scene" }
      if run.state == .over { return "it is over: end it, then run it from that scene" }
      run.go(to: scene)
    } else if let trouble = await returnToSpot(run) {
      return trouble
    } else if run.state == .over {
      comeBack()
      return
        "it is over: every scene has been shown, and what was on before is back. end it only when they ask for that"
    } else if !isClick, slideShown == nil, let was = desk.now?.spot, let now = await address(), now != was {
      // It would do its next step on another page.
      return
        "not_there: the window is at \(now), and it stopped at \(was). Go back there first, then go_on; or go_on with from: "
        + "\(run.place.scene + 1) begins this scene again"
    }
    // A click of theirs while it was on its way back: that holds.
    guard self.run === run, !isTheirs else { return "cancelled_by_user: they took over" }
    if run.state != .running { go(atOnce: isClick) }
    return nil
  }

  /// A question took the room into another of the products: back to where the script stopped. Nil: it is there.
  private func returnToSpot(_ run: ShowRun) async -> String? {
    guard slideShown == nil, let at = desk.now?.spotPlace, await host.placeNow() != at,
      run.show.stage.places.indices.contains(at)
    else { return nil }
    let went = await host.showStep(
      ShowStep(fields: ["do": ShowStep.go, "to": run.show.stage.places[at].label]), mayOpen: mayOpen)
    guard self.run === run else { return "not_found: it is over" }
    if case .trouble(let words) = went { return "not_there: \(words)" }
    guard went == .done else { return "cancelled_by_user: they took over" }
    arrived()
    return nil
  }

  func back() { move { $0.back() } }
  /// Past the last scene the questions begin. `isInvited`: the reply it is part of asks for them.
  func skip(isInvited: Bool = false) {
    guard let run, run.state != .over else { return }
    let wasRunning = run.state == .running
    move { $0.skip() }
    // What was running comes to its end by itself.
    guard run.state == .over, !wasRunning else { return }
    desk.change { ($0.isRunning, $0.isOver) = (false, true) }
    going?.cancel()
    Task { await stood(run, isInvited: isInvited) }
  }

  private func move(_ change: (ShowRun) -> Void) {
    guard let run else { return }
    if run.state == .running { pause() }
    change(run)
    desk.change { ($0.spot, $0.spotPlace) = (nil, nil) }
  }

  /// Where the window is, to come back to.
  private func spot() async -> String? { showsWindow ? await address() : nil }

  /// The page or window in front, also while a slide or a drawing covers it.
  private func address() async -> String? {
    guard let app = host.parts.frontWindow(), desk.stage.current?.allows(app) == true else { return nil }
    let window = await desk.window(app)
    // A part of a page that is only scrolled to is the same page.
    return window.address.map { String($0.prefix { $0 != "#" }) } ?? window.title
  }

  private func noteSpot() async {
    let (spot, at) = (await spot(), showsWindow ? await host.placeNow() : nil)
    desk.change { if $0.spot == nil { ($0.spot, $0.spotPlace) = (spot, at) } }
  }

  private func did(_ deed: PresentDeed) {
    switch deed {
    case .pause: pause()
    case .goOn: resume()
    case .back:
      let wasRunning = run?.state == .running
      back()
      if wasRunning { resume() }
    case .skip:
      // A step that wouldn't go is only left out; else the scene is.
      if case .paused(.trouble) = run?.state { run?.leaveStep() } else { skip() }
      if run?.state != .over { resume() }
    case .close: wrapUp(isClick: true)
    case .end: end()
    }
  }

  private func resume() { Task { if let trouble = await goOn(isClick: true) { showBar(note: trouble) } } }

  // MARK: - What is seen

  private func changed() {
    guard let run else { return }
    desk.change {
      $0.place = run.place
      $0.left = .init(whole: run.left(isShort: false), short: run.left(isShort: true))
      if run.state != .running { $0.isRunning = false }
      if case .paused(.trouble(let words)) = run.state { $0.trouble = words }
    }
    if run.state != .running { overlay.light(nil) }
    showBar()
  }

  /// `isFree`: what is said next needs no name.
  private func showBar(note: String? = nil, isFree: Bool = false) {
    guard let run, run.mode != .check || run.state != .over else { return }
    var note = note
    if case .paused(.trouble(let words)) = run.state {
      note = "\(words). Put it right and press Go on, or skip the step."
    }
    let isOver = run.state == .over
    if isOver, note == nil { note = run.show.isRecorded ? "Stop your recording, then press End." : nil }
    let count = run.show.scenes.count
    let line =
      isOver
      ? run.show.isRecorded || desk.now?.isClosed == true ? "Finished" : "Questions"
      : "\(run.mode == .check ? "Checking " : "")\(min(run.place.scene + 1, count)) of \(count) · \(run.scene?.title ?? "")"
    overlay.presentBar(
      PresentState(
        line: line, note: note, isPaused: run.state != .running, isOver: isOver,
        hasClose: isOver && !run.show.isRecorded && desk.now?.isClosed == false && run.show.close?.isEmpty == false,
        hint: run.mode == .check || run.show.isRecorded || isFree ? nil : "Say “\(name())” and ask")
    ) { [weak self] in
      self?.did($0)
    }
  }

  private func hooks(_ slides: URL?) -> ShowRun.Hooks {
    ShowRun.Hooks(
      tell: { [conversation] words in await conversation.sayOfShow(words) },
      heard: { [conversation] in await conversation.toldIsHeard() },
      slide: { [weak self] number in await self?.slide(number, of: slides) ?? .cut },
      step: { [weak self] step in
        guard let self else { return .cut }
        // The page is seen while something is done on it, but not while the first one is still opening.
        if !step.arrives {
          await bringForward()
          slideShown = nil
          showWindow()
        }
        if run?.mode == .check { pageBefore = step.arrives ? [] : Set(await host.pageWords()) }
        let went = await host.showStep(step, mayOpen: mayOpen)
        if went == .done {
          slideShown = nil
          if step.arrives { arrived() } else { showWindow() }
        }
        return went
      },
      light: { [weak self] light in await self?.light(light) ?? true },
      seen: { [weak self] scene, at in await self?.photograph(scene, at) },
      page: { [weak self] in
        guard let self else { return [] }
        let now = await host.pageWords()
        let isNew = { [pageBefore] in !pageBefore.isEmpty && !pageBefore.contains($0) }
        // The new first: a long page is cut at its end.
        return now.filter(isNew).map { "+ " + $0 } + now.filter { !isNew($0) }
      },
      picture: { [weak self] scene, at in await self?.picture(scene, at) ?? false })
  }

  // MARK: Pictures of a live product

  /// What the room will see here, for the script's window and for when the page doesn't come.
  private func photograph(_ scene: Int, _ at: Int) async {
    guard showsWindow, let show = run?.show, let id = desk.now?.id, let stage = desk.stage.current,
      let app = host.parts.frontWindow(), let frame = WindowCamera.window(of: app.pid)?.frame
    else { return }
    let own = show.scenes[scene].own
    let on = own.indices.contains(at) ? own[at].light?.on : nil
    let sight = show.sight(scene, at)
    guard taken.insert("\(sight) \(on ?? "")").inserted else { return }
    guard let area = await desk.seen(app, frame, stage, isBrowser: Browsers.isOne(app.bundleID ?? ""))?.area else {
      return
    }
    try? await Task.sleep(for: Self.settle)
    let part = area.intersection(frame).offsetBy(dx: -frame.minX, dy: -frame.minY)
    guard !part.isEmpty, let shot = await camera.shoot(app.pid, named: nil, part: part) else { return }
    let area01 = lit.flatMap(shot.share)
    let pictures = desk.book.pictures(id)
    let isLit = on.flatMap { on in area01.map { (on, $0) } }
    await Task.detached { pictures.keep(shot.image, sight, lit: isLit.map { (on: $0.0, area: $0.1) }) }.value
  }

  private func picture(_ scene: Int, _ at: Int) async -> Bool {
    guard let run, let id = desk.now?.id, run.show.scenes.indices.contains(scene) else { return false }
    let show = run.show
    let (pictures, sight) = (desk.book.pictures(id), show.sight(scene, at))
    guard let picture = await Task.detached(operation: { pictures.picture(sight) }).value else { return false }
    guard self.run === run else { return false }
    // Tried again, it is opened anew.
    if let placed { desk.forget(placed) }
    showsWindow = false
    slideShown = (0, picture)
    overlay.light(nil)
    overlay.present(.slide(picture))
    let own = show.scenes[scene].own
    if own.indices.contains(at), let on = own[at].light?.on, let area = pictures.light(on, in: sight) {
      overlay.light(CGRect(x: area[0], y: area[1], width: area[2], height: area[3]), isShare: true)
    }
    return true
  }

  /// Sosia does something in the product for a question: the room sees it.
  func acting() {
    guard run != nil, desk.now?.isRunning == false else { return }
    isAway = true
    showWindow()
  }

  /// What it shows may have another window in front of it, such as the script's own.
  private func bringForward() async {
    guard let stage = desk.stage.current, let front = host.parts.frontWindow(), !stage.allows(front),
      let app = ((placed.map { [stage.places[$0]] } ?? []) + stage.places).lazy
        .compactMap({ Apps.running(named: $0.app) }).first
    else { return }
    await SosiaToolHost.bringForward(app)
  }

  private func showWindow() {
    guard !showsWindow else { return }
    showsWindow = true
    overlay.light(nil)
    Task { await place() }
  }

  private func slide(_ number: Int, of file: URL?) async -> ShowRun.Went {
    guard let run else { return .cut }
    guard let file else { return .trouble("there is no deck") }
    // It is there already, with its light.
    if slideShown?.number == number, !showsWindow { return .done }
    let size = overlay.presentPixels
    guard let picture = await Task.detached(operation: { Slides.picture(number, of: file, fitting: size) }).value else {
      return .trouble("there is no slide \(number)")
    }
    guard self.run === run else { return .cut }
    showsWindow = false
    slideShown = (number, picture)
    overlay.light(nil)
    overlay.present(.slide(picture))
    return .done
  }

  private func light(_ light: Show.Light?) async -> Bool {
    lit = nil
    guard let light else {
      overlay.light(nil)
      return true
    }
    if let area = light.area, area.count == 4 {
      overlay.light(CGRect(x: area[0], y: area[1], width: area[2], height: area[3]), isShare: true)
      return true
    }
    guard let place = await host.place(of: light) else { return false }
    // Behind the edge of the page there is nothing to see.
    let seen = area?.area.map { place.intersection($0) } ?? place
    guard !seen.isNull, seen.width > 2, seen.height > 2 else { return false }
    lit = seen
    overlay.light(seen)
    return true
  }

  /// The hole goes where the window goes.
  private func follow() {
    following?.cancel()
    following = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: Self.step)
        guard !Task.isCancelled, let self else { return }
        await place()
      }
    }
  }

  private func place() async {
    guard showsWindow, let run, let stage = desk.stage.current else { return }
    guard let app = host.parts.frontWindow(), stage.allows(app), let frame = WindowCamera.window(of: app.pid)?.frame
    else {
      // Something else came in front: the room doesn't see it.
      if host.parts.frontWindow()?.pid != ProcessInfo.processInfo.processIdentifier { overlay.present(.window(nil)) }
      return
    }
    if area?.window != frame || (area.map { ContinuousClock.now - $0.read > Self.areaLife } ?? true) {
      // A page that isn't in it, such as after a wrong link, isn't shown either.
      let seen = await desk.seen(app, frame, stage, isBrowser: Browsers.isOne(app.bundleID ?? ""))
      guard self.run === run else { return }
      area = (frame, seen?.area, .now)
      if let seen { placed = seen.place }
    }
    guard showsWindow else { return }
    // With more than one product, the room is told which it sees.
    let name = stage.places.count > 1 ? placed.map { stage.places[$0].label } : nil
    overlay.present(.window(area?.area), name: area?.area == nil ? nil : name)
  }

  /// Choosing them is the owner's leave to read them.
  static func choose() -> URL? {
    let panel = NSOpenPanel()
    (panel.canChooseDirectories, panel.canChooseFiles) = (true, true)
    panel.message =
      "What is the presentation about? Choose a folder of documents, a project, or a deck. What is in it goes to your model, and answers questions while presenting, for everybody there to hear."
    panel.prompt = "Read"
    NSApp.activate()
    return panel.runModal() == .OK ? panel.url : nil
  }
}
