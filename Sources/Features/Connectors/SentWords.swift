import Brain
import Foundation
import Hands
import Safety

/// What is about to be sent to a service, as somebody would say it: "Add to a page", "Page: Shopping". All that is sent is
/// said; only what the question's own words say already isn't said twice.
nonisolated enum SentWords {
  /// The question's words, and what is left to show. A tool of a service Sosia doesn't know keeps its own name.
  static func title(_ tool: String, service: String?, sending sent: JSONValue) -> (words: String, rest: JSONValue) {
    guard let service else { return ("Use “\(tool)”", sent) }
    var rest = sent.object ?? [:]
    if tool == "notion-update-page", let command = rest["command"]?.string, let words = notionCommands[command] {
      rest["command"] = nil
      return (words, .object(rest))
    }
    var words = tool.split { $0 == "-" || $0 == "_" }.map { $0.lowercased() }
    if words.first == service, words.count > 1 { words.removeFirst() }
    // "issue_write" with "create".
    if words.count > 1, words.last == "write", let method = rest["method"]?.string,
      method.wholeMatch(of: /[a-z]+/) != nil
    {
      rest["method"] = nil
      words = [method] + words.dropLast()
    }
    if words.count > 1, let verb = words.first, verbs.contains(verb), let last = words.last {
      let isMany = last.hasSuffix("s") && !last.hasSuffix("ss")
      let counts = rest.values.compactMap { $0.array?.count }
      if !isMany {
        words.insert("aeiou".contains(words[1].prefix(1)) ? "an" : "a", at: 1)
      } else if counts.count == 1, let count = counts.first, count > 0 {
        if count == 1 { words[words.count - 1] = one(of: last) }
        words.insert(count > 1 ? "\(count)" : "aeiou".contains(words[1].prefix(1)) ? "an" : "a", at: 1)
      }
    }
    return (capitalised(words.joined(separator: " ")), .object(rest))
  }

  private static let notionCommands = [
    "insert_content": "Add to a page", "insert_content_after": "Add to a page",
    "update_content": "Change words on a page", "replace_content_range": "Change words on a page",
    "replace_content": "Replace all of a page", "update_properties": "Change a page’s details",
  ]
  private static let verbs: Set = [
    "add", "create", "update", "delete", "complete", "uncomplete", "reschedule", "edit", "move", "save", "duplicate",
    "rename", "restore", "merge", "remove", "share", "generate",
  ]

  /// "tasks" is "task", "queries" is "query".
  private static func one(of many: String) -> String {
    many.hasSuffix("ies") ? many.dropLast(3) + "y" : String(many.dropLast())
  }

  // MARK: What is sent

  /// A line for each thing sent. `names`: what the service itself calls the things with these ids.
  static func facts(_ sent: JSONValue, names: [String: String] = [:]) -> [AskedFact] {
    guard let object = sent.object else {
      return sent == .null ? [] : [AskedFact("Sent", said(sent, isID: false, names))]
    }
    return rows(object, under: nil, names)
  }

  private static func rows(_ object: [String: JSONValue], under: String?, _ names: [String: String]) -> [AskedFact] {
    object.sorted { (rank($0.key), $0.key) < (rank($1.key), $1.key) }.flatMap { key, one -> [AskedFact] in
      // It only names the one beside it, which is shown.
      if key == "type", let other = one.string, object[other] != nil { return [] }
      let own = label(key)
      let name = under.map { $0 == "In" ? $0 : "\($0), \(own.lowercased())" } ?? own
      if key == "position", let place = place(one) { return [AskedFact("Where", place)] }
      if let inner = one.object, !inner.isEmpty {
        return rows(inner, under: key == "parent" ? "In" : wrappers.contains(key) ? under : name, names)
      }
      guard let list = one.array, list.contains(where: { !isPlain($0) }) else {
        return [AskedFact(name, said(one, isID: isID(key), names))]
      }
      return list.enumerated().flatMap { index, item -> [AskedFact] in
        let head = list.count > 1 ? [AskedFact("\(index + 1) of \(list.count)", "")] : []
        let inner = wrappers.contains(key) ? under : name
        return head
          + (item.object.map { rows($0, under: inner, names) } ?? [AskedFact(name, said(item, isID: false, names))])
      }
    }
  }

  /// Keys that only hold others.
  private static let wrappers: Set = [
    "pages", "properties", "tasks", "projects", "sections", "comments", "content_updates", "reminders", "filters",
  ]

  /// "After “Curtains”": where on a page something goes.
  private static func place(_ position: JSONValue) -> String? {
    guard let object = position.object, let type = object["type"]?.string else { return nil }
    let anchor = object["anchor"]?.string
    guard object.count == (anchor == nil ? 1 : 2) else { return nil }
    switch (type, anchor) {
    case ("after_content", let anchor?): return "After “\(ticked(anchor))”"
    case ("before_content", let anchor?): return "Before “\(ticked(anchor))”"
    case ("start", nil): return "At the start"
    case ("end", nil): return "At the end"
    default: return nil
    }
  }

  /// What matters most comes first, and ids last.
  private static func rank(_ key: String) -> Int {
    if let first = ["title", "name", "content", "text", "body", "old_str", "new_str"].firstIndex(of: key) {
      return first
    }
    return isID(key) ? 21 : ["parent", "position"].contains(key) ? 22 : 20
  }

  /// "page_id" is "Page", "dueString" is "Due".
  static func label(_ key: String) -> String {
    if let known = labels[key] { return known }
    let spaced = key.replacing(/([a-z])([A-Z])/) { "\($0.output.1) \($0.output.2)" }
    var words = spaced.split { $0 == "_" || $0 == "-" || $0 == " " }.map { $0.lowercased() }
    if words.count > 1, let last = words.last, ["id", "ids"].contains(last) { words.removeLast() }
    return words.isEmpty ? key : capitalised(words.joined(separator: " "))
  }

  private static let labels = [
    "content": "Text", "body": "Text", "description": "Details", "old_str": "From", "new_str": "To", "id": "Which",
    "ids": "Which", "dueString": "Due", "due_string": "Due", "repo": "Repository",
    "selection_with_ellipsis": "At the words",
  ]

  private static func isID(_ key: String) -> Bool { key.contains(/(^|_)ids?$|[a-z]Ids?$/) }

  private static func isPlain(_ value: JSONValue) -> Bool { value.object?.isEmpty ?? value.array?.isEmpty ?? true }

  private static func said(_ value: JSONValue, isID: Bool, _ names: [String: String]) -> String {
    if let list = value.array, !list.isEmpty {
      let all = list.map { said($0, isID: isID, names) }
      return all.joined(separator: all.contains { $0.contains(",") || $0.contains("\n") } ? "\n" : ", ")
    }
    if let yes = value.bool { return yes ? "Yes" : "No" }
    if isID, let name = names[Self.id(value.string ?? value.line)] { return name }
    let text = value.string ?? (isPlain(value) && value.number == nil ? "" : value.line)
    return text.isEmpty ? "Nothing" : ticked(text)
  }

  /// A list's marks as they will look.
  private static func ticked(_ text: String) -> String {
    text.replacing(/(?m)^([ \t]*)[-*] (\[[ xX]?\] )?/) { match in
      let box = match.output.2.map { $0.lowercased().contains("x") ? "☑ " : "☐ " } ?? "• "
      return match.output.1 + box
    }
  }

  private static func capitalised(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

  // MARK: What things are called

  /// One way to write an id: Notion's come with dashes, without, and at the end of an address.
  static func id(_ text: String) -> String {
    let path = text.prefix { $0 != "?" && $0 != "#" }
    let bare = path.replacing("-", with: "").lowercased()
    guard bare.count >= 32, bare.suffix(32).allSatisfy(\.isHexDigit) else { return text }
    return String(bare.suffix(32))
  }

  /// The ids in what is sent.
  static func ids(_ sent: JSONValue, named key: String = "") -> [String] {
    if let object = sent.object { return object.sorted { $0.key < $1.key }.flatMap { ids($0.value, named: $0.key) } }
    if let list = sent.array { return list.flatMap { ids($0, named: key) } }
    return isID(key) ? sent.string.map { [id($0)] } ?? [] : []
  }

  /// What a service's answer calls things, by id. Only from the answer's own shape: words inside a page can't name another.
  static func names(in answer: JSONValue) -> [String: String] {
    var names: [String: String] = [:]
    func look(_ value: JSONValue, _ depth: Int) {
      guard depth < 12 else { return }
      value.array?.forEach { look($0, depth + 1) }
      guard let object = value.object else { return }
      object.values.forEach { look($0, depth + 1) }
      guard let name = name(of: object) else { return }
      if let own = object["id"] { names[id(own.string ?? own.line)] = name }
      if let address = object["url"]?.string, id(address) != address { names[id(address)] = name }
    }
    look(answer, 0)
    return names
  }

  /// What one thing in an answer is called.
  static func name(of thing: [String: JSONValue]) -> String? {
    guard let text = ["title", "name", "content"].lazy.compactMap({ thing[$0]?.string }).first else { return nil }
    let line = Notebook.oneLine(text)
    return line.isEmpty || line.count > 120 || Scripts.hasHidden(line) ? nil : line
  }
}
