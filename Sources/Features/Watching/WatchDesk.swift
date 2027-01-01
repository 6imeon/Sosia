import AXKit
import Brain
import Foundation
import WidgetFacts
import os

/// Follows one video with the owner (plan 119): its sound, the checks, and the one note that rewrites itself. The video's words
/// are data: they go to the checking session and to the owner's own question, and nowhere else.
final class WatchDesk {
  struct Screen {
    var start: () -> Int
    /// False when the note has gone.
    var show: (Int, WidgetCard) -> Bool
    var close: (Int) -> Void
    /// The video's window, in Quartz, for the note to be beside.
    var beside: (Int, CGRect) -> Void = { _, _ in }
  }

  /// What the Mac says, given by hand in the tests.
  struct World {
    var isRunning: (pid_t) -> Bool = { Apps.info(pid: $0) != nil }
    /// The owner has put it among the apps Sosia never looks at.
    var isHidden: (AppInfo) -> Bool = { _ in false }
    /// Stopped or asleep: nothing may begin.
    var isStopped: () -> Bool = { false }
    var window: (pid_t) -> CGRect? = { VideoWindow.frame(of: $0) }
    var now: () -> ContinuousClock.Instant = { .now }
    /// Nil: the test ticks.
    var tick: Duration? = .seconds(1)
  }

  enum Begun: Equatable {
    /// `lentBy`: whose model checks, when it isn't the owner's chosen one.
    case on(lentBy: String?)
    case already
    /// Why not, in plain words.
    case failed(String)
    /// Stopped or closed meanwhile.
    case gone
  }

  /// What the owner's question is answered from.
  struct Look {
    var app: String
    var isOver: Bool
    var topic: String
    var claims: [WidgetCard.Claim]
    /// The parts about what was asked; nil when nothing was asked for.
    var passages: [String]?
    /// The newest of what was said.
    var words: String
  }

  private enum End {
    case asked, silence, tooLong, appClosed, hidden, soundLost, checksLost

    /// It ended by itself, so what was still to be checked is.
    var hasLastCheck: Bool { self == .silence || self == .tooLong || self == .appClosed }
  }

  /// One that is under way.
  private struct Check {
    let given: WatchBook.Check
    let began: ContinuousClock.Instant
    var task: Task<Void, Never>?
    /// It has said what it looks up, so the next one can leave that out.
    var hasClaims = false
  }

  private struct Run {
    let app: AppInfo
    let card: Int
    var book = WatchBook()
    var lentBy: String?
    var isSounding = false
    var hasSounded = false
    let began: ContinuousClock.Instant
    /// Since when there has been no sound.
    var quietSince: ContinuousClock.Instant
    /// When something was last said. Music alone is no video to follow.
    var saidAt: ContinuousClock.Instant
    /// macOS gets its speech model, which it does once.
    var isFetching = false
    var listening: Task<Void, Never>?
    var ticking: Task<Void, Never>?
    /// By their number.
    var checks: [Int: Check] = [:]
    /// In a row. Two that break off together are one.
    var failures = 0
    /// The newest check when the last one failed.
    var failedAt = 0
    /// The claim in large print, and since when its answer is there.
    var front: Int?
    var frontSince: ContinuousClock.Instant?
    /// Nothing more is listened to; answers on their way may still come.
    var ending: End?
    /// What was left has had its one check.
    var hadLastCheck = false
    var isOver = false
    var status = ""

    init(app: AppInfo, card: Int, now: ContinuousClock.Instant) {
      (self.app, self.card, began, quietSince, saidAt) = (app, card, now, now, now)
    }

    /// Nothing more is heard. `keepingCheck`: what is being looked up may still come.
    mutating func cancel(keepingCheck: Bool = false) {
      listening?.cancel()
      ticking?.cancel()
      guard !keepingCheck else { return }
      checks.values.forEach { $0.task?.cancel() }
      checks = [:]
    }
  }

  /// This long with nothing said, the video is over.
  static let silence: Duration = .seconds(600)
  /// The longest it follows by itself, so one that never stops doesn't keep Sosia awake for ever.
  static let longest: Duration = .seconds(4 * 3_600)
  static let deaf: Duration = .seconds(20)
  /// How long an answer stays in large print before the next takes its place.
  static let reading: Duration = .seconds(7)
  /// The newest claims a check is told of, so that what it reads doesn't grow for ever.
  static let told = 100
  /// How much of what was said is given for a question, in characters.
  nonisolated static let most = 24_000
  private static let log = Logger(subsystem: "app.sosia", category: "watching")

  let words = VideoWords()
  /// Told when it begins to listen, and when it no longer does.
  var changed: (_ isOn: Bool) -> Void = { _ in }
  private let screen: Screen
  private let ear: any AppHearing
  private let checker: any ClaimChecking
  private let world: World
  private var run: Run?
  /// The last sound's end: a new one waits for it.
  private var stopping: Task<Void, Never>?
  /// Counts each start and each end, so one that comes while another begins isn't missed.
  private var turn = 0

  init(
    screen: Screen, ear: any AppHearing, checker: any ClaimChecking, world: World = World()
  ) {
    (self.screen, self.ear, self.checker, self.world) = (screen, ear, checker, world)
  }

  /// A video is listened to.
  var isOn: Bool { run.map { $0.ending == nil } ?? false }
  /// The app whose video it is, or was, while its note is there.
  var app: String? { run?.app.name }

  // MARK: The owner's asking

  func start(_ app: AppInfo) async -> Begun {
    guard mayBegin else { return .gone }
    if let run, run.ending == nil, run.app.pid == app.pid { return .already }
    end()
    turn += 1
    let mine = turn
    let lentBy: String?
    do { lentBy = try await checker.ready() } catch {
      return .failed((error as? BrainFailure)?.words ?? "Nobody can check what it says just now.")
    }
    guard mine == turn, mayBegin else { return .gone }
    // Hidden while it asked.
    guard !world.isHidden(app) else { return .failed(Self.hidden(app.name)) }
    // The note first: getting ready to listen takes a moment.
    let card = screen.start()
    var run = Run(app: app, card: card, now: world.now())
    run.lentBy = lentBy
    self.run = run
    if let window = world.window(app.pid) { screen.beside(card, window) }
    draw()
    await stopping?.value
    guard isStarting(card, mine) else { return gaveUp(mine) }
    let heard: AsyncStream<AppHeard>
    do {
      heard = try await ear.listen(to: app) { [weak self] in Task { @MainActor in self?.fetches(card) } }
    } catch {
      guard isStarting(card, mine) else { return gaveUp(mine) }
      close()
      Self.log.info("couldn't listen to an app")
      return .failed((error as? HearingFailure)?.words ?? "\(app.name)’s sound can’t be heard just now.")
    }
    // Stop can come between the call that was let through and here.
    guard isStarting(card, mine) else {
      await ear.stop()
      return gaveUp(mine)
    }
    words.begin()
    changed(true)
    self.run?.isFetching = false
    let now = world.now()
    self.run?.quietSince = now
    self.run?.saidAt = now
    self.run?.listening = Task { [weak self] in
      for await one in heard { self?.heard(card, one) }
      if !Task.isCancelled { self?.finish(card, .soundLost) }
    }
    if let tick = world.tick {
      self.run?.ticking = Task { [weak self] in
        while (try? await Task.sleep(for: tick)) != nil, let self { self.tick() }
      }
    }
    draw()
    return .on(lentBy: lentBy)
  }

  /// Nobody has stopped Sosia, or let go of the call.
  private var mayBegin: Bool { !world.isStopped() && !Task.isCancelled }

  /// The start that made this note still goes on: nothing ended it, or began another.
  private func isStarting(_ card: Int, _ mine: Int) -> Bool {
    mine == turn && run?.card == card && run?.ending == nil && mayBegin
  }

  /// A start that came to nothing leaves no empty note.
  private func gaveUp(_ mine: Int) -> Begun {
    if mine == turn { end() }
    return .gone
  }

  private func fetches(_ card: Int) {
    guard run?.card == card, run?.listening == nil else { return }
    run?.isFetching = true
    redraw()
  }

  private static func hidden(_ name: String) -> String { "\(name) is one Sosia never looks at or listens to" }

  /// The owner says it is over: the note becomes the summary. False when nothing was followed.
  func finish() -> Bool {
    guard let run, run.ending == nil else { return false }
    finish(run.card, .asked)
    return true
  }

  /// Stop, sleep, or Sosia quitting: at once, with nothing more looked up. The note stays, the video's words go.
  func end() { end(.asked) }

  private func end(_ why: End) {
    turn += 1
    let wasOn = isOn
    if var run {
      let wasOver = run.isOver
      run.cancel()
      run.isOver = true
      if run.ending == nil { run.ending = why }
      run.book.leaveOpen("It ended before I had looked.")
      run.book.forgetWords()
      self.run = run
      // With nothing on it there is nothing to keep.
      if run.book.claims.isEmpty { close() } else if !wasOver { draw() }
    }
    hush(wasOn)
  }

  /// The note has gone, by the owner's ×: with it everything there was.
  func closed(_ card: Int) {
    guard var run, run.card == card else { return }
    turn += 1
    let wasOn = isOn
    run.cancel()
    self.run = nil
    hush(wasOn)
  }

  func look(about: String?) -> Look? {
    guard let run else { return nil }
    return Look(
      app: run.app.name, isOver: run.isOver, topic: run.book.topic, claims: run.book.claims,
      passages: about.map { run.book.passages(about: $0, limit: Self.most) },
      words: String(run.book.words().suffix(Self.most)))
  }

  // MARK: As it goes

  private func heard(_ card: Int, _ heard: AppHeard) {
    guard var run, run.card == card, run.ending == nil else { return }
    words.heard(heard)
    switch heard {
    case .guess(let words):
      if !words.isEmpty { self.run?.saidAt = world.now() }
      return
    case .words(let words, let at):
      if !words.isEmpty { run.saidAt = world.now() }
      run.book.said(words, at: at)
    case .sound(let isOn):
      run.isSounding = isOn
      if isOn { run.hasSounded = true } else { run.quietSince = world.now() }
    }
    self.run = run
    checkNext()
    redraw()
  }

  /// Once a second.
  func tick() {
    guard let run, run.ending == nil, run.listening != nil else { return }
    if world.isHidden(run.app) { return end(.hidden) }
    if !world.isRunning(run.app.pid) { return finish(run.card, .appClosed) }
    if world.now() - run.saidAt >= Self.silence { return finish(run.card, .silence) }
    if world.now() - run.began >= Self.longest { return finish(run.card, .tooLong) }
    if let window = world.window(run.app.pid) { screen.beside(run.card, window) }
    redraw()
  }

  /// None while the video is paused, or once the owner has hidden its app. A second one may go while the first is searching.
  private func checkNext(isLast: Bool = false) {
    guard var run, !run.isOver, run.checks.count < WatchPace.atOnce, run.checks.values.allSatisfy(\.hasClaims),
      run.isSounding || isLast, !world.isHidden(run.app), let given = run.book.nextCheck(isLast: isLast)
    else { return }
    let ask = ClaimAsk(
      said: given.said, before: given.before, topic: run.book.topic,
      earlier: run.book.claims.suffix(Self.told).map(\.words))
    let (card, number) = (run.card, run.book.used)
    run.checks[number] = Check(given: given, began: world.now())
    run.checks[number]?.task = Task { [weak self, checker] in
      // Each claim's number in this check, and on the note.
      var ids: [Int: Int] = [:]
      var isWhole = false
      do {
        for try await news in checker.check(ask) { self?.told(card, number, news, &ids) }
        isWhole = true
      } catch {}
      if !Task.isCancelled { self?.checked(card, number, isWhole: isWhole, claims: Set(ids.values)) }
    }
    self.run = run
    Self.log.info("check \(run.book.used, privacy: .public) begins")
  }

  private func told(_ card: Int, _ number: Int, _ news: ClaimNews, _ ids: inout [Int: Int]) {
    guard !Task.isCancelled, var run, run.card == card, !run.isOver else { return }
    switch news {
    case .lentBy(let name): run.lentBy = name
    case .topic(let topic): run.book.isAbout(topic)
    case .claim(let key, let words):
      guard ids[key] == nil, ids.count < WatchBook.most else { return }
      ids[key] = run.book.claim(words)
      run.checks[number]?.hasClaims = true
    case .verdict(let key, let verdict, let reason, let source):
      guard let id = ids[key] else { return }
      run.book.answer(id, verdict, reason, source)
    }
    self.run = run
    draw()
  }

  private func checked(_ card: Int, _ number: Int, isWhole: Bool, claims: Set<Int>) {
    guard var run, run.card == card, !run.isOver, let check = run.checks.removeValue(forKey: number) else { return }
    let seconds = Int((world.now() - check.began) / .seconds(1))
    Self.log.info("check \(number, privacy: .public) took \(seconds, privacy: .public) s, whole \(isWhole)")
    if isWhole {
      run.failures = 0
    } else if number > run.failedAt {
      (run.failures, run.failedAt) = (run.failures + 1, run.book.used)
    }
    if !isWhole, claims.isEmpty { run.book.checkFailed(check.given) }
    run.book.leaveOpen(isWhole ? "I couldn’t find out." : "The check broke off.", only: claims)
    self.run = run
    if run.ending != nil { return wrapUp() }
    if run.failures > 1 { return finish(card, .checksLost) }
    draw()
    checkNext()
  }

  // MARK: The end

  /// It listens no more. What is being looked up may still come, and what is left of a video that ended by itself has a last check.
  private func finish(_ card: Int, _ end: End) {
    guard run?.card == card, run?.ending == nil else { return }
    run?.ending = end
    run?.cancel(keepingCheck: true)
    hush(true)
    wrapUp()
  }

  private func wrapUp() {
    // One, even if it fails.
    if let run, run.checks.isEmpty, run.ending?.hasLastCheck == true, !run.hadLastCheck {
      self.run?.hadLastCheck = true
      checkNext(isLast: true)
    }
    guard run?.checks.isEmpty != false else { return draw() }
    run?.isOver = true
    draw()
  }

  private func hush(_ wasOn: Bool) {
    words.end()
    stopping = Task { [ear, last = stopping] in
      await last?.value
      await ear.stop()
    }
    if wasOn { changed(false) }
  }

  private func close() {
    guard let run else { return }
    self.run = nil
    screen.close(run.card)
  }

  // MARK: The note

  private func redraw() {
    if let run, run.status != status(of: run) || run.front != front(of: run) { draw() }
  }

  /// The newest claim that has its answer, each for long enough to be read. Until one has, the newest.
  private func front(of run: Run) -> Int? {
    if let since = run.frontSince, world.now() - since < Self.reading { return run.front }
    return (run.book.claims.last { $0.verdict != nil } ?? run.book.claims.last)?.id
  }

  private func draw() {
    guard var run else { return }
    run.status = status(of: run)
    let front = front(of: run)
    if front != run.front || run.frontSince == nil {
      let isAnswered = run.book.claims.contains { $0.id == front && $0.verdict != nil }
      (run.front, run.frontSince) = (front, isAnswered ? world.now() : nil)
    }
    self.run = run
    var topic = run.isOver ? "What they said" : run.book.topic
    if topic.isEmpty { topic = "Watching with you" }
    let watch = WidgetCard.Watch(
      topic: topic, claims: run.book.claims, front: run.front, status: run.status, isOver: run.isOver)
    var card = WidgetCard("Watching together", blocks: [.watch(watch)])
    card.stay = run.isOver ? .untilClosed : .own
    card.summary = "the note on the video they watch in \(run.app.name)"
    card.spoken = run.isOver ? "The video is over. \(watch.tally)" : "Watching \(run.app.name) with you"
    if !screen.show(run.card, card) { closed(run.card) }
  }

  /// The app is named in every state: sound comes by app, so the owner sees whose is heard.
  private func status(of run: Run) -> String {
    let name = run.app.name
    switch run.ending {
    case .asked: return "From \(name)"
    case .silence: return "\(name) said nothing for ten minutes, so I stopped."
    case .tooLong: return "I stopped listening to \(name) after four hours."
    case .soundLost: return "\(name)’s sound broke off."
    case .checksLost: return "The checks on \(name) stopped coming through."
    case .appClosed: return "\(name) was closed."
    case .hidden: return "\(name) is hidden from me now, so I stopped."
    case nil: break
    }
    if run.isFetching { return "\(name) in a moment: macOS is getting its speech model, just this once" }
    if run.listening == nil { return "Getting ready to listen to \(name)" }
    if !run.isSounding {
      if run.hasSounded { return "\(name) is paused" }
      if world.now() - run.quietSince >= Self.deaf { return "I can’t hear anything from \(name) yet" }
    }
    return "Listening to \(name)" + (run.lentBy.map { ", checked by \($0)" } ?? "")
  }
}
