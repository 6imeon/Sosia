import AXKit
import Brain
import Eyes
import Foundation
import Hands
import Safety

/// One step of the `do` tool (plan 67): what to do, and the control to do it to, named by its words because the
/// model hasn't seen it yet.
nonisolated struct ListedStep: Sendable, Equatable {
  enum Verb: String, CaseIterable, Sendable {
    case press, type, set, select, key, menu, open, wait
    case doubleClick = "double_click"

    var needsControl: Bool { [.press, .set, .select, .doubleClick, .wait].contains(self) }
    /// Acts on whatever has the focus when no control is named.
    var usesFocus: Bool { self == .key || self == .type }
  }

  var verb: Verb
  /// The control's words: its label, or a text's own words.
  var on: String?
  /// Its role as a snapshot names it, such as button.
  var role: String?
  /// Words near it, to tell it from others with the same name: the row it is in.
  var near: String?
  var text: String?
  var keys: String?
  var path: [String]?
  var app: String?
  /// What must be on the screen once the step is done.
  var then: String?
  /// The checklist item this step finishes.
  var tick: Int?
  /// A task's text: the owner's words that back it (plan 40).
  var ownerWords: String?

  static let limit = 12
  static let names: Set<String> = [
    "do", "on", "role", "near", "text", "keys", "path", "app", "then", "tick", "owner_words",
  ]

  init(_ args: ToolArgs) throws(ToolArgs.Bad) {
    guard let verb = try args.choice("do", of: Verb.self) else { throw ToolArgs.Bad(words: "bad_args: do is required") }
    self.verb = verb
    on = try Self.words(args, "on")
    role = try Self.words(args, "role")
    near = try Self.words(args, "near")
    text = try args.string("text")
    keys = try args.string("keys")
    path = try args.strings("path")
    app = try args.string("app")
    then = try Self.words(args, "then")
    tick = try args.has("tick") ? args.int("tick", in: 1...TaskPlan.itemLimit, default: 1) : nil
    ownerWords = try args.string("owner_words")
    let missing: String? =
      switch verb {
      case _ where verb.needsControl && on == nil: "on"
      case .type, .set: text == nil ? "text" : nil
      case .key: keys == nil ? "keys" : nil
      case .menu: path?.isEmpty == false ? nil : "path"
      case .open: app == nil ? "app" : nil
      default: nil
      }
    if let missing { throw ToolArgs.Bad(words: "bad_args: \(verb.rawValue) needs \(missing)") }
    // What the step's own call would refuse is refused now, before anything in the list is done.
    if let keys, verb == .key, (try? KeyChord.parse(keys)) == nil {
      throw ToolArgs.Bad(words: "bad_args: \(keys) isn't a key Sosia knows", logged: "bad_args: keys")
    }
    if verb == .type, text?.contains("\t") == true {
      throw ToolArgs.Bad(words: "bad_args: type can't send Tab; use key tab, then type into the next field")
    }
  }

  private static func words(_ args: ToolArgs, _ key: String) throws(ToolArgs.Bad) -> String? {
    guard let text = try args.string(key)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
      return nil
    }
    return text
  }

  /// The step in a few words, for the model.
  var summary: String {
    let what = on.map { "“\($0)”" }
    return [verb.rawValue.replacing("_", with: " "), what ?? keys ?? path?.joined(separator: " > ") ?? app]
      .compactMap { $0 }.joined(separator: " ")
  }

  /// The ordinary tool call this is, once its control is found: it then goes the way every step goes. Nil for a wait.
  func call(_ id: ElementID?, because: String) -> (tool: String, arguments: JSONValue)? {
    var arguments: [String: JSONValue] = ["because": .string(because)]
    // Only what writes text takes them.
    if let ownerWords, [.type, .set].contains(verb) { arguments["owner_words"] = .string(ownerWords) }
    let element = id.map { JSONValue.string($0.description) }
    switch verb {
    case .wait: return nil
    case .press, .select, .set:
      arguments["id"] = element
      arguments["action"] = .string(verb == .set ? "set_value" : verb.rawValue)
      if verb == .set { arguments["value"] = text.map { .string($0) } }
      return ("ui_act", .object(arguments))
    case .menu:
      arguments["action"] = "menu"
      arguments["path"] = path.map { .array($0.map { .string($0) }) }
      return ("ui_act", .object(arguments))
    case .doubleClick:
      arguments["id"] = element
      arguments["count"] = 2
      return ("click", .object(arguments))
    case .type:
      arguments["into"] = element
      arguments["text"] = text.map { .string($0) }
      return ("type", .object(arguments))
    case .key:
      arguments["keys"] = keys.map { .string($0) }
      return ("key", .object(arguments))
    case .open:
      arguments["app"] = app.map { .string($0) }
      return ("open", .object(arguments))
    }
  }
}

/// Finds a control in a snapshot by its words (plan 67). Pure. Only an exact, single match counts: a near miss could
/// press the wrong thing.
nonisolated struct ControlFinder {
  enum Found: Equatable {
    case one(UINode)
    case none
    case many(Int)
    /// So many have the label, and none of them is by the words it should be near.
    case notNear(Int)
    case disabled
    /// A dialog is over the window, and the control is behind it.
    case behindDialog
  }

  let nodes: [UINode]
  /// Each node's container, by place in the list; nil at the top.
  private let parents: [Int?]

  init(_ snapshot: UISnapshot) {
    nodes = snapshot.nodes
    var open: [Int] = []
    parents = snapshot.nodes.enumerated().map { index, node in
      while let last = open.last, snapshot.nodes[last].depth >= node.depth { open.removeLast() }
      defer { open.append(index) }
      return open.last
    }
  }

  /// Labels as people and models write them: capitals, dots at the end and curly quotes don't matter.
  static func plain(_ text: String) -> String {
    var text = text.lowercased().replacing("’", with: "'").replacing("“", with: "\"").replacing("”", with: "\"")
    text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    while let last = text.last, "….:".contains(last) { text.removeLast() }
    return text.trimmingCharacters(in: .whitespaces)
  }

  private static func matches(_ node: UINode, _ words: String) -> Bool {
    if node.label.map(plain) == words { return true }
    // A text's words are its value; a field's are what is typed in it, and a file's name in Finder is one.
    return ["AXStaticText", "AXTextField", "AXCell", "AXRow"].contains(node.axRole) && node.value.map(plain) == words
  }

  private static func plays(_ node: UINode, _ role: String) -> Bool {
    let shown = SnapshotFormatter.role(node.axRole, subrole: node.axSubrole)
    return shown == role || shown.split(separator: "/").contains { $0 == role }
  }

  /// The labels and texts that say `words`, as whole words: "Invoice 1" isn't said by "Invoice 10".
  func saying(_ words: String) -> [String] { nodes.flatMap { Self.said(words, by: $0) } }

  /// What says some words, to tell whether a step brought them.
  struct Signs {
    var all: [String] = []
    /// Not greyed out. A button such as Undo is often there from the start, and comes to life when there is something to undo.
    var live: [String] = []

    func isMore(than before: Signs) -> Bool {
      all.count > before.all.count || live.count > before.live.count || all.contains { !before.all.contains($0) }
        || live.contains { !before.live.contains($0) }
    }
  }

  func signs(of words: String) -> Signs {
    Signs(
      all: saying(words),
      live: nodes.filter { !$0.flags.contains(.disabled) }.flatMap { Self.said(words, by: $0) })
  }

  private static func said(_ words: String, by node: UINode) -> [String] {
    let words = plain(words).split { !$0.isLetter && !$0.isNumber }
    guard !words.isEmpty else { return [] }
    return [node.label, node.value].compactMap { $0.map(plain) }.filter {
      let text = $0.split { !$0.isLetter && !$0.isNumber }
      return text.count >= words.count && text.contains(words)
    }
  }

  func find(_ step: ListedStep) -> Found {
    guard let on = step.on.map(Self.plain) else { return .none }
    var found = nodes.indices.filter { index in
      Self.matches(nodes[index], on) && (step.role.map { Self.plays(nodes[index], $0.lowercased()) } ?? true)
    }
    // What can be acted on comes before a plain text with the same words, unless only the text is there.
    let controls = found.filter { Pruning.actionable.contains(nodes[$0].axRole) }
    if !controls.isEmpty { found = controls }
    // One inside another is one control: the outer, such as a row and the cell in it.
    found = found.filter { index in !ancestors(of: index).contains { found.contains($0) } }
    if let near = step.near {
      let named = found.count
      found = nearest(found, to: near)
      if found.isEmpty, named > 0 { return .notNear(named) }
    }
    guard let index = found.first else { return .none }
    guard found.count == 1 else { return .many(found.count) }
    if let dialog = nodes.indices.last(where: { isDialog(nodes[$0]) }), index != dialog,
      !ancestors(of: index).contains(dialog)
    {
      return .behindDialog
    }
    return nodes[index].flags.contains(.disabled) && step.verb != .wait ? .disabled : .one(nodes[index])
  }

  /// A sheet or dialog inside the window. The window itself may be a dialog: everything is inside that one.
  private func isDialog(_ node: UINode) -> Bool {
    node.axRole == "AXSheet" || node.axSubrole == "AXDialog" || node.axSubrole == "AXSystemDialog"
  }

  private func ancestors(of index: Int) -> [Int] {
    var found: [Int] = []
    var next = parents[index]
    while let index = next {
      found.append(index)
      next = parents[index]
    }
    return found
  }

  /// Containers of many things: being in the same one says nothing.
  private static let collections: Set<String> = [
    "AXTable", "AXOutline", "AXList", "AXBrowser", "AXWindow", "AXScrollArea", "AXWebArea",
  ]

  /// How deep the smallest container of both is, each given from itself upwards; -1 when it says nothing about them:
  /// a list, or a group in which each has a row of its own.
  private func depthShared(_ one: [Int], _ other: [Int]) -> Int {
    guard let place = one.firstIndex(where: other.contains), let otherPlace = other.firstIndex(of: one[place]) else {
      return -1
    }
    let container = nodes[one[place]]
    if Self.collections.contains(container.axRole) { return -1 }
    if container.axRole != "AXRow", place > 1, otherPlace > 1 {
      let (mine, its) = (nodes[one[place - 1]].axRole, nodes[other[otherPlace - 1]].axRole)
      if mine == its, mine != "AXCell" { return -1 }
    }
    return container.depth
  }

  /// Those sharing the smallest container with `words`. None when that is only the window, a list or a page: the
  /// row with the words may have lost its own control, and another row's isn't it.
  private func nearest(_ found: [Int], to words: String) -> [Int] {
    let said = nodes.indices.filter { !Self.said(words, by: nodes[$0]).isEmpty }
    let above = said.map { [$0] + ancestors(of: $0) }
    let shared = found.map { index in above.map { depthShared([index] + ancestors(of: index), $0) }.max() ?? -1 }
    guard let deepest = shared.max(), deepest >= 0 else { return [] }
    return zip(found, shared).filter { $0.1 == deepest }.map(\.0)
  }
}

/// Does a list of steps one after another and stops at the first that doesn't go as said (plan 67). It holds no
/// powers of its own: `act` is the same way in that every single step takes, with the rules, the question and the log.
nonisolated struct StepRunner {
  struct Hooks {
    /// The front window now. Its text joins what the rules check, so there is a look before every step.
    var look: () async throws -> UISnapshot
    /// Waits until the last step's app is still.
    var settle: () async -> Void
    var act: (_ tool: String, _ arguments: JSONValue) async -> ToolResult
    /// The turn still stands: not stopped, not talked over.
    var goesOn: () async -> Bool
    var tick: (Int) async -> Void
    var sleep: (Duration) async -> Void = { try? await Task.sleep(for: $0) }
  }

  enum End: Equatable {
    case done
    /// Stopped at a step (from 0) that wasn't done. `answer`: what the step's own call said, if it was tried.
    case stopped(at: Int, why: String, answer: ToolResult?)
    /// The step was done, but what it should lead to didn't come.
    /// `already`: the words were on the screen before it too, so they show nothing.
    case unexpected(after: Int, missing: String, already: Bool)
    /// Stop, a takeover or a new turn.
    case halted(at: Int)

    /// How many of `count` steps went through.
    func doneCount(of count: Int) -> Int {
      switch self {
      case .done: count
      case .stopped(let at, _, _), .halted(let at): at
      case .unexpected(let after, _, _): after + 1
      }
    }
  }

  /// How long a control may take to appear, and how long for a step that is there to wait.
  static let patience: Duration = .seconds(3)
  static let longPatience: Duration = .seconds(10)
  static let pause: Duration = .milliseconds(150)

  // Why a control wasn't found. A presentation tells by these what another step could put right.
  static let notCalled = "nothing here is called"
  static let several = "things here are called"
  static let notNear = "here is in the same row or group as"
  static let greyedOut = "is greyed out"

  let hooks: Hooks

  func run(_ steps: [ListedStep], because: String) async -> End {
    // The app the list works in: only `open` changes it. Another app that comes to the front ends the list, so
    // nothing is typed or pressed there.
    var place: AppInfo?
    for (index, step) in steps.enumerated() {
      guard await hooks.goesOn() else { return .halted(at: index) }
      if index > 0 { await hooks.settle() }
      var id: ElementID?
      var shown: UISnapshot?
      if step.verb == .open {
        shown = try? await hooks.look()
      } else {
        switch await find(step, in: place) {
        case .success(let found): (id, shown) = (found.node?.id, found.snapshot)
        case .failure(let miss):
          guard await hooks.goesOn() else { return .halted(at: index) }
          return .stopped(at: index, why: miss.why, answer: nil)
        }
        place = shown?.app
      }
      let before = step.then.flatMap { then in shown.map { ControlFinder($0).signs(of: then) } }
      if let call = step.call(id, because: because) {
        guard await hooks.goesOn() else { return .halted(at: index) }
        let answer = await hooks.act(call.tool, call.arguments)
        guard !answer.endsBatch else { return .stopped(at: index, why: "it didn't go through", answer: answer) }
      }
      if step.verb == .open, index + 1 < steps.count || step.then != nil {
        place = await arrival(of: step.app ?? "")
        guard place != nil else {
          guard await hooks.goesOn() else { return .halted(at: index + 1) }
          return .stopped(at: index, why: "\(step.app ?? "it") hasn't come to the front", answer: nil)
        }
      }
      if let then = step.then {
        switch await appears(then, besides: before ?? .init()) {
        case .came: break
        case .missing: return .unexpected(after: index, missing: then, already: false)
        case .wasThere: return .unexpected(after: index, missing: then, already: true)
        }
      }
      if let tick = step.tick { await hooks.tick(tick) }
    }
    return .done
  }

  private struct Miss: Error { let why: String }

  /// The window a step acts in, with its control if it names one, once both are there.
  private func find(
    _ step: ListedStep, in place: AppInfo?
  ) async -> Result<(node: UINode?, snapshot: UISnapshot), Miss> {
    let end = step.verb == .wait ? Self.longPatience : Self.patience
    var waited = Duration.zero
    var why = "the window couldn't be read"
    while true {
      if let snapshot = try? await hooks.look() {
        if let place, snapshot.app.pid != place.pid {
          why = "\(snapshot.app.name) came to the front in place of \(place.name)"
        } else if step.on == nil {
          return .success((nil, snapshot))
        } else {
          switch ControlFinder(snapshot).find(step) {
          case .one(let node): return .success((node, snapshot))
          case .none:
            why = "\(Self.notCalled) “\(step.on ?? "")”" + (step.role.map { " with the role \($0)" } ?? "")
            if snapshot.cut || snapshot.partial { why += " in the part of the window that could be read" }
          case .many(let count):
            why = "\(count) \(Self.several) “\(step.on ?? "")”; say which with role or near"
          case .notNear: why = "no “\(step.on ?? "")” \(Self.notNear) “\(step.near ?? "")”"
          case .disabled: why = "“\(step.on ?? "")” \(Self.greyedOut)"
          case .behindDialog: why = "a dialog is in front of “\(step.on ?? "")”"
          }
        }
      }
      guard waited < end, await hooks.goesOn() else { return .failure(Miss(why: why)) }
      await hooks.sleep(Self.pause)
      waited += Self.pause
    }
  }

  /// The app an `open` brought to the front, once it is there. Nil if it doesn't come: some other app in front isn't it.
  private func arrival(of name: String) async -> AppInfo? {
    let name = ControlFinder.plain(name)
    var waited = Duration.zero
    while true {
      if let app = (try? await hooks.look())?.app {
        let shown = ControlFinder.plain(app.name)
        if shown.contains(name) || name.contains(shown) || app.bundleID?.lowercased() == name { return app }
      }
      guard waited < Self.longPatience, await hooks.goesOn() else { return nil }
      await hooks.sleep(Self.pause)
      waited += Self.pause
    }
  }

  private enum Appearance { case came, missing, wasThere }

  /// Waits for something that says `words` and wasn't there before the step.
  private func appears(_ words: String, besides before: ControlFinder.Signs) async -> Appearance {
    await hooks.settle()
    var waited = Duration.zero
    var now = ControlFinder.Signs()
    while true {
      if let snapshot = try? await hooks.look() {
        now = ControlFinder(snapshot).signs(of: words)
        if now.isMore(than: before) { return .came }
      }
      guard waited < Self.patience, await hooks.goesOn() else { return now.all.isEmpty ? .missing : .wasThere }
      await hooks.sleep(Self.pause)
      waited += Self.pause
    }
  }

  /// What the model is told: how far it got, and why no further.
  /// `isQuiet`: no word of the steps' own, only how many.
  static func words(_ end: End, _ steps: [ListedStep], isQuiet: Bool = false) -> String {
    func done(_ count: Int) -> String {
      switch count {
      case 0: "None of the steps is done."
      case 1: "Step 1 is done; the rest are not."
      default: "Steps 1 to \(count) are done; the rest are not."
      }
    }
    if isQuiet, end != .done {
      let count = end.doneCount(of: steps.count)
      return "stopped after \(count) of \(steps.count) steps"
    }
    switch end {
    case .done: return steps.count == 1 ? "did it" : "did all \(steps.count) steps"
    case .stopped(let at, let why, _):
      return "stopped at step \(at + 1) of \(steps.count) (\(steps[at].summary)): \(why). \(done(at))"
    case .unexpected(let after, let missing, let already):
      return "stopped after step \(after + 1) of \(steps.count) (\(steps[after].summary)): “\(missing)” "
        + (already ? "was there before it too, so it doesn't show that the step worked. " : "didn't appear. ")
        + (after + 1 == steps.count ? "Every step was done." : done(after + 1))
    case .halted(let at): return "stopped before step \(at + 1) of \(steps.count). \(done(at))"
    }
  }
}
