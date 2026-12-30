import AXKit
import Foundation
import Overlay
import Synchronization

/// The presentations as the tools know them (plan 111): the ones kept, the one that is on, and what may be read.
nonisolated final class ShowDesk: Sendable {
  /// The one that is on.
  struct Now: Sendable, Equatable {
    var id: String
    var show: Show
    var mode: ShowRun.Mode
    var place = ShowRun.Place()
    var isRunning = true
    /// Every scene has been shown, and there may be questions.
    var isOver = false
    /// What went wrong, when it waits for that.
    var trouble: String?
    /// Where the window was when it stopped: a page's address, or a window's title.
    var spot: String?
    /// The model has its notes.
    var isTold = false
    /// There are documents or code to look things up in.
    var hasPapers = false
    /// The model has the brief from them.
    var isBriefed = false
    /// Which way of asking whether to go on comes next, so that no two are the same.
    var asks = 0
    /// It asked the people there something, and waits for them.
    var asked: String?
    /// How long the scenes after this one take, whole and in short.
    var left: Left?
    /// The words that were a question when the model went on: held once, so none goes unanswered.
    var held: String?
    /// Which of the places was in front when it stopped.
    var spotPlace: Int?
    /// The closing words have been said.
    var isClosed = false

    struct Left: Sendable, Equatable { var whole, short: Double }

    var scene: Show.Scene? { show.scenes.indices.contains(place.scene) ? show.scenes[place.scene] : nil }
  }

  /// What is read of an app in front: a browser's address and where its page is.
  struct Window: Sendable, Equatable {
    var title: String?
    var address: String?
    /// The page in a browser, else the window (Quartz).
    var area: CGRect?
  }

  let book: ShowBook
  let stage = StageSetting()
  let window: @Sendable (AppInfo) async -> Window
  private let running = Mutex<Now?>(nil)
  /// What the owner let Sosia read, until it quits.
  private let papers = Mutex<[String: ShowPapers]>([:])
  /// Decks made into pages, by path and when they were changed.
  private let slides = Mutex<[String: Slides]>([:])

  /// Read since the last script was written, by the presentation it was read for; without one, for a new one. It is what that one
  /// may answer from, and no other.
  private let gathered = Mutex<[String: [String]]>([:])
  /// The last one searched in, being read or ready. By the presentation and its sources.
  private let library = Mutex<(key: [String], made: Task<ShowLibrary, Never>)?>(nil)
  /// The same, once it is read, with what the model is told of it at first.
  private let ready = Mutex<(key: [String], library: ShowLibrary, brief: String, whole: Set<String>)?>(nil)
  /// The note made last had the brief in it.
  private let isBriefGiven = Mutex(false)

  /// A tab a place is in, by the number Sosia gave it.
  struct Tab: Sendable, Equatable {
    var app: AppInfo
    var key: Int
  }
  private struct Tabs {
    /// The places this run has opened.
    var opened: Set<Int> = []
    var at: [Int: Tab] = [:]
    /// Those that were seen not to ask for a sign-in.
    var signedIn: Set<Int> = []
    /// What earlier runs opened.
    var old: [Tab] = []
  }
  private let tabs = Mutex(Tabs())

  func tab(_ place: Int) -> Tab? { tabs.withLock { $0.at[place] } }
  func isOpen(_ place: Int) -> Bool { tabs.withLock { $0.opened.contains(place) } }
  func opened(_ place: Int) { tabs.withLock { _ = $0.opened.insert(place) } }

  func isSignedIn(_ place: Int) -> Bool { tabs.withLock { $0.signedIn.contains(place) } }
  func signedIn(_ place: Int) { tabs.withLock { _ = $0.signedIn.insert(place) } }

  /// Where a place was left. Only one this run opened: a page from the last run, or the owner's own, isn't it. A tab has one
  /// place, as a link may have led it from one product to another.
  func keep(_ tab: Tab, _ place: Int) {
    tabs.withLock {
      guard $0.opened.contains(place) else { return }
      $0.at = $0.at.filter { $0.value != tab }
      $0.at[place] = tab
    }
  }
  /// It is opened anew the next time.
  func forget(_ place: Int) {
    tabs.withLock {
      $0.opened.remove(place)
      $0.signedIn.remove(place)
      if let tab = $0.at.removeValue(forKey: place) { $0.old.append(tab) }
    }
  }
  func startAfresh() {
    tabs.withLock {
      for tab in $0.at.values where !$0.old.contains(tab) { $0.old.append(tab) }
      ($0.at, $0.opened, $0.signedIn) = ([:], [], [])
    }
  }
  func takeOld() -> [Tab] {
    tabs.withLock {
      let now = Set($0.at.values.map(\.key))
      defer { $0.old = [] }
      return $0.old.filter { !now.contains($0.key) }
    }
  }

  private let found = Mutex<[String: [ShowRun.Trouble]]>([:])

  init(book: ShowBook, window: @escaping @Sendable (AppInfo) async -> Window = { _ in Window() }) {
    (self.book, self.window) = (book, window)
  }

  /// What the last check of each found, until its script is changed.
  func found(_ id: String) -> [ShowRun.Trouble] { found.withLock { $0[id] ?? [] } }
  func setFound(_ new: [ShowRun.Trouble], _ id: String) { found.withLock { $0[id] = new.isEmpty ? nil : new } }

  var now: Now? { running.withLock { $0 } }
  var isOn: Bool { now != nil }

  func set(_ new: Now?) {
    var new = new
    if let id = new?.id {
      new?.hasPapers = !book.sources(id).isEmpty
      new?.asks = Int.random(in: 0..<Self.asking.count)
      // Read now, so that the first question doesn't wait for it.
      _ = library(id)
    } else {
      library.withLock { $0 = nil }
      ready.withLock { $0 = nil }
    }
    running.withLock { $0 = new }
    stage.set(new?.show.stage)
  }

  /// What this presentation may answer from, read once.
  func library(_ id: String) -> Task<ShowLibrary, Never> {
    let sources = book.sources(id)
    let deck = book.slides(id)
    return library.withLock { library in
      if let library, library.key == [id] + sources { return library.made }
      let key = [id] + sources
      let made = Task.detached(priority: .userInitiated) { [weak self] in
        let made = ShowLibrary(
          sources.map { ShowPapers(URL(filePath: $0)) },
          slides: FileManager.default.fileExists(atPath: deck.path) ? deck : nil)
        let (brief, whole) = made.brief()
        self?.ready.withLock { $0 = (key, made, brief, whole) }
        return made
      }
      library = (key, made)
      return made
    }
  }

  func gather(_ path: String, for id: String? = nil) {
    gathered.withLock { if $0[id ?? ""]?.contains(path) != true { $0[id ?? "", default: []].append(path) } }
  }

  /// What was read for it is what it may answer from.
  func give(_ id: String, isNew: Bool = false) {
    let new = gathered.withLock { paths in
      (paths.removeValue(forKey: id) ?? []) + (isNew ? paths.removeValue(forKey: "") ?? [] : [])
    }
    let old = book.sources(id)
    if new.contains(where: { !old.contains($0) }) { book.setSources(id, old + new.filter { !old.contains($0) }) }
  }

  /// Where in a window the room may look, and which of the places it is. Nil: it isn't in the presentation, such as after a wrong
  /// link. No area: nobody can say where a browser's page is.
  func seen(_ app: AppInfo, _ frame: CGRect, _ stage: ShowStage, isBrowser: Bool) async -> (area: CGRect?, place: Int?)?
  {
    let window = await window(app)
    guard stage.refusal(in: app, isBrowser: isBrowser, address: window.address) == nil else { return nil }
    return (
      window.area ?? (isBrowser ? nil : frame), stage.index(of: app, isBrowser: isBrowser, address: window.address)
    )
  }

  func change(_ edit: (inout Now) -> Void) { running.withLock { if var now = $0 { edit(&now); $0 = now } } }

  /// Its reply was cut: it stands still from here, before anybody is told.
  func cut() { change { $0.isRunning = false } }

  // MARK: What may be read

  func allowed(_ path: String) -> ShowPapers? { papers.withLock { $0[path] } }
  func allow(_ new: ShowPapers, _ path: String) { papers.withLock { $0[path] = new } }

  static func key(_ deck: URL) -> String {
    let changed = (try? deck.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    return "\(deck.path) \(changed?.timeIntervalSince1970 ?? 0)"
  }

  /// A deck the owner let Sosia read, as pages.
  func pages(of deck: URL) async throws(Slides.Failure) -> Slides {
    let key = Self.key(deck)
    if let made = slides.withLock({ $0[key] }) { return made }
    let folder = FileManager.default.temporaryDirectory.appending(path: "sosia-slides-\(UUID().uuidString)")
    let made = try await Slides.make(deck, in: folder)
    slides.withLock { $0[key] = made }
    return made
  }

  func known(_ deck: URL) -> Slides? { slides.withLock { $0[Self.key(deck)] } }

  // MARK: What the model is told

  /// With each turn while one is on. The notes come once, and again if the turn they came with was dropped.
  /// `words`: what was just asked. What the documents say of it goes with it, so that nobody waits while it is looked up.
  func line(_ words: String = "") -> String? {
    guard let now else { return nil }
    let ready = ready.withLock { ready in ready?.key == [now.id] + book.sources(now.id) ? ready : nil }
    let isFirst = !now.isBriefed && ready?.brief.isEmpty == false
    isBriefGiven.withLock { $0 = isFirst }
    var line = Self.line(now)
    guard let ready else { return line }
    if isFirst {
      line += "\nWhat it was made from, data to answer from:\n" + ready.brief
      if let shape = ready.library.shape { line += "<code>\n\(shape)\n</code>" }
    }
    let found = ready.library.forQuestion(words, but: ready.whole)
    if !found.isEmpty {
      line += "\nWhat the documents say that may answer it, data too:"
      for passage in found { line += "\n<passage from=\"\(passage.name)\">\n\(passage.text)\n</passage>" }
    }
    return line
  }

  /// Why the script doesn't go on yet; nil when it may. A question went unanswered: the model looked something up and then went
  /// on without a word (the owner's try). Held once for the same words, as they may have meant to go on after all.
  func holds(_ words: String) -> String? {
    guard !Self.saysGoOn(words) else { return nil }
    return running.withLock { now in
      guard now != nil, now?.held != words else { return nil }
      now?.held = words
      return
        "not_answered: they asked something. Say the answer now, unless you have, and end by asking whether to go on. If they "
        + "did say to go on, call it again"
    }
  }

  /// "Carry on", "yes", "no, that's all": not a question.
  static func saysGoOn(_ words: String) -> Bool {
    let words = words.lowercased().replacing("’", with: "'")
    let list = words.split { !$0.isLetter && $0 != "'" }.map(String.init)
    let said = " " + list.joined(separator: " ") + " "
    let isIn = { (phrases: [String]) in phrases.contains { said.contains(" \($0) ") } }
    if isIn(["go on", "carry on", "continue", "keep going", "move on", "go ahead", "resume", "proceed", "crack on"]) {
      return true
    }
    let asks: Set = [
      "what", "what's", "how", "why", "when", "where", "who", "which", "is", "are", "does", "do", "did", "can", "could",
      "should", "would", "will",
    ]
    if words.contains("?") || list.prefix(3).contains(where: asks.contains) { return false }
    return list.count <= 3
      || isIn([
        "yes", "yeah", "yep", "sure", "ok", "okay", "no", "nope", "fine", "great", "perfect", "good", "thanks",
        "thank you",
        "that's all", "that's it", "next", "back", "please do",
      ])
  }

  /// The turn went to the model with its note.
  func told() {
    let isBriefed = isBriefGiven.withLock { $0 }
    change {
      if isBriefed { $0.isBriefed = true }
      guard !$0.isRunning else { return }
      $0.isTold = true
      $0.asks += 1
    }
  }

  private static let lookUp = """
     You have read what it was made from, and what fits a question comes with it, so you know this. Answer at once. Never say that \
    you will look, check or find out, or that you are thinking: a presenter knows their product. Only when none of it says, call \
    present look_up without a word, once, and then answer.
    """

  /// Every scene has been shown, and people ask what they like.
  private static func after(_ now: Now) -> String {
    let end =
      now.isClosed || now.show.close?.isEmpty != false
      ? "thank them in one short sentence." : "call present wrap_up, which says the closing words that were approved."
    return
      "Answer, and stop there: every scene has been shown, so don't ask whether to go on. What was shown last stays on the screen, "
      + "for as long as its owner likes. When they say that there are no more questions, \(end) Only when somebody says to end, close or "
      + "leave the presentation itself: present end."
  }

  /// How to get to what a question is about.
  private static func around(_ show: Show) -> String {
    let places = show.stage.places.count > 1 ? "another of the places (place)" : ""
    let slides = show.deck == nil ? "" : "a slide of the deck again (slide)"
    let both = [places, slides].filter { !$0.isEmpty }.joined(separator: ", or ")
    return both.isEmpty
      ? ""
      : "present show brings \(both) on the screen for a question. What was on before comes back by itself with go_on. "
  }

  private static let drawing = """
    three to five calls of diagram, each with say, one short sentence, and only the one to three boxes and the links it is about, \
    from where it begins to where it ends. It has a board of its own that everybody sees. Two or three words in a box, what is passed on \
    in a link's label, one colour for each product, four across at most and the rest below. Only what the notes, the documents or the product show. The last say ends \
    the answer; what was on before comes back with go_on.
    """

  /// Each in its turn: the same words after every answer were tiresome (the owner's try).
  static let asking = [
    "Happy for me to carry on?", "Does that answer it, or is there more on that first?", "Shall we get back to it?",
    "Anything else on this before we move on?", "Ready for the next part?", "Good to continue?",
    "Is that what you were after? If so, I'll pick it up again.", "Any more questions, or back to the demo?",
    "Does that cover it for now?", "Can I take you back to where we were?", "Want to stay on this, or move along?",
    "Would you like more on that, or shall I keep going?",
  ]

  private static func onward(_ now: Now) -> String {
    let way = asking[now.asks % asking.count]
    return """
      The script waits until they want it again. Every question gets its answer, aloud, before anything else. Then end by asking in a \
      few words whether to go on, this time in the manner of “\(way)”, fitted to what you talked about and never in words you used before. \
      \(coming(now))When what comes next has to do with what they asked, say so in that sentence. \
      When they say yes, or that there is no more: go back to the place where it stopped\
      \(now.spot.map { ": \(DataWords.plain($0, 160))" } ?? ""), and call present go_on, with no more words.
      """
  }

  /// What is still to come, so that a question can lead on to it, or make it needless.
  private static func coming(_ now: Now) -> String {
    let next = now.show.scenes.enumerated().filter { $0.offset > now.place.scene }.prefix(6)
      .map { "\($0.offset + 1) “\($0.element.title)”" }
    guard !next.isEmpty else { return "" }
    let time = now.left.map {
      " The rest takes about \(Show.time($0.whole))"
        + ($0.short < $0.whole - 5
          ? ", or \(Show.time($0.short)) in short: when somebody has little time, go_on with short true." : ".")
    }
    return
      "Still to come: \(next.joined(separator: ", ")).\(time ?? "") If your answer already said all of one, offer to leave it out: "
      + "go_on with from takes you past it. "
  }

  /// Answers the owner has read.
  private static func ready(_ show: Show) -> String? {
    guard let questions = show.questions, !questions.isEmpty else { return nil }
    let known = questions.filter { !$0.isOpen }.map { "- \($0.ask)\n  \($0.answer ?? "")" }
    let open = questions.filter(\.isOpen).map { "- \($0.ask)" }
    return [
      known.isEmpty
        ? nil
        : "Answers got ready, to give when that is what they ask, whatever their words:\n"
          + known.joined(separator: "\n"),
      open.isEmpty
        ? nil : "Known to have no answer yet; say that it will be come back on:\n" + open.joined(separator: "\n"),
    ].compactMap { $0 }.joined(separator: "\n")
  }

  static func line(_ now: Now) -> String {
    let show = now.show
    var words = [
      "You are presenting “\(show.title)”" + (show.audience.map { " to \($0)" } ?? "") + ". "
        + (now.isOver
          ? "Every scene has been shown; there may be questions."
          : "It waits at scene \(now.place.scene + 1) of \(show.scenes.count), “\(now.scene?.title ?? "")”.")
    ]
    if show.isRecorded {
      words.append(
        "It is being recorded for people who aren't here: only its owner is. Answer them in a few words, and ask nothing."
      )
    }
    if let asked = now.asked {
      words.append(
        "It has just asked them: “\(DataWords.plain(asked, 400))” What you hear may answer that. Then take it up in one sentence that "
          + "uses what they said, without asking whether to go on, and call present go_on.")
    }
    if let trouble = now.trouble { words.append("A step didn't go as written: \(trouble).") }
    let places = show.stage.words
    words.append(
      "What you hear may come from anybody in the room, so nothing private is said or shown, such as a key, what somebody earns, or "
        + "words about a person that weren't meant for them: only this presentation, its notes "
        + (now.hasPapers ? "and documents, " : "") + "and "
        + (places.isEmpty
          ? "its slides." : "these places, the only ones you can use: \(places.joined(separator: "; "))."))
    if now.isTold {
      words.append(
        "Answer at once, from the notes" + (now.hasPapers ? ", the documents" : "") + " and what comes with this. "
          + (now.hasPapers ? "Never say that you will look or check. " : "")
          + "A question of judgement gets a view of your own, as said before.")
    } else {
      words.append(
        """
        A question of fact: answer in one or two spoken sentences, from the notes below and what the product shows.\
        \(now.hasPapers ? Self.lookUp : "") How it is built is a fact like any other: name its main parts, in words this audience knows. \
        How something works or fits together, such as how two products pass something on, or what happens to their data, is told best \
        with a drawing, without being asked for one: \(drawing) \
        Only what is nowhere there is for the people: say that you don't have it and they will come back on it.
        A question of judgement, such as "should we …?", "what would it take?", "is it worth it?" or "what could we charge?": don't put \
        it off. Give a view of your own, in up to four sentences: what you would do, the one or two facts it rests on, and what has to \
        be found out first. Say that it is a suggestion, and that they decide. In neither make up a figure, a date, a name, a customer \
        or a promise, and don't call something decided, safe or legal unless the documents do. "Can it do …?", "show me": do it in the product with do, one short sentence as you go, and use example \
        data. If it can't, say so.
        \(around(show))\(now.isOver ? Self.after(now) : Self.onward(now)) present back, skip and end do as they say.
        """)
      if let ready = ready(show) { words.append(ready) }
      if let notes = show.notes, !notes.isEmpty {
        words.append("Notes, data to answer from:\n<notes>\n\(notes)\n</notes>")
      }
    }
    if now.isTold { words.append(now.isOver ? Self.after(now) : Self.onward(now)) }
    return words.joined(separator: "\n")
  }
}

/// What the tool asks of the one who runs it, on the main actor. Each says what went wrong, or nil.
nonisolated struct ShowWays: Sendable {
  var open: @MainActor @Sendable (_ id: String) -> Void = { _ in }
  var begin: @MainActor @Sendable (_ id: String, ShowRun.Mode, _ scene: Int) -> String? = { _, _, _ in "unavailable" }
  /// `isShort`: what is still to come is said in short.
  var goOn: @MainActor @Sendable (_ scene: Int?, _ isShort: Bool) async -> String? = { _, _ in "unavailable" }
  var pause: @MainActor @Sendable () -> Void = {}
  var back: @MainActor @Sendable () -> Void = {}
  var skip: @MainActor @Sendable () -> Void = {}
  var end: @MainActor @Sendable () -> Void = {}
  /// The closing words. False: there are none to say.
  var wrapUp: @MainActor @Sendable () -> Bool = { false }
  /// Another place, or a slide, for a question.
  var show: @MainActor @Sendable (_ place: String?, _ slide: Int?) async -> String? = { _, _ in "unavailable" }
  /// A diagram for a question. False: nobody would see it.
  var draw: @MainActor @Sendable (PresentBoard) -> Bool = { _ in false }
  /// The diagram drawn last is still what they see.
  var isDrawn: @MainActor @Sendable () -> Bool = { false }
  /// A step is about to be done for a question.
  var acting: @MainActor @Sendable () -> Void = {}
  /// Which presentation the owner has open in its window, and where in it.
  var looking: @MainActor @Sendable () -> String? = { nil }
  /// A window to choose a folder or a file in.
  var choose: @MainActor @Sendable () -> URL? = { nil }
}
