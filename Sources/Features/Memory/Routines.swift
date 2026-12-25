import Brain
import CryptoKit
import Foundation
import Safety
import Synchronization

/// A job the owner asked Sosia to keep, to be done again without working it out afresh (plan 71). Its steps are those of
/// the `do` tool, with `{month}` where an input goes. It holds no approval: each step takes the ordinary way every time.
nonisolated struct Routine: Equatable, Sendable, Identifiable {
  var name: String
  /// When to use it, in a line.
  var when: String
  var inputs: [String]
  var steps: [JSONValue]
  var checks: [JSONValue]
  /// The file is as Sosia wrote it with the owner's Return. Changed since, or put there by something else, its steps
  /// count as from the screen, so each one asks.
  var isAsKept = true

  var id: String { Self.key(name) }

  static let stepLimit = 40
  static let inputLimit = 6
  static let nameLimit = 60
  static let whenLimit = 160
  static let valueLimit = 500

  /// Its file's name: letters, of any language, digits and dashes, so it can't leave the folder.
  static func key(_ name: String) -> String {
    let words = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
      .split { !$0.isLetter && !$0.isNumber }
    return String(words.joined(separator: "-").prefix(Self.nameLimit))
  }

  enum Bad: Error, Equatable {
    case words(String)
    var words: String { if case .words(let words) = self { words } else { "" } }
  }

  /// Read and checked: a mistake is found when it is kept, not half way through a run.
  init(name: String, when: String, inputs: [String], steps: [JSONValue], checks: [JSONValue]) throws(Bad) {
    self.name = Notebook.oneLine(name)
    self.when = Notebook.oneLine(when)
    // A tick is for the checklist of the day it was kept.
    let steps = steps.map { step -> JSONValue in
      guard case .object(let fields) = step else { return step }
      return .object(fields.filter { $0.key != "tick" })
    }
    (self.inputs, self.steps, self.checks) = (inputs, steps, checks)
    guard !Self.key(name).isEmpty, self.name.count <= Self.nameLimit else {
      throw .words("bad_args: a routine needs a short name with letters in it")
    }
    guard self.when.count <= Self.whenLimit else { throw .words("bad_args: when is one short line") }
    guard inputs.count <= Self.inputLimit, Set(inputs).count == inputs.count,
      inputs.allSatisfy({ $0.wholeMatch(of: /[a-z][a-z0-9_]{0,30}/) != nil })
    else { throw .words("bad_args: at most \(Self.inputLimit) inputs, each a different lower-case word") }
    guard !steps.isEmpty, steps.count <= Self.stepLimit else {
      throw .words("bad_args: a routine has 1 to \(Self.stepLimit) steps")
    }
    guard !checks.isEmpty, checks.count <= DoneCheck.limit else {
      throw .words("bad_args: a routine needs what must be true once it is done, in checks")
    }
    for input in inputs
    where !(steps + checks).contains(where: { Self.texts(in: $0).contains { $0.contains("{\(input)}") } }) {
      throw .words("bad_args: no step uses {\(input)}")
    }
    let example = Dictionary(uniqueKeysWithValues: inputs.map { ($0, "example") })
    _ = try filled(example)
    let words = texts.joined(separator: "\n")
    // A field's name says what is typed in it: "PIN", then "4412".
    // The name may be in the step before, which pressed the field.
    let named = steps.indices.compactMap { index -> String? in
      guard let text = steps[index]["text"]?.string else { return nil }
      let on = steps[index]["on"]?.string ?? (index > 0 ? steps[index - 1]["on"]?.string : nil)
      return on.map { "\($0): \(text)" }
    }
    guard !(texts + named).contains(where: Notebook.holdsSecret), !RiskRules.looksLikeCard(words) else {
      throw .words("blocked: a password, code or card number can't be kept in a routine; the user does that step")
    }
  }

  /// Every text its steps hold, but for the names of the steps' parts.
  var texts: [String] { (steps + checks).flatMap(Self.texts) }

  private static func texts(in value: JSONValue) -> [String] {
    switch value {
    case .string(let text): [text]
    case .array(let items): items.flatMap(texts)
    case .object(let fields): fields.values.flatMap(texts)
    default: []
    }
  }

  /// What it holds, as kept and with the inputs put in, for the rule on addresses and amounts.
  func words(with values: [String: String]) -> [String] {
    texts + (steps + checks).flatMap { Self.texts(in: Self.fill($0, values)) }
  }

  /// Its steps and checks with the inputs put in.
  func filled(_ values: [String: String]) throws(Bad) -> (steps: [ListedStep], checks: [DoneCheck]) {
    let missing = inputs.filter { values[$0]?.isEmpty != false }
    guard missing.isEmpty else {
      throw .words("needs: \(missing.joined(separator: ", ")); ask the user if they didn't say")
    }
    if let other = values.keys.first(where: { !inputs.contains($0) }) {
      throw .words("bad_args: this routine has no input called \(other)")
    }
    guard values.values.allSatisfy({ $0.count <= Self.valueLimit }) else {
      throw .words("bad_args: an input is too long")
    }
    do {
      return (
        try steps.map { try ListedStep(ToolArgs(Self.fill($0, values), known: ListedStep.names)) },
        try checks.map { try DoneCheck(ToolArgs(Self.fill($0, values), known: DoneCheck.names)) }
      )
    } catch { throw .words(SosiaToolHost.words(error)) }
  }

  /// In one pass, so an input's own words are never read as another input's place.
  private static func fill(_ value: JSONValue, _ values: [String: String]) -> JSONValue {
    switch value {
    case .string(let text):
      .string(text.replacing(/\{([a-z][a-z0-9_]*)\}/) { values[String($0.1)] ?? String($0.0) })
    case .array(let items): .array(items.map { fill($0, values) })
    case .object(let fields): .object(fields.mapValues { fill($0, values) })
    default: value
    }
  }

  // MARK: The file

  var file: Data {
    get throws {
      let value: JSONValue = [
        "name": .string(name), "when": .string(when), "inputs": .array(inputs.map { .string($0) }),
        "steps": .array(steps), "checks": .array(checks),
      ]
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      return try encoder.encode(value)
    }
  }

  init?(file: Data) {
    guard let value = try? JSONDecoder().decode(JSONValue.self, from: file), let name = value["name"]?.string,
      let steps = value["steps"]?.array, let checks = value["checks"]?.array
    else { return nil }
    let inputs = value["inputs"]?.array?.compactMap(\.string) ?? []
    guard
      let read = try? Routine(
        name: name, when: value["when"]?.string ?? "", inputs: inputs, steps: steps, checks: checks)
    else { return nil }
    self = read
  }

  static func mark(_ file: Data) -> String {
    SHA256.hash(data: file).map { String(format: "%02x", $0) }.joined()
  }
}

/// The owner's routines: one JSON file each, theirs to read, change and delete, and whether they are on (plan 71).
nonisolated final class RoutineBook: Sendable {
  let folder: URL
  private struct State {
    var isOn: Bool
    /// Each file as Sosia last wrote it, by key.
    var marks: [String: String]
  }
  private let state: Mutex<State>
  private let saved: @Sendable (_ isOn: Bool, _ marks: [String: String]) -> Void

  static let standardFolder = URL.applicationSupportDirectory.appending(
    path: "Sosia/Routines", directoryHint: .isDirectory)

  init(
    isOn: Bool = false, marks: [String: String] = [:], folder: URL = RoutineBook.standardFolder,
    saved: @escaping @Sendable (Bool, [String: String]) -> Void = { _, _ in }
  ) {
    self.folder = folder
    self.saved = saved
    state = Mutex(State(isOn: isOn, marks: marks))
  }

  var isOn: Bool { state.withLock { $0.isOn } }

  func set(_ on: Bool) { change { $0.isOn = on } }

  private func change(_ work: (inout State) -> Void) {
    let now = state.withLock { state in
      work(&state)
      return state
    }
    saved(now.isOn, now.marks)
  }

  private func url(_ key: String) -> URL { folder.appending(path: key + ".json") }

  /// All of them, on or off, by name.
  var written: [Routine] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    return names.filter { $0.hasSuffix(".json") }.compactMap { read(String($0.dropLast(5))) }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  private func read(_ key: String) -> Routine? {
    // Its name must be its file's, or two files could answer to one name.
    guard let data = FileManager.default.contents(atPath: url(key).path), var routine = Routine(file: data),
      routine.id == key
    else { return nil }
    routine.isAsKept = state.withLock { $0.marks[key] } == Routine.mark(data)
    return routine
  }

  /// There is a file in its place that can't be read as a routine: the owner's own slip, perhaps. Never written over.
  func isUnreadable(_ routine: Routine) -> Bool {
    FileManager.default.fileExists(atPath: url(routine.id).path) && read(routine.id) == nil
  }

  /// The one with this name; nothing while off.
  func named(_ name: String) -> Routine? { isOn ? read(Routine.key(name)) : nil }

  /// The owner pressed Return for it, so routines are on from now.
  func keep(_ routine: Routine) throws {
    let data = try routine.file
    guard !isUnreadable(routine) else { throw CocoaError(.fileReadCorruptFile) }
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try data.write(to: url(routine.id), options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url(routine.id).path)
    change { ($0.isOn, $0.marks[routine.id]) = (true, Routine.mark(data)) }
  }

  func delete(_ routine: Routine) throws {
    do { try FileManager.default.removeItem(at: url(routine.id)) } catch let error as CocoaError
      where error.code == .fileNoSuchFile
    {}
    change { $0.marks[routine.id] = nil }
  }

  /// The most named in a turn's note.
  static let noteLimit = 30

  /// The turn note's line: the model picks one from it. Nil with none, or off.
  var note: String? {
    guard isOn else { return nil }
    let all = written
    guard !all.isEmpty else { return nil }
    let lines = all.prefix(Self.noteLimit).map { routine in
      let inputs = routine.inputs.isEmpty ? "" : " (needs \(routine.inputs.joined(separator: ", ")))"
      // One changed outside Sosia may say anything: only its name is given.
      return routine.isAsKept
        ? "\(routine.name)\(inputs): \(routine.when)" : "\(Routine.key(routine.name)) (its file was changed)"
    }
    return "The user's routines, for the routine tool: " + lines.joined(separator: " | ")
  }
}
