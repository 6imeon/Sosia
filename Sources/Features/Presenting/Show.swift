import Brain
import CryptoKit
import Foundation

/// What Sosia presents (plan 111): scenes made of beats, and the only places it may show and touch. The owner reads it,
/// changes it and approves it; then it runs as written, with no model in it.
nonisolated struct Show: Codable, Sendable, Equatable {
  static let sceneLimit = 30
  static let beatLimit = 12
  static let sayLimit = 400
  static let notesLimit = 12_000
  static let extraLimit = 3
  static let questionLimit = 12
  static let answerLimit = 500

  var title: String
  var audience: String?
  /// The only places it may show and touch.
  var stage: ShowStage
  /// The deck it goes through, if there is one: its path.
  var deck: String?
  var scenes: [Scene]
  /// What it may answer questions from, written from the documents.
  var notes: String?
  /// It is for a recording: nobody is there to be asked anything, and it ends with its last words.
  var recorded: Bool?
  /// The last words, after the questions: the point, and what is wanted. For people who are there.
  var close: String?
  /// What they may ask, with an answer got ready.
  var questions: [Question]?

  var isRecorded: Bool { recorded == true }

  struct Question: Codable, Sendable, Equatable {
    var ask: String
    /// Nil: nothing Sosia was given says.
    var answer: String?
    /// Where the answer is from.
    var from: String?

    var isOpen: Bool { answer?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false }
  }

  /// How much a scene counts.
  enum Weight: String, Codable, Sendable, CaseIterable { case brief, normal, key }

  struct Scene: Codable, Sendable, Equatable {
    var title: String
    /// How to get to its page from anywhere, done each time before its first words.
    var start: [ShowStep]?
    var beats: [Beat]
    var weight: Weight?
    /// All of it in a sentence or two, for when it matters less or time is short. Its steps are done all the same, so what
    /// comes after finds the product as it should be.
    var brief: String?
    /// Said too when it matters most, such as an example. No steps, for the same reason.
    var extra: [Beat]?

    var counts: Weight { weight ?? .normal }
    /// All its own beats, the extra ones last. `Line.at` counts in these.
    var own: [Beat] { beats + (extra ?? []) }
  }

  /// One or two sentences, and what happens as they begin.
  struct Beat: Codable, Sendable, Equatable {
    var say: String
    /// The slide it is about, from 1.
    var slide: Int?
    var steps: [ShowStep]?
    var light: Light?
    /// It asks the people there something: it waits for them. Left out of a recording.
    var asks: Bool?
    /// The owner's own words: Sosia never changes them.
    var fixed: Bool?
  }

  /// What is lit while the rest is dimmed: a control by its words, or a part of the window or slide, from 0 to 1.
  struct Light: Codable, Sendable, Equatable {
    var on: String?
    var role: String?
    var near: String?
    var area: [Double]?

    /// The way it is found on a page: as a step that waits for it.
    var found: ShowStep? {
      on.map { ShowStep(fields: ["do": "wait", "on": $0, "role": role, "near": near].compactMapValues { $0 }) }
    }
  }

  /// A part of it from the model's own words. What is wrong is said by where it is.
  static func part<Part: Decodable>(_: Part.Type, _ value: JSONValue, _ name: String) throws(ToolArgs.Bad) -> Part {
    do { return try JSONDecoder().decode(Part.self, from: JSONEncoder().encode(value)) } catch {
      let context: DecodingError.Context? =
        switch error as? DecodingError {
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context): context
        case .keyNotFound(let key, let context):
          DecodingError.Context(codingPath: context.codingPath + [key], debugDescription: "it is required")
        default: nil
        }
      let place = (context?.codingPath ?? []).map { $0.intValue.map { "[\($0 + 1)]" } ?? ".\($0.stringValue)" }.joined()
      throw ToolArgs.Bad(words: "bad_args: \(name)\(place): \(context?.debugDescription ?? "it couldn't be read")")
    }
  }

  // MARK: How long it takes

  /// What a person talks at when presenting (docs/research/presenting.md).
  static let wordsAMinute = 145.0

  /// How long the people there are given to say something.
  static let opening = 4.0

  static func seconds(of beat: Beat) -> Double {
    let words = beat.say.split(whereSeparator: \.isWhitespace).count
    let steps = Double(beat.steps?.count ?? 0) + (beat.slide == nil ? 0 : 0.5)
    // A step goes on while it is talked about.
    return max(Double(words) / wordsAMinute * 60, steps * 1.5) + ShowRun.betweenBeats
      + (beat.asks == true ? opening : 0)
  }

  func seconds(ofScene index: Int, isShort: Bool = false) -> Double {
    lines(ofScene: index, isShort: isShort).map { Self.seconds(of: $0.beat) }.reduce(0, +) + ShowRun.betweenScenes
      - ShowRun.betweenBeats
  }

  var seconds: Double { scenes.indices.map { seconds(ofScene: $0) }.reduce(0, +) }

  static func time(_ seconds: Double) -> String {
    let whole = Int((seconds / 5).rounded(.up)) * 5
    return whole < 60 ? "\(whole) s" : whole % 60 == 0 ? "\(whole / 60) min" : "\(whole / 60) min \(whole % 60) s"
  }

  // MARK: Changed by Sosia

  /// This one, written by Sosia over `old`: what it left out of a scene it wrote again stays as it was, and only the owner says
  /// which lines are theirs. `lost`: one of those that is gone or reads otherwise.
  func over(_ old: Show) -> (show: Show, lost: String?) {
    var new = self
    let all = old.scenes.flatMap(\.own)
    let fixed = Set(all.filter { $0.fixed == true }.map(\.say))
    var there: Set<String> = []
    func mark(_ beats: [Beat]) -> [Beat] {
      beats.map { beat in
        var beat = beat
        beat.fixed = fixed.contains(beat.say) ? true : nil
        if beat.fixed == true { there.insert(beat.say) }
        return beat
      }
    }
    for index in new.scenes.indices {
      if let was = old.scenes.first(where: { $0.title == new.scenes[index].title }) {
        new.scenes[index].weight = new.scenes[index].weight ?? was.weight
        new.scenes[index].brief = new.scenes[index].brief ?? was.brief
        new.scenes[index].extra = new.scenes[index].extra ?? was.extra
      }
      new.scenes[index].beats = mark(new.scenes[index].beats)
      if let extra = new.scenes[index].extra { new.scenes[index].extra = mark(extra) }
    }
    return (new, fixed.subtracting(there).sorted().first)
  }

  // MARK: What is said

  /// A beat as it is said, and which of the scene's own it is: its beats, then the extra ones. Its picture is that one's.
  struct Line: Sendable, Equatable {
    var beat: Beat
    var at: Int
  }

  /// What is said of a scene, by how much it counts. `isShort`: time is short, so only the key ones are whole.
  func lines(ofScene index: Int, isShort: Bool = false) -> [Line] {
    guard scenes.indices.contains(index) else { return [] }
    let scene = scenes[index]
    let isBrief = scene.counts == .brief || isShort && scene.counts != .key
    if isBrief, let brief = scene.brief, !brief.isEmpty { return [Self.brief(brief, scene)] }
    var lines = (scene.beats + (scene.counts == .key ? scene.extra ?? [] : [])).enumerated().map {
      Line(beat: $0.element, at: $0.offset)
    }
    guard isRecorded else { return lines }
    let whole = lines
    // Its question goes, and what is done with it stays: what comes after leans on it.
    var left: [ShowStep] = []
    lines = lines.reduce(into: []) { lines, line in
      var line = line
      guard line.beat.asks != true else { return left += line.beat.steps ?? [] }
      if !left.isEmpty { line.beat.steps = left + (line.beat.steps ?? []) }
      left = []
      lines.append(line)
    }
    if !left.isEmpty, let last = lines.indices.last { lines[last].beat.steps = (lines[last].beat.steps ?? []) + left }
    if index == scenes.count - 1, let last = lines.last, let words = Self.withoutQuestion(last.beat.say) {
      lines[lines.count - 1].beat.say = words
    }
    return lines.isEmpty ? whole : lines
  }

  static func brief(_ words: String, _ scene: Scene) -> Line {
    let steps = scene.beats.flatMap { $0.steps ?? [] }
    let slide = scene.beats.lazy.compactMap(\.slide).first
    let last = scene.beats.lastIndex { $0.light != nil && $0.slide == slide } ?? scene.beats.count - 1
    return Line(
      beat: Beat(
        say: words, slide: slide, steps: steps.isEmpty ? nil : steps, light: scene.beats[last].light), at: last)
  }

  /// "Thank you. What would you like to ask?" is "Thank you." when nobody is there. Nil: it asks nothing, or nothing else.
  static func withoutQuestion(_ words: String) -> String? {
    var sentences: [Substring] = []
    words.enumerateSubstrings(in: words.startIndex..., options: .bySentences) { _, range, _, _ in
      sentences.append(words[range])
    }
    let count = sentences.count
    while let last = sentences.last?.trimmingCharacters(in: .whitespacesAndNewlines), last.hasSuffix("?") {
      sentences.removeLast()
    }
    guard sentences.count < count, !sentences.isEmpty else { return nil }
    return sentences.joined().trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// The places a scene goes to, in order.
  func goes(in scene: Int) -> [Int] {
    guard scenes.indices.contains(scene) else { return [] }
    return ((scenes[scene].start ?? []) + scenes[scene].beats.flatMap { $0.steps ?? [] })
      .filter(\.goes).compactMap { $0.fields["to"].flatMap(stage.index(named:)) }
  }

  /// The places it goes to by name, each once, in the order they come: got ready before the first word.
  var gone: [Int] {
    var seen: Set<Int> = []
    return scenes.indices.flatMap(goes).filter { seen.insert($0).inserted }
  }

  /// Every place and page it could open by itself, as the owner reads them: more of them is something they haven't seen.
  var pages: Set<String> {
    let steps = scenes.flatMap { ($0.start ?? []) + $0.own.flatMap { $0.steps ?? [] } }
    return Set(stage.places.flatMap { [$0.app, $0.home].compactMap { $0 } + ($0.sites ?? []) })
      .union(steps.compactMap { $0.fields["url"] })
  }

  /// Live, its last sentence may leave out that questions are welcome.
  var invites: Bool { scenes.indices.last.flatMap { lines(ofScene: $0).last?.beat.say.contains("?") } ?? false }

  /// What the screen shows at one of a scene's own beats, by all that was done to get there: the same for two lines with
  /// nothing done between them, and still the same when only words change.
  func sight(_ scene: Int, _ at: Int) -> String {
    guard scenes.indices.contains(scene) else { return "" }
    let steps =
      ShowRun.way(to: scene, in: self, isOpen: true) + scenes[scene].beats.prefix(at + 1).flatMap { $0.steps ?? [] }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(steps) else { return "" }
    return SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
  }

  // MARK: What was approved

  /// Of exactly this script and these places: another word in it is another mark.
  var mark: String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(self) else { return "" }
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  /// What is wrong with it, for the model to put right; nil when it can be shown.
  var trouble: String? {
    if title.trimmingCharacters(in: .whitespaces).isEmpty { return "title is required" }
    if scenes.isEmpty { return "it has no scenes" }
    if scenes.count > Self.sceneLimit { return "at most \(Self.sceneLimit) scenes" }
    if notes?.count ?? 0 > Self.notesLimit { return "notes: at most \(Self.notesLimit) letters" }
    if close?.count ?? 0 > Self.sayLimit { return "close: at most \(Self.sayLimit) letters" }
    if let questions {
      if questions.count > Self.questionLimit { return "questions: at most \(Self.questionLimit)" }
      if questions.contains(where: { $0.ask.isEmpty || $0.ask.count > 200 || $0.answer?.count ?? 0 > Self.answerLimit })
      {
        return "questions: ask is required, at most 200 letters, and an answer at most \(Self.answerLimit)"
      }
    }
    if let words = stage.trouble { return words }
    for (index, scene) in scenes.enumerated() {
      let name = "scene \(index + 1)"
      if scene.title.isEmpty { return "\(name) has no title" }
      if scene.beats.isEmpty { return "\(name) has no beats" }
      if scene.beats.count > Self.beatLimit { return "\(name): at most \(Self.beatLimit) beats" }
      if scene.beats.allSatisfy({ $0.asks == true }) { return "\(name) only asks; it has to say something too" }
      if scene.brief?.count ?? 0 > Self.sayLimit { return "\(name): brief is at most \(Self.sayLimit) letters" }
      let extra = scene.extra ?? []
      if extra.count > Self.extraLimit { return "\(name): at most \(Self.extraLimit) extra beats" }
      if extra.contains(where: { $0.steps?.isEmpty == false }) {
        return "\(name): extra has no steps, as it isn't always said; light something that is there after the last beat"
      }
      for (number, beat) in (scene.beats + extra).enumerated() {
        let place = number < scene.beats.count ? "\(name), beat \(number + 1)" : "\(name), extra"
        if beat.say.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "\(place): say is required" }
        if beat.say.count > Self.sayLimit { return "\(place): say is at most \(Self.sayLimit) letters; split it" }
        if beat.slide != nil, deck == nil { return "\(place): a slide needs a deck" }
        if let slide = beat.slide, slide < 1 { return "\(place): slides count from 1" }
        if let area = beat.light?.area {
          guard area.count == 4, area.allSatisfy({ (0...1).contains($0) }), area[2] > 0, area[3] > 0 else {
            return "\(place): area is [x, y, width, height], each from 0 to 1"
          }
        } else if let light = beat.light, light.on?.isEmpty != false {
          return "\(place): light needs on, a control's words, or area"
        }
        if number == 0, stage.places.count > 1, let first = scene.start?.first, !first.arrives {
          return "\(name): with more than one place, start begins with go, to the one this scene is in"
        }
        for step in (beat.steps ?? []) + (number == 0 ? scene.start ?? [] : []) {
          do { _ = try step.listed() } catch { return "\(place): \(error.words)" }
          if let words = stage.trouble(opening: step) { return "\(place): \(words)" }
        }
      }
    }
    if deck == nil, stage.places.isEmpty { return "places is required: the apps and sites it may show" }
    return nil
  }
}

/// A step of a scene: the same as one of `do`, a page to open, or another of the places to go to.
nonisolated struct ShowStep: Codable, Sendable, Equatable {
  /// As the model wrote it, in the names `do` has. More than those: `url`, with `do` open, and `go`, with `to`.
  var fields: [String: String]
  var path: [String]?

  static let names: Set<String> = ["do", "on", "role", "near", "text", "keys", "path", "app", "url", "to", "then"]
  /// To a place as it was left: its own tab or window comes to the front.
  static let go = "go"

  init(fields: [String: String], path: [String]? = nil) { (self.fields, self.path) = (fields, path) }

  var url: URL? { fields["url"].flatMap(URL.init(string:)) }
  var opensPage: Bool { fields["do"] == "open" && fields["url"] != nil }
  var goes: Bool { fields["do"] == Self.go }
  /// It gets to a place from anywhere.
  var arrives: Bool { goes || fields["do"] == "open" }

  /// Nil for a page, which `open` takes by its address, and for a place to go to.
  func listed() throws(ToolArgs.Bad) -> ListedStep? {
    if goes {
      guard fields["to"]?.isEmpty == false else { throw ToolArgs.Bad(words: "bad_args: go needs to: a place's name") }
      return nil
    }
    if opensPage {
      guard let url, ["http", "https", "file"].contains(url.scheme) else {
        throw ToolArgs.Bad(words: "bad_args: url must be a whole address, such as https://app.example.com")
      }
      return nil
    }
    var arguments = fields.mapValues { JSONValue.string($0) }
    if let path { arguments["path"] = .array(path.map { .string($0) }) }
    return try ListedStep(ToolArgs(.object(arguments), known: ListedStep.names))
  }

  // Kept as the model writes it: {"do": "press", "on": "New invoice"}.

  private struct Name: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ name: String) { stringValue = name }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue _: Int) { nil }
  }

  init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: Name.self)
    fields = [:]
    for name in values.allKeys where name.stringValue != "path" {
      guard Self.names.contains(name.stringValue) else {
        throw DecodingError.dataCorruptedError(forKey: name, in: values, debugDescription: "a step has no such part")
      }
      fields[name.stringValue] = try values.decode(String.self, forKey: name)
    }
    path = try values.decodeIfPresent([String].self, forKey: Name("path"))
  }

  func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: Name.self)
    for (name, value) in fields { try values.encode(value, forKey: Name(name)) }
    try values.encodeIfPresent(path, forKey: Name("path"))
  }

  /// For the owner: "Press “New invoice”".
  var words: String {
    let on = fields["on"].map { "“\($0)”" } ?? ""
    switch fields["do"] {
    case "press": return "Press \(on)"
    case "double_click": return "Double-click \(on)"
    case "type": return "Type “\(fields["text"] ?? "")”" + (on.isEmpty ? "" : " in \(on)")
    case "set": return "Set \(on) to “\(fields["text"] ?? "")”"
    case "select": return "Pick \(on)"
    case "key": return "Press \(fields["keys"] ?? "")"
    case "menu": return "Choose \((path ?? []).joined(separator: " → "))"
    case "wait": return "Wait for \(on)"
    case Self.go: return "Go to \(fields["to"] ?? "")"
    case "open": return "Open \(url.map(ShowStage.short) ?? fields["app"] ?? "")"
    default: return fields["do"] ?? ""
    }
  }
}
