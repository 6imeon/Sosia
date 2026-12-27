import Foundation

/// One streamed Chat Completions reply (plan 51). Words are said as they come. The message goes back as it was sent,
/// with every field Sosia doesn't know: some providers refuse a tool call without the sign they put on it.
struct ChatReader: APIReader {
  var acted: Bool { spoke || !calls.isEmpty }
  private(set) var spoke = false
  private(set) var usage = APIUsage()
  /// Nothing says a call is over but the next one. One with no id gets it at the end.
  var wholeCalls: Int { calls.allSatisfy { !$0.id.isEmpty } ? max(0, calls.count - 1) : 0 }
  /// The reply gave its reason for ending.
  private(set) var finished = false

  private var reason: String?
  private var refused = false
  private var text = ""
  /// The message's other fields, joined as they came.
  private var others: [String: JSONValue] = [:]
  private var calls: [Call] = []
  private var spaceNeeded: Bool
  private var thinking = Thinking()

  private struct Call {
    /// Its place in the reply, where the provider says.
    var index: Int?
    var id = ""
    var name = ""
    var arguments = ""
    var others: [String: JSONValue] = [:]
    var functionOthers: [String: JSONValue] = [:]
  }

  init(wordsNeedSpace: Bool = false) { spaceNeeded = wordsNeedSpace }

  mutating func read(_ event: ServerSentEvent) throws(APIErrorType) -> [String] {
    // Not JSON. Some servers give no other sign of the end.
    if event.data == "[DONE]" {
      finished = true
      return speak(thinking.end())
    }
    guard let data = JSONValue.parse(event.data) else { return [] }
    if let error = data["error"], error != .null { throw ChatErrors.read(data) ?? APIErrorType(type: "error") }
    readUsage(data["usage"])
    guard let choice = data["choices"]?.array?.first else { return [] }
    var said: [String] = []
    for (field, value) in choice["delta"]?.object ?? [:] where value != .null {
      switch field {
      case "role": break
      case "content": said += say(Self.words(value))
      case "tool_calls": for call in value.array ?? [] { read(call: call) }
      case "refusal": if value.string?.isEmpty == false { refused = true }
      default: Self.join(value, to: &others[field])
      }
    }
    if let reason = choice["finish_reason"]?.string {
      self.reason = reason
      finished = true
      if reason == "content_filter" { refused = true }
      said += speak(thinking.end())
    }
    return said
  }

  /// Plain words, or a list of parts where some are the model's thinking.
  private static func words(_ content: JSONValue) -> String {
    content.string ?? (content.array ?? []).filter { $0["type"] == "text" }.compactMap { $0["text"]?.string }.joined()
  }

  /// Streamed pieces: words run on, lists grow, and anything else is the latest.
  private static func join(_ value: JSONValue, to field: inout JSONValue?) {
    switch (field, value) {
    case (.string(let old), .string(let more)): field = .string(old + more)
    case (.array(let old), .array(let more)): field = .array(more.reduce(into: old) { join($1, onto: &$0) })
    default: field = value
    }
  }

  /// A list's piece with the same place and kind as the last one carries it on.
  private static func join(_ piece: JSONValue, onto list: inout [JSONValue]) {
    guard let place = piece["index"], let last = list.last, last["index"] == place, last["type"] == piece["type"],
      var joined = last.object
    else { return list.append(piece) }
    for (field, value) in piece.object ?? [:] where value != .null {
      if ["text", "summary", "data"].contains(field), let old = joined[field]?.string, let more = value.string {
        joined[field] = .string(old + more)
      } else {
        joined[field] = value
      }
    }
    list[list.count - 1] = .object(joined)
  }

  private mutating func read(call: JSONValue) {
    let index = call["index"]?.whole
    let id = call["id"]?.string ?? ""
    // A new call has a new id, or a place not seen before. Some send whole calls with neither: a name starts one.
    let isNamed = call["function"]?["name"]?.string?.isEmpty == false
    let place =
      calls.lastIndex { known in
        if !id.isEmpty, !known.id.isEmpty { return known.id == id }
        if let index {
          // Some give every call the same place and no id: a name after a whole call starts another.
          let isWhole = !known.name.isEmpty && JSONValue.parse(known.arguments)?.object != nil
          return known.index == index && !(isNamed && id.isEmpty && isWhole)
        }
        return !isNamed
      }
      ?? {
        calls.append(Call(index: index))
        return calls.count - 1
      }()
    if !id.isEmpty { calls[place].id = id }
    for (field, value) in call.object ?? [:]
    where value != .null && !["index", "id", "type", "function"].contains(field) {
      calls[place].others[field] = value
    }
    for (field, value) in call["function"]?.object ?? [:] where value != .null {
      switch field {
      case "name": if let name = value.string, !name.isEmpty { calls[place].name = name }
      case "arguments": calls[place].arguments += value.string ?? value.line
      default: calls[place].functionOthers[field] = value
      }
    }
  }

  private mutating func say(_ more: String) -> [String] {
    text += more
    return speak(thinking.add(more))
  }

  private mutating func speak(_ more: String) -> [String] {
    // Blank lines before the first word, as after thinking, say nothing.
    let words = spoke ? more : String(more.drop(while: \.isWhitespace))
    guard !words.isEmpty else { return [] }
    let joined = !spoke && spaceNeeded ? " " + words : words
    spoke = true
    return [joined]
  }

  private mutating func readUsage(_ counts: JSONValue?) {
    guard let counts, counts != .null else { return }
    func count(_ value: JSONValue?) -> Int { value?.whole ?? 0 }
    usage.cacheRead = count(counts["prompt_tokens_details"]?["cached_tokens"])
    // The prompt's count has the cached ones in it.
    usage.input = max(0, count(counts["prompt_tokens"]) - usage.cacheRead)
    usage.output = count(counts["completion_tokens"])
  }

  func reply() -> APIReply {
    var uses: [ToolUse] = []
    var invalid: Set<String> = []
    var sent: [JSONValue] = []
    for (place, call) in calls.enumerated() where !call.name.isEmpty {
      // Some local programs give no id, and the answer needs one.
      let id = call.id.isEmpty ? "call_\(place)_\(UUID().uuidString.prefix(8))" : call.id
      let input = call.arguments.isEmpty ? [:] : JSONValue.parse(call.arguments)
      let isValid = input?.object != nil
      if !isValid { invalid.insert(id) }
      uses.append(ToolUse(id: id, name: call.name, input: isValid ? input ?? [:] : [:]))
      var function = call.functionOthers
      function["name"] = .string(call.name)
      // Broken JSON would be refused when it goes back.
      function["arguments"] = .string(isValid && !call.arguments.isEmpty ? call.arguments : "{}")
      var object = call.others
      object["id"] = .string(id)
      object["type"] = "function"
      object["function"] = .object(function)
      sent.append(.object(object))
    }
    var message = others
    message["role"] = "assistant"
    message["content"] = .string(text)
    if !sent.isEmpty { message["tool_calls"] = .array(sent) }
    let cutOff = reason == "length"
    let stop: APIReply.Stop =
      if refused { .refused } else if cutOff { spoke ? .finished : .cutShort } else {
        uses.isEmpty ? .finished : .calls
      }
    return APIReply(
      content: text.isEmpty && sent.isEmpty ? [] : [.object(message)], calls: uses, invalid: invalid, stop: stop)
  }

  /// Takes out the thinking some local models write among their words: "<think>…</think>". Never said aloud.
  struct Thinking {
    private static let open = "<think>"
    private static let close = "</think>"
    private var inside = false
    private var held = ""

    /// The words that can be said now. What could be the start of a mark is held back.
    mutating func add(_ more: String) -> String {
      held += more
      var out = ""
      while true {
        // A closing mark with no opening one is only taken out: some templates open the thinking themselves.
        let marks = inside ? [Self.close] : [Self.open, Self.close]
        if let found = marks.compactMap({ held.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) {
          if !inside { out += held[..<found.lowerBound] }
          inside = !inside && held[found] == Self.open
          held = String(held[found.upperBound...])
          continue
        }
        let kept = marks.flatMap { mark in (1..<mark.count).filter { held.hasSuffix(mark.prefix($0)) } }.max() ?? 0
        if !inside { out += held.dropLast(kept) }
        held = String(held.suffix(kept))
        return out
      }
    }

    /// The reply ended: what was held back was only words.
    mutating func end() -> String {
      defer { held = "" }
      return inside ? "" : held
    }
  }
}
