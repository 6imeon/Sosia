import AppKit

/// The script as its window shows it (plan 111).
@Observable
final class ShowModel {
  /// Which of a scene's words a line is.
  enum Part: Equatable { case beats, extra, brief }

  struct Line: Equatable {
    var part: Part
    var row: ShowDiff.Row

    var beat: Show.Beat { row.beat }
  }

  enum Page { case script, questions }

  /// How telling Sosia something went. Stopped: the owner ended its turn, so nothing follows from it.
  enum AskEnd { case done, notTold, stopped }

  let book: ShowBook
  private(set) var all: [ShowBook.Entry] = []
  private(set) var entry: ShowBook.Entry?
  /// The script before Sosia changed it, until each change is kept or undone.
  private(set) var before: Show?
  /// What went wrong, or how the check went.
  var message: String?
  /// What didn't work in the last check, by scene.
  private(set) var troubles: [Int: String] = [:]
  private(set) var isChecked = false
  /// Sosia is putting right what the check found; how many steps.
  private(set) var mending: Int?
  /// How often it did since the owner asked for the check, and how many steps were wrong at first.
  @ObservationIgnored private var mends = (times: 0, steps: 0)
  static let mendLimit = 2
  /// What questions are answered from, beside the notes.
  private(set) var sources: [String] = []
  /// What the room sees, by slide or by how it was got to.
  private(set) var pictures: [String: NSImage] = [:]
  private var lights: [String: [String: [Double]]] = [:]
  var page = Page.script
  /// The line that is looked at.
  private(set) var scene = 0
  private(set) var line = 0
  /// Sosia is changing it.
  private(set) var isWriting = false

  @ObservationIgnored var begin: (String, ShowRun.Mode, Int) -> Void = { _, _, _ in }
  /// Tells Sosia to change something, and returns when its turn is over.
  @ObservationIgnored var ask: (String) async -> AskEnd = { _ in .notTold }
  @ObservationIgnored var hear: (String) -> Void = { _ in }
  /// What Sosia is called now.
  @ObservationIgnored var name: () -> String = { "Sosia" }
  @ObservationIgnored private var saving: Task<Void, Never>?
  /// As it is on disk, by this window's knowledge.
  @ObservationIgnored private var kept: Show?

  init(book: ShowBook) { self.book = book }

  var show: Show? { entry?.show }

  func open(_ id: String?) {
    // Sosia changed it while a word was being typed: what it wrote, which has all but that word, isn't written over.
    if saving != nil, let entry, let there = book.read(entry.id), there.show != kept {
      saving?.cancel()
      saving = nil
    }
    keepNow()
    all = book.all
    let new = id.flatMap(book.read) ?? all.first
    if new?.id != entry?.id || new?.show != entry?.show { (message, troubles, isChecked) = (nil, [:], false) }
    if new?.id != entry?.id { (pictures, lights, scene, line, page) = ([:], [:], 0, 0, .script) }
    entry = new
    kept = new?.show
    before = new.flatMap { book.before($0.id) }
    if before == entry?.show { before = nil }
    sources = new.map { book.sources($0.id) } ?? []
    stay()
    loadPictures()
  }

  // MARK: - What the room sees

  /// The picture of one of a scene's own beats: its slide, or the product as the check found it.
  func key(_ scene: Int, _ at: Int) -> String? {
    guard let show, show.scenes.indices.contains(scene) else { return nil }
    let own = show.scenes[scene].own
    guard own.indices.contains(at) else { return nil }
    if show.deck != nil, let slide = own[...at].last(where: { $0.slide != nil || $0.steps != nil })?.slide {
      return "slide \(slide)"
    }
    return show.sight(scene, at)
  }

  /// Which of the scene's own beats a line is about.
  func at(_ line: Line, _ scene: Int) -> Int {
    guard let show, show.scenes.indices.contains(scene) else { return 0 }
    let count = show.scenes[scene].beats.count
    return switch line.part {
    case .beats: min(line.row.now, count - 1)
    case .extra: count + line.row.now
    case .brief: Show.brief("", show.scenes[scene]).at
    }
  }

  /// What is lit, from 0 to 1.
  func light(_ line: Line, _ scene: Int) -> CGRect? {
    guard let show, show.scenes.indices.contains(scene) else { return nil }
    let light = line.part == .brief ? Show.brief("", show.scenes[scene]).beat.light : line.beat.light
    let area = light?.area ?? light?.on.flatMap { on in key(scene, at(line, scene)).flatMap { lights[$0]?[on] } }
    return area.flatMap { $0.count == 4 ? CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) : nil }
  }

  private func loadPictures() {
    guard let entry else { return }
    let show = entry.show
    let (file, taken) = (book.slides(entry.id), book.pictures(entry.id))
    lights = taken.lights
    let keys = Set(
      show.scenes.indices.flatMap { scene in
        show.scenes[scene].own.indices.compactMap { key(scene, $0) }
      }
    ).subtracting(pictures.keys)
    Task { [weak self] in
      for key in keys.sorted() {
        let picture = await Task.detached {
          key.hasPrefix("slide ")
            ? Slides.picture(Int(key.dropFirst(6)) ?? 1, of: file, fitting: CGSize(width: 1_200, height: 900))
            : taken.picture(key)
        }.value
        guard let self, self.entry?.id == entry.id else { return }
        if let picture { pictures[key] = NSImage(cgImage: picture, size: .zero) }
      }
    }
  }

  // MARK: - The lines

  private static func beats(_ part: Part, _ scene: Show.Scene) -> [Show.Beat] {
    switch part {
    case .beats: scene.beats
    case .extra: scene.extra ?? []
    case .brief: scene.brief.map { [Show.Beat(say: $0)] } ?? []
    }
  }

  private static func put(_ beats: [Show.Beat], _ part: Part, in scene: inout Show.Scene) {
    switch part {
    // A scene says something.
    case .beats: if !beats.isEmpty { scene.beats = beats }
    case .extra: scene.extra = beats.isEmpty ? nil : beats
    case .brief: scene.brief = beats.first?.say
    }
  }

  private static func parts(_ scene: Show.Scene) -> [Part] {
    switch scene.counts {
    case .brief: scene.brief?.isEmpty == false ? [.brief] : [.beats]
    // Said when time is short, and approved with the rest: so it is there to read.
    case .normal: scene.brief?.isEmpty == false ? [.beats, .brief] : [.beats]
    case .key: [.beats, .extra]
    }
  }

  /// What is said of a scene by how much it counts, with what Sosia changed in it.
  func lines(_ index: Int) -> [Line] {
    // One drawn a moment ago may ask once more, and this script may be shorter.
    guard let show, show.scenes.indices.contains(index) else { return [] }
    let scene = show.scenes[index]
    let was = before.flatMap { before in ShowDiff.before(index, of: show, in: before).map { before.scenes[$0] } }
    return Self.parts(scene).flatMap { part in
      let now = Self.beats(part, scene)
      return ShowDiff.rows(was: was.map { Self.beats(part, $0) } ?? now, now: now).map { Line(part: part, row: $0) }
    }
  }

  var chosen: Line? {
    let lines = lines(scene)
    return lines.indices.contains(line) ? lines[line] : lines.last
  }

  func choose(_ scene: Int, _ line: Int) {
    (self.scene, self.line) = (scene, line)
    stay()
  }

  /// What the owner has before them, for the model.
  var looked: String? {
    guard let show, show.scenes.indices.contains(scene) else { return nil }
    let line = lines(scene).indices.contains(line) ? lines(scene)[line].beat.say : nil
    return "Their Presentations window is open on “\(DataWords.plain(show.title, 80))”, at scene \(scene + 1), "
      + "“\(DataWords.plain(show.scenes[scene].title, 80))”"
      + (line.map { ", line “\(DataWords.plain($0, 200))”" } ?? "")
      + ". What they ask to change without naming another is about that one: present change with its name. “This scene” and "
      + "“this line” are those."
  }

  /// What was looked at may be gone.
  private func stay() {
    scene = min(max(scene, 0), max((show?.scenes.count ?? 1) - 1, 0))
    line = min(max(line, 0), max(lines(scene).count - 1, 0))
  }

  // MARK: - Changing it

  /// `earlier`: the same done to the script as it was before Sosia changed it, so that the owner's own change isn't marked
  /// as Sosia's.
  func change(_ edit: (inout Show) -> Void, earlier: ((inout Show) -> Void)? = nil) {
    guard var new = entry else { return }
    edit(&new.show)
    guard new.show != entry?.show else { return }
    // Another word is another script: approved it isn't, until it is approved again.
    new.isApproved = false
    entry = new
    if var before {
      if let earlier { earlier(&before) } else { edit(&before) }
      self.before = before == new.show ? nil : before
      book.setBefore(new.id, self.before)
    }
    stay()
    saving?.cancel()
    saving = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(500))
      if !Task.isCancelled { self?.keepNow() }
    }
  }

  private func edit(_ line: Line, _ scene: Int, _ edit: @escaping (inout Show.Beat) -> Void) {
    changeLine(line, scene) { edit(&$0[$1]) }
  }

  /// `edit`: the lines it is among, and which it is.
  private func changeLine(_ line: Line, _ scene: Int, _ edit: @escaping (inout [Show.Beat], Int) -> Void) {
    guard let show else { return }
    let was = before.flatMap { ShowDiff.before(scene, of: show, in: $0) }
    let apply = { (scene: inout Show.Scene, place: Int) in
      var beats = Self.beats(line.part, scene)
      guard beats.indices.contains(place) else { return }
      edit(&beats, place)
      Self.put(beats, line.part, in: &scene)
    }
    change {
      if $0.scenes.indices.contains(scene) { apply(&$0.scenes[scene], line.row.now) }
    } earlier: {
      if let was, line.row.kind == .same { apply(&$0.scenes[was], line.row.was) }
    }
  }

  func setSay(_ words: String, _ line: Line, _ scene: Int) {
    edit(line, scene) { $0.say = String(words.prefix(Show.sayLimit)) }
  }

  func setFixed(_ isFixed: Bool, _ line: Line, _ scene: Int) { edit(line, scene) { $0.fixed = isFixed ? true : nil } }

  /// Out of the script. Its steps go with it.
  func leaveOut(_ line: Line, _ scene: Int) {
    changeLine(line, scene) { $0.remove(at: $1) }
  }

  /// In the script as it was before Sosia changed it, too: there by its title.
  private func changeScene(_ index: Int, _ edit: @escaping (inout Show, Int) -> Void) {
    guard let show, show.scenes.indices.contains(index) else { return }
    let title = show.scenes[index].title
    change {
      edit(&$0, index)
    } earlier: {
      if let was = $0.scenes.firstIndex(where: { $0.title == title }) { edit(&$0, was) }
    }
  }

  func remove(scene index: Int) {
    guard show?.scenes.count ?? 0 > 1 else { return }
    changeScene(index) { if $0.scenes.count > 1 { $0.scenes.remove(at: $1) } }
    troubles = [:]
  }

  func move(scene index: Int, to new: Int) {
    guard let count = show?.scenes.count, (0..<count).contains(new), new != index else { return }
    changeScene(index) { show, at in
      let scene = show.scenes.remove(at: at)
      show.scenes.insert(scene, at: min(new, show.scenes.count))
    }
    troubles = [:]
    choose(new, 0)
    loadPictures()
  }

  /// How much a scene counts. What isn't written for that yet, Sosia writes.
  func setWeight(_ weight: Show.Weight, _ index: Int) {
    guard let show, show.scenes.indices.contains(index), show.scenes[index].counts != weight else { return }
    changeScene(index) { $0.scenes[$1].weight = weight == .normal ? nil : weight }
    scene = index
    line = 0
    let scene = show.scenes[index]
    let place = "Scene \(index + 1), “\(scene.title)”"
    if weight == .key, scene.extra?.isEmpty != false {
      write(
        "\(place), is now the one that matters most (key). Write its extra: one or two beats with a real example, from the documents or "
          + "the product, lit where it shows. Change nothing else.")
    } else if weight == .brief, scene.brief?.isEmpty != false {
      write("\(place), is now brief. Write its brief: all of it in one or two sentences. Change nothing else.")
    }
  }

  // MARK: What Sosia changed

  func keep(_ line: Line, _ scene: Int) {
    guard var before, let show, let was = ShowDiff.before(scene, of: show, in: before) else { return }
    var beats = Self.beats(line.part, before.scenes[was])
    ShowDiff.keep(line.row, in: &beats)
    Self.put(beats, line.part, in: &before.scenes[was])
    // The last of a scene's changes: how much it counts, and the rest of it, stand too.
    self.before = before
    if lines(scene).allSatisfy({ !$0.row.isChange }) { before.scenes[was] = show.scenes[scene] }
    self.before = before == show ? nil : before
    book.setBefore(entry?.id ?? "", self.before)
  }

  func undo(_ line: Line, _ scene: Int) {
    change {
      guard $0.scenes.indices.contains(scene) else { return }
      var beats = Self.beats(line.part, $0.scenes[scene])
      ShowDiff.undo(line.row, in: &beats)
      Self.put(beats, line.part, in: &$0.scenes[scene])
    } earlier: { _ in
    }
  }

  func keepAll() {
    before = nil
    if let id = entry?.id { book.setBefore(id, nil) }
  }

  func undoAll() {
    guard let before else { return }
    change {
      $0 = before
    } earlier: { _ in
    }
    loadPictures()
  }

  /// "3 lines changed, 20 s longer". Nil when there is nothing to look at.
  var changes: String? {
    guard let show, let before else { return nil }
    let count = show.scenes.indices.map { lines($0).filter(\.row.isChange).count }.reduce(0, +)
    let others = [
      show.scenes.map(\.start) == before.scenes.map(\.start) || show.scenes.count != before.scenes.count
        ? nil : "the way to a scene",
      show.stage == before.stage ? nil : "what it may show", show.notes == before.notes ? nil : "its notes",
      show.questions == before.questions ? nil : "the questions", show.close == before.close ? nil : "its last words",
    ].compactMap { $0 }
    let titles = Set(show.scenes.map(\.title))
    let gone = before.scenes.filter { !titles.contains($0.title) }.count
    let new = show.scenes.indices.filter { ShowDiff.before($0, of: show, in: before) == nil }.count
    let time = Int((show.seconds - before.seconds).rounded())
    return [
      count == 0 ? nil : count == 1 ? "1 line changed" : "\(count) lines changed",
      new == 0 ? nil : new == 1 ? "1 new scene" : "\(new) new scenes",
      gone == 0 || new > 0 && gone <= new && show.scenes.count == before.scenes.count
        ? nil : gone == 1 ? "1 scene taken out" : "\(gone) scenes taken out",
      others.isEmpty ? nil : "changed: \(others.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))))",
      count == 0 && new == 0 && gone == 0 && others.isEmpty ? "\(name()) changed it" : nil,
      abs(time) < 2 ? nil : "\(abs(time)) s \(time > 0 ? "longer" : "shorter")",
    ].compactMap { $0 }.joined(separator: ", ")
  }

  /// Puts right what the check found, and checks again. What the page said isn't in these words, which count as the owner's: the
  /// script tool gives it, as data.
  private func mend(_ count: Int) {
    let was = show
    if mends.times == 0 { mends.steps = count }
    mends.times += 1
    mending = count
    write(
      "The check found steps that don't work. Use script: it names each, and what the page had. Correct those steps, their then and "
        + "their light, so that the same thing is shown, with words that are on the page. then must be something the step brings, "
        + "that wasn't there before. Change what is said only where it is no longer true. Don't check it yourself: it is checked "
        + "again as soon as you are done. If it can't be put right, change nothing and say why."
    ) { [weak self] told in
      guard let self else { return }
      mending = nil
      guard told != .stopped else { return mends = (0, 0) }
      // The press was for the pages that were in it then. Another is the owner's to look at first.
      guard let show, let was, show.pages.isSubset(of: was.pages) else {
        mends = (0, 0)
        message = "\(name()) put in a page that wasn't there before. Look at it, then check the steps again."
        return
      }
      guard show != was, show.trouble == nil else {
        mends = (0, 0)
        message = message ?? "\(name()) couldn't put it right. What would you like it to do there?"
        return
      }
      start(.check, isAgain: true)
    }
  }

  /// Tells Sosia what to change.
  func write(_ words: String, then: ((AskEnd) -> Void)? = nil) {
    let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty, !isWriting, let entry else { return }
    keepNow()
    message = nil
    isWriting = true
    let title = entry.show.title
    Task { [weak self] in
      let told = await self?.ask(
        "This is about the presentation “\(title)”, typed in its window. Use present change with name “\(title)”, after script if you "
          + "don't know it as it is now. Do only what is asked, and leave every other line word for word. Then say one short sentence.\n"
          + words)
      guard let self else { return }
      isWriting = false
      if told == .notTold { message = "\(name()) couldn't be told just now. Try again in a moment." }
      then?(told ?? .stopped)
    }
  }

  func shorten(_ line: Line, _ scene: Int) {
    write(
      "Make this line of scene \(scene + 1) shorter, with the same meaning, and change nothing else: “\(line.beat.say)”"
    )
  }

  // MARK: Questions

  func addSource(_ file: URL) {
    // The owner chose it here, so it may be read for this one.
    guard let id = entry?.id, !sources.contains(file.path) else { return }
    Task { [weak self] in
      let papers = await Task.detached { ShowPapers(file) }.value
      guard let self, entry?.id == id else { return }
      guard papers.files.count + papers.code.count > 0 else {
        message = "Nothing in “\(file.lastPathComponent)” can be read."
        return
      }
      message = nil
      book.setSources(id, sources + [file.path])
      sources = book.sources(id)
    }
  }

  func leaveOut(_ source: String) {
    guard let id = entry?.id else { return }
    book.setSources(id, sources.filter { $0 != source })
    sources = book.sources(id)
  }

  func question(_ index: Int) -> Show.Question? {
    guard let questions = show?.questions, questions.indices.contains(index) else { return nil }
    return questions[index]
  }

  func setQuestion(_ index: Int, _ edit: (inout Show.Question) -> Void) {
    change {
      guard var questions = $0.questions, questions.indices.contains(index) else { return }
      edit(&questions[index])
      $0.questions = questions
    }
  }

  func addQuestion() {
    guard show?.questions?.count ?? 0 < Show.questionLimit else { return }
    change { $0.questions = ($0.questions ?? []) + [.init(ask: "New question")] }
  }

  func removeQuestion(_ index: Int) {
    change {
      if $0.questions?.indices.contains(index) == true { $0.questions?.remove(at: index) }
      if $0.questions?.isEmpty == true { $0.questions = nil }
    }
  }

  /// With the ones there are kept, as the owner may have answered them.
  func thinkOfQuestions() {
    write(
      "Think of what these people are likely to ask, the hard ones too: about eight in all. Answer each from the documents (look_up) in "
        + "one or two sentences, a question of judgement with a view of your own. Leave out the answer when nothing says it. Set them as "
        + "questions, with those that are there already kept word for word. Change nothing else.")
  }

  var openQuestions: Int { show?.questions?.filter(\.isOpen).count ?? 0 }

  // MARK: - Doing something with it

  /// What was typed is on disk before anything is done with it.
  func keepNow() {
    guard saving != nil, let now = entry else { return }
    saving?.cancel()
    saving = nil
    guard let new = try? book.keep(now.show, as: now.id) else { return message = "It couldn't be saved." }
    entry = new
    kept = new.show
  }

  func start(_ mode: ShowRun.Mode, from scene: Int = 0, isAgain: Bool = false) {
    keepNow()
    if !isAgain { mends = (0, 0) }
    message = entry?.show.trouble
    guard let entry, message == nil else { return }
    begin(entry.id, mode, scene)
  }

  /// Of what is on the screen, the changes in it too.
  func approve() {
    keepNow()
    message = entry?.show.trouble
    guard let entry, message == nil else { return }
    keepAll()
    book.approve(entry)
    self.entry = book.read(entry.id)
  }

  func delete() {
    guard let entry else { return }
    saving?.cancel()
    saving = nil
    book.delete(entry.id)
    self.entry = nil
    open(nil)
  }

  /// `isWhole`: it got to its end, rather than being stopped.
  func checked(_ found: [ShowRun.Trouble], isWhole: Bool) {
    troubles = Dictionary(found.map { ($0.scene, $0.words) }) { $0 + "\n" + $1 }
    isChecked = isWhole && found.isEmpty
    pictures = pictures.filter { $0.key.hasPrefix("slide ") }
    loadPictures()
    if let first = found.first { choose(first.scene, 0) }
    let steps = { $0 == 1 ? "one step" : "\($0) steps" }
    if isWhole, mends.times < Self.mendLimit, found.contains(where: \.canMend) { return mend(found.count) }
    message =
      !found.isEmpty
      ? found.count == 1 ? "One step didn't work." : "\(found.count) steps didn't work."
      : !isWhole
        ? "The check was stopped before the end."
        : mends.times > 0 ? "\(name()) put \(steps(mends.steps)) right. Every step works now." : "Every step worked."
    mends = (0, 0)
  }
}
