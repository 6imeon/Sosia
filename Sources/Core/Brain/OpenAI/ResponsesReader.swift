import Foundation

/// One streamed reply of the Responses API (docs/research/openai-and-any-model.md §6.2). Words are said as they come.
/// Everything else is read from the finished items, which go back into the conversation as they are.
struct ResponsesReader: APIReader {
  private(set) var finished = false
  private(set) var acted = false
  private(set) var spoke = false
  private(set) var usage = APIUsage()
  var wholeCalls: Int { items.values.count { $0["type"] == "function_call" } }

  /// Finished items by their place in the reply.
  private var items: [Int: JSONValue] = [:]
  private var refused = false
  private var cutOff = false
  /// The message the last words were from.
  private var message: String?
  private var spaceNeeded: Bool

  /// `wordsNeedSpace`: the turn's last words didn't end in a space, so these need one before them.
  init(wordsNeedSpace: Bool = false) { spaceNeeded = wordsNeedSpace }

  mutating func read(_ event: ServerSentEvent) throws(APIErrorType) -> [String] {
    guard let data = JSONValue.parse(event.data) else { return [] }
    switch data["type"]?.string ?? event.name {
    case "response.output_item.added":
      let kind = data["item"]?["type"]?.string
      if kind == "message" || kind == "function_call" { acted = true }
    case "response.output_text.delta":
      acted = true
      return say(data["delta"]?.string ?? "", message: data["item_id"]?.string)
    case "response.refusal.delta":
      refused = true
    case "response.output_item.done":
      guard let item = data["item"] else { return [] }
      items[data["output_index"]?.number.map { Int($0) } ?? items.count] = item
      if item["content"]?.array?.contains(where: { $0["type"] == "refusal" }) == true { refused = true }
    case "response.completed":
      end(data["response"])
    case "response.incomplete":
      if data["response"]?["incomplete_details"]?["reason"] == "content_filter" { refused = true }
      cutOff = true
      end(data["response"])
    case "response.failed":
      throw Self.error(data["response"]?["error"])
    case "error":
      // Its fields are at the top, or in an `error` of their own.
      throw Self.error(data["error"] ?? data)
    default:
      // The list of events grows; the rest say nothing Sosia needs.
      break
    }
    return []
  }

  private static func error(_ error: JSONValue?) -> APIErrorType {
    APIErrorType(type: error?["type"]?.string ?? "error", code: error?["code"]?.string, param: error?["param"]?.string)
  }

  private mutating func end(_ response: JSONValue?) {
    finished = true
    // Words can have been said from a message that never finished: kept, so the model knows it said them.
    for (index, item) in (response?["output"]?.array ?? []).enumerated()
    where items[index] == nil && item["type"] == "message" {
      items[index] = item
    }
    let counts = response?["usage"]
    func count(_ value: JSONValue?) -> Int { value?.number.map { Int($0) } ?? 0 }
    usage.cacheRead = count(counts?["input_tokens_details"]?["cached_tokens"])
    usage.cacheWrite = count(counts?["input_tokens_details"]?["cache_write_tokens"])
    // OpenAI's count has the cached ones in it.
    usage.input = max(0, count(counts?["input_tokens"]) - usage.cacheRead - usage.cacheWrite)
    usage.output = count(counts?["output_tokens"])
  }

  /// A new message's first words are joined to the ones before with a space, so two don't run together.
  private mutating func say(_ text: String, message: String?) -> [String] {
    guard let first = text.first else { return [] }
    let joins = !spoke || self.message != message
    let words = joins && spaceNeeded && !first.isWhitespace ? " " + text : text
    self.message = message
    spoke = true
    spaceNeeded = !(text.last?.isWhitespace ?? true)
    return [words]
  }

  func reply() -> APIReply {
    var content = items.sorted { $0.key < $1.key }.map(\.value)
    // Thinking with nothing after it is refused when it is sent back.
    while content.last?["type"] == "reasoning" { content.removeLast() }
    var calls: [ToolUse] = []
    var invalid: Set<String> = []
    for item in content where item["type"] == "function_call" {
      guard let id = item["call_id"]?.string, let name = item["name"]?.string else { continue }
      let text = item["arguments"]?.string ?? ""
      let input = text.isEmpty ? [:] : JSONValue.parse(text)
      if input?.object == nil { invalid.insert(id) }
      calls.append(ToolUse(id: id, name: name, input: input?.object == nil ? [:] : input ?? [:]))
    }
    let stop: APIReply.Stop =
      if refused { .refused } else if cutOff { spoke ? .finished : .cutShort } else {
        calls.isEmpty ? .finished : .calls
      }
    return APIReply(content: content, calls: calls, invalid: invalid, stop: stop)
  }
}
