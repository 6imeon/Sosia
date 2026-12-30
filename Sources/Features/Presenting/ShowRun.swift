import Foundation
import Observation

/// Runs a show as it was written (plan 111). No model, window or voice in it: those are its hooks.
@Observable
final class ShowRun {
  /// How a slide or a step went.
  nonisolated enum Went: Equatable, Sendable {
    case done
    /// The owner spoke, took the mouse, or stopped it.
    case cut
    case trouble(String)
  }

  struct Hooks {
    /// Says it after what is being said, and returns as it begins to be heard. False: it was cut.
    var tell: (String) async -> Bool
    /// Waits until all that was said has been heard. False: it was cut.
    var heard: () async -> Bool
    var slide: (Int) async -> Went
    var step: (ShowStep) async -> Went
    /// False: what it is to light isn't there.
    var light: (Show.Light?) async -> Bool
    var sleep: (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    /// Of a check: a beat has been done, and this is what the screen shows. Scene, and which of its own beats.
    var seen: (Int, Int) async -> Void = { _, _ in }
    /// Of a check: what the page there has, by role and words, when something isn't as written.
    var page: () async -> [String] = { [] }
    /// Shows the picture a check took there, in place of a page that isn't coming. False: there is none.
    var picture: (Int, Int) async -> Bool = { _, _ in false }
  }

  nonisolated enum Mode: Sendable { case show, rehearsal, check }

  nonisolated enum Pause: Equatable, Sendable {
    /// Asked for, by a word or a button.
    case asked
    /// The owner spoke, or used the mouse or a key.
    case cut
    /// It asked the people there something.
    case room
    /// A step didn't go as written.
    case trouble(String)
  }

  nonisolated enum State: Equatable, Sendable { case ready, running, paused(Pause), over }

  /// What a check found, and all that is needed to put it right (plan 112).
  nonisolated struct Trouble: Equatable, Sendable {
    var scene: Int
    /// Which of the scene's own beats. Nil: on the way to it.
    var beat: Int?
    /// The step, as the owner reads it. Nil: what was to be lit.
    var step: String?
    var words: String
    /// What the page had then. Screen text: data.
    var page: [String] = []

    /// Another step could work there. Not a page that didn't open, a sign-in, or what the owner refused.
    var canMend: Bool {
      !page.isEmpty && !words.hasSuffix(ShowRun.signIn)
        && [
          ShowRun.absent, ShowRun.wasThere, ShowRun.unlit, StepRunner.greyedOut, StepRunner.several,
          StepRunner.notCalled,
          StepRunner.notNear,
        ]
        .contains(where: words.contains)
    }
  }

  nonisolated struct Place: Equatable, Sendable {
    var scene = 0
    var beat = 0
  }

  /// The pauses that sound most natural (docs/research/presenting.md). None is quite like the last, as a person's aren't.
  nonisolated static let betweenBeats = 0.6
  nonisolated static let betweenScenes = 1.2
  /// After what matters most, to let it sink in.
  nonisolated static let afterKey = 1.7
  nonisolated static let unevenness = 0.85...1.15
  nonisolated static let beforeRetry: Duration = .seconds(2)
  /// After the last scene, for people who are there, when the script itself didn't ask.
  static let questions = "What would you like to ask?"
  static let sorry = "That page isn't answering just now, so here is a picture of it from our last check."

  let show: Show
  let mode: Mode
  private(set) var state = State.ready
  private(set) var place: Place
  /// Of a check: what didn't work.
  private(set) var troubles: [Trouble] = []

  private let hooks: Hooks
  /// How many steps of the beat it is at were done: gone on with, they aren't done again.
  private var stepsDone = 0
  /// What is still to be done, without a word, to get to where the scene begins.
  private var way: [ShowStep] = []
  /// From this scene on, time is short.
  private var shortFrom: Int?
  /// The scene that is shown in pictures, as its page didn't come.
  private var picturedScene: Int?
  private var saidSorry = false
  /// Of a check: the step that went wrong.
  private var failing: ShowStep?
  /// Each run through the loop has its own number, so an older one that wakes up late does nothing.
  private var serial = 0
  /// Told of each change.
  var changed: () -> Void = {}

  init(_ show: Show, mode: Mode = .show, from scene: Int = 0, hooks: Hooks) {
    (self.show, self.mode, self.hooks) = (show, mode, hooks)
    place = Place(scene: min(max(scene, 0), max(show.scenes.count - 1, 0)))
    way = Self.way(to: place.scene, in: show, isOpen: false)
  }

  var scene: Show.Scene? { show.scenes.indices.contains(place.scene) ? show.scenes[place.scene] : nil }
  /// What is said of the scene it is at. A check goes through everything that may ever be said.
  var lines: [Show.Line] {
    guard mode == .check else { return show.lines(ofScene: place.scene, isShort: isShort(place.scene)) }
    return (scene?.own ?? []).enumerated().map { .init(beat: $0.element, at: $0.offset) }
  }
  private var line: Show.Line? { lines.indices.contains(place.beat) ? lines[place.beat] : nil }

  func isShort(_ scene: Int) -> Bool { shortFrom.map { scene >= $0 } ?? false }

  /// "We have five minutes": what is still to come is said in short, but for what matters most. A scene that has begun is
  /// finished as it began.
  func shorten() {
    guard shortFrom == nil else { return }
    shortFrom = next
    changed()
  }

  /// The first scene that hasn't begun.
  private var next: Int { place.beat == 0 && stepsDone == 0 ? place.scene : place.scene + 1 }

  /// How long the scenes that haven't begun take.
  func left(isShort: Bool) -> Double {
    show.scenes.indices.filter { $0 >= next }.map { show.seconds(ofScene: $0, isShort: isShort) }.reduce(0, +)
  }

  /// From anywhere to where a scene begins. One that goes on where the last ended needs what was done there too, from the last
  /// scene that says how to get to it. `isOpen` false: nothing is on yet, or what is there was used in an earlier run, so the
  /// product is opened anew first.
  nonisolated static func way(to scene: Int, in show: Show, isOpen: Bool) -> [ShowStep] {
    guard show.scenes.indices.contains(scene) else { return [] }
    let first = show.scenes[...scene].lastIndex { $0.start != nil } ?? 0
    let start = show.scenes[first].start ?? []
    let opens = { (step: ShowStep) in step.arrives }
    let opening =
      isOpen || start.contains(where: opens)
      ? [] : show.scenes[..<first].last { $0.start?.contains(where: opens) == true }?.start?.filter(opens) ?? []
    return opening + start + show.scenes[first..<scene].flatMap(\.beats).flatMap { $0.steps ?? [] }
  }

  /// Begins, or goes on from where it is. Returns once it is paused or over.
  func run() async {
    guard state != .running, state != .over else { return }
    serial += 1
    let mine = serial
    move(to: .running)
    while mine == serial, state == .running, let line, let scene {
      let place = place
      let count = lines.count
      let went = await play(line, mine)
      guard mine == serial, state == .running else { return }
      if went == .cut { return move(to: .paused(.cut)) }
      if case .trouble(let words) = went {
        guard mode == .check else { return move(to: .paused(.trouble(words))) }
        await note(words, step: failing)
        // What follows leans on it: on with the next scene that can be reached by itself.
        guard let next = show.scenes.indices.first(where: { $0 > place.scene && show.scenes[$0].start != nil }) else {
          break
        }
        go(to: next)
        continue
      }
      if mode == .check { await hooks.seen(place.scene, line.at) }
      let isLast = place.beat + 1 == count
      if mode != .check {
        let isHeard = await hooks.heard()
        guard mine == serial, state == .running else { return }
        // Cut in its last words: the sentence is said again.
        guard isHeard else { return move(to: .paused(.cut)) }
        if isLast { _ = await hooks.light(nil) }
        let pause = !isLast ? Self.betweenBeats : scene.counts == .key ? Self.afterKey : Self.betweenScenes
        await hooks.sleep(.seconds(pause * .random(in: Self.unevenness)))
        guard mine == serial, state == .running else { return }
      }
      self.place = isLast ? Place(scene: place.scene + 1) : Place(scene: place.scene, beat: place.beat + 1)
      stepsDone = 0
      // The scene before led here: only its own page is left to go to.
      way = isLast ? self.scene?.start ?? [] : []
      // Pictures until a scene that can be reached by itself: there the product gets another chance, opened anew.
      if isLast, picturedScene != nil {
        let isReached = self.scene?.start != nil
        picturedScene = isReached ? nil : self.place.scene
        way = isReached ? Self.way(to: self.place.scene, in: show, isOpen: false) : []
      }
      changed()
      // After the very last words the floor is theirs anyway.
      if line.beat.asks == true, mode != .check, !show.isRecorded, self.line != nil {
        return move(to: .paused(.room))
      }
    }
    guard mine == serial, state == .running else { return }
    _ = await hooks.light(nil)
    move(to: .over)
  }

  /// One beat.
  private func play(_ line: Show.Line, _ mine: Int) async -> Went {
    let beat = line.beat
    if picturedScene == place.scene {
      if let went = await inPicture(line, mine, isSaid: false) { return went }
      // There is none of this very moment: the one before stays, and the words are said.
      return await hooks.tell(beat.say) ? .done : .cut
    }
    while let step = way.first {
      let went = await take(step, mine)
      // Gone elsewhere meanwhile, that has its own way.
      guard mine == serial else { return .cut }
      guard went == .done else { return await inPicture(line, mine, isSaid: false, for: went) ?? went }
      way.removeFirst()
      guard state == .running else { return .cut }
    }
    // On the same slide or page the light goes straight from one thing to the next: off between them, it flashes. A new
    // slide puts it out by itself.
    if beat.light == nil || beat.steps != nil { _ = await hooks.light(nil) }
    // A slide is there before the first word about it.
    if let slide = beat.slide {
      let went = await hooks.slide(slide)
      guard went == .done else { return went }
    }
    if mode != .check {
      guard mine == serial, state == .running, await hooks.tell(beat.say) else { return .cut }
    }
    for step in (beat.steps ?? []).dropFirst(stepsDone) {
      guard mine == serial, state == .running else { return .cut }
      let went = await take(step, mine)
      guard mine == serial else { return .cut }
      guard went == .done else { return await inPicture(line, mine, isSaid: true, for: went) ?? went }
      stepsDone += 1
    }
    guard mine == serial, state == .running else { return .cut }
    if let light = beat.light, !(await hooks.light(light)), mode == .check {
      await note("there is no “\(light.on ?? "")” \(Self.unlit)", step: nil)
    }
    return .done
  }

  private func note(_ words: String, step: ShowStep?) async {
    let page = await hooks.page()
    troubles.append(
      Trouble(scene: place.scene, beat: way.isEmpty ? line?.at : nil, step: step?.words, words: words, page: page))
  }

  /// A step, and once more when what it needs isn't there yet: in front of people a slow page is no reason to stop.
  private func take(_ step: ShowStep, _ mine: Int) async -> Went {
    let went = await hooks.step(step)
    if mode == .check, case .trouble(let words) = went {
      failing = step
      // It was done, and only didn't show as written: on, so that one check finds everything there is.
      guard !step.goes, words.hasSuffix(Self.absent) || words.hasSuffix(Self.wasThere) else { return went }
      await note(words, step: step)
      return .done
    }
    // A place that was gone to has had its page loaded twice more already.
    guard mode == .show, case .trouble(let words) = went, Self.mayPass(words),
      !step.goes || !words.hasSuffix(Self.absent)
    else { return went }
    await hooks.sleep(Self.beforeRetry)
    guard mine == serial, state == .running else { return .cut }
    // It was pressed: only what should have come of it is looked for again.
    if words.hasSuffix(Self.absent), let then = step.fields["then"] {
      return await hooks.step(ShowStep(fields: ["do": "wait", "on": then]))
    }
    return await hooks.step(step)
  }

  nonisolated static let absent = "didn't appear"
  nonisolated static let wasThere = "was there before the step, so it doesn't show that it worked"
  nonisolated static let unlit = "to light"
  nonisolated static let unopened = "the page didn't open"
  nonisolated static let signIn = "wants somebody to sign in"
  /// Not when a step was refused, or the owner said no.
  static func mayPass(_ words: String) -> Bool {
    words.contains(absent) || words.hasPrefix(StepRunner.notCalled) || words == unopened
      || words.hasSuffix(signIn)
  }

  /// The beat over a picture of its page, once the page didn't come. Said for what it is, never as if it were live. Nil when it
  /// can't be: it isn't the real thing, somebody can do it again, or there is no picture.
  private func inPicture(_ line: Show.Line, _ mine: Int, isSaid: Bool, for went: Went? = nil) async -> Went? {
    if let went {
      guard mode == .show, !show.isRecorded, case .trouble(let words) = went, Self.mayPass(words) else { return nil }
    }
    guard await hooks.picture(place.scene, line.at) else { return nil }
    guard mine == serial, state == .running else { return .cut }
    picturedScene = place.scene
    way = []
    if !saidSorry {
      guard await hooks.tell(Self.sorry) else { return .cut }
      saidSorry = true
    }
    if !isSaid { guard await hooks.tell(line.beat.say) else { return .cut } }
    return .done
  }

  func pause(_ why: Pause = .asked) {
    guard state == .running else { return }
    move(to: .paused(why))
  }

  /// To the beginning of a scene, there to go on or to wait as it was.
  func go(to scene: Int) {
    guard state != .over, show.scenes.indices.contains(scene) else { return }
    serial += state == .running && mode != .check ? 1 : 0
    place = Place(scene: scene)
    stepsDone = 0
    way = Self.way(to: scene, in: show, isOpen: state != .ready && picturedScene == nil)
    picturedScene = nil
    if state == .running, mode != .check { move(to: .paused(.asked)) } else { changed() }
  }

  /// The next scene, or past the last: that is the end.
  func skip() {
    if show.scenes.indices.contains(place.scene + 1) { go(to: place.scene + 1) } else { end() }
  }

  /// This scene again, or the one before when it has only just begun.
  func back() { go(to: place.beat > 0 ? place.scene : max(0, place.scene - 1)) }

  /// The step that wouldn't go is left out.
  func leaveStep() {
    if way.isEmpty { stepsDone += 1 } else { way.removeFirst() }
  }

  func end() {
    guard state != .over else { return }
    serial += 1
    move(to: .over)
  }

  private func move(to new: State) {
    state = new
    changed()
  }
}
