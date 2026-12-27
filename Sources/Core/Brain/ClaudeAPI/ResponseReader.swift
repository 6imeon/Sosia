import Foundation

// One streamed Messages API response (docs/research/claude-api-brain.md §3). Builds each content block from its
// events, keeping every field the API sent, so the blocks go back into history exactly as they came (§5). Says
// the reply's words, and the notes between tool calls, as they arrive.

struct ResponseReader: APIReader {
  /// Stands in for unfinished work when a response stops on `max_tokens` (§3.1). Never spoken.
  static let interruptedSentinel = "This part of the response was interrupted before it finished."

  /// A finished response.
  struct Response: Sendable, Equatable {
    /// The blocks in order, as the API sent them.
    var content: [JSONValue]
    var stopReason: String?
    /// Tool-use ids whose streamed input wasn't valid JSON: they are answered with an error, not run.
    var invalidInputs: Set<String>
  }

  private struct Building: Sendable {
    var block: [String: JSONValue]
    var text = ""
    var json = ""
    var signature: String?
    /// A text block's citations from the web tools (plan 32), streamed one at a time.
    var citations: [JSONValue] = []
    /// Words held back while the block could still be the sentinel.
    var held = ""
    /// Some of this block's words were said.
    var said = false
    var stopped = false

    var type: String { block["type"]?.string ?? "" }
    var speaks: Bool { type == "text" || type == "thinking" }
  }

  private var blocks: [Int: Building] = [:]
  /// `message_stop` came: the response is whole.
  private(set) var finished = false
  var acted: Bool { blocks.values.contains { $0.type != "thinking" && $0.type != "redacted_thinking" } }
  var wholeCalls: Int { blocks.values.count { $0.type == "tool_use" && $0.stopped } }
  /// Words were said in this response.
  private(set) var spoke = false
  private var lastWordsEndInSpace: Bool

  /// `wordsNeedSpace`: earlier responses in the turn said words that didn't end in a space, so this one's first
  /// words are joined to them with one.
  init(wordsNeedSpace: Bool = false) {
    lastWordsEndInSpace = !wordsNeedSpace
  }
  private(set) var stopReason: String?
  private(set) var usage = APIUsage()

  /// Reads one event. Returns the words it adds, ready to speak. Throws the API's error for an `error` event.
  mutating func read(_ event: ServerSentEvent) throws(APIErrorType) -> [String] {
    guard let data = JSONValue.parse(event.data) else { return [] }
    switch data["type"]?.string ?? event.name {
    case "message_start":
      readUsage(data["message"]?["usage"])
    case "content_block_start":
      guard let index = Self.index(data), let block = data["content_block"]?.object else { return [] }
      var building = Building(block: block)
      if building.type == "text" {
        building.text = block["text"]?.string ?? ""
        building.citations = block["citations"]?.array ?? []
      }
      if building.type == "thinking" { building.text = block["thinking"]?.string ?? "" }
      blocks[index] = building
    case "content_block_delta":
      guard let index = Self.index(data), let delta = data["delta"] else { return [] }
      return applyDelta(delta, at: index)
    case "content_block_stop":
      guard let index = Self.index(data) else { return [] }
      return stopBlock(at: index)
    case "message_delta":
      if let reason = data["delta"]?["stop_reason"]?.string { stopReason = reason }
      readUsage(data["usage"])
    case "message_stop":
      finished = true
    case "error":
      throw APIErrorType(type: data["error"]?["type"]?.string ?? "unknown_error")
    default:
      // `ping`, and any event added later.
      break
    }
    return []
  }

  /// The response as it stands. Blocks the stream never finished are left out.
  func response() -> Response {
    var content: [JSONValue] = []
    var invalid: Set<String> = []
    for index in blocks.keys.sorted() {
      guard let building = blocks[index], building.stopped else { continue }
      var block = building.block
      switch building.type {
      case "thinking":
        block["thinking"] = .string(building.text)
        if let signature = building.signature { block["signature"] = .string(signature) }
      case "text":
        block["text"] = .string(building.text)
        // Kept, so the block goes back as it came: history is append-only.
        if !building.citations.isEmpty { block["citations"] = .array(building.citations) }
      case "tool_use", "server_tool_use":
        // A server tool's input streams as a tool call's does (plan 32); it goes back exactly as built.
        if !building.json.isEmpty {
          if let input = JSONValue.parse(building.json), input.object != nil {
            block["input"] = input
          } else {
            block["input"] = [:]
            if building.type == "tool_use", let id = block["id"]?.string { invalid.insert(id) }
          }
        } else if block["input"] == nil {
          block["input"] = [:]
        }
      default:
        break
      }
      content.append(.object(block))
    }
    return Response(content: content, stopReason: stopReason, invalidInputs: invalid)
  }

  func reply() -> APIReply {
    let response = response()
    let stop: APIReply.Stop =
      switch response.stopReason {
      case "refusal": .refused
      case "tool_use": .calls
      case "pause_turn": .paused
      case "max_tokens" where !spoke: .cutShort
      // `end_turn`, `max_tokens` after some words, `stop_sequence` and anything new.
      default: .finished
      }
    return APIReply(
      content: response.content, calls: Self.calls(in: History.echoed(response.content)),
      invalid: response.invalidInputs, stop: stop)
  }

  private static func calls(in content: [JSONValue]) -> [ToolUse] {
    content.compactMap { block in
      guard block["type"]?.string == "tool_use", let id = block["id"]?.string, let name = block["name"]?.string
      else { return nil }
      return ToolUse(id: id, name: name, input: block["input"] ?? [:], toolset: block["toolset_name"]?.string)
    }
  }

  // MARK: - Blocks

  private mutating func applyDelta(_ delta: JSONValue, at index: Int) -> [String] {
    guard var building = blocks[index], !building.stopped else { return [] }
    defer { blocks[index] = building }
    switch delta["type"]?.string {
    case "text_delta":
      let text = delta["text"]?.string ?? ""
      building.text += text
      return speak(text, in: &building)
    case "thinking_delta":
      let text = delta["thinking"]?.string ?? ""
      building.text += text
      return speak(text, in: &building)
    case "signature_delta":
      building.signature = delta["signature"]?.string
    case "input_json_delta":
      building.json += delta["partial_json"]?.string ?? ""
    case "citations_delta":
      if let citation = delta["citation"] { building.citations.append(citation) }
    default:
      break
    }
    return []
  }

  private mutating func stopBlock(at index: Int) -> [String] {
    guard var building = blocks[index], !building.stopped else { return [] }
    building.stopped = true
    var words: [String] = []
    if building.speaks, !building.held.isEmpty, building.text != Self.interruptedSentinel {
      words = say(building.held, startingBlock: !building.said)
    }
    building.held = ""
    blocks[index] = building
    return words
  }

  /// Words to speak now. A block is held back while all of it so far could be the sentinel.
  private mutating func speak(_ text: String, in building: inout Building) -> [String] {
    guard building.speaks, !text.isEmpty else { return [] }
    if Self.interruptedSentinel.hasPrefix(building.text) {
      building.held += text
      return []
    }
    let words = building.held + text
    building.held = ""
    defer { building.said = true }
    return say(words, startingBlock: !building.said)
  }

  /// A block's first words are joined to the ones before with a space, so a note and the next sentence don't run
  /// on.
  private mutating func say(_ text: String, startingBlock: Bool) -> [String] {
    guard !text.isEmpty else { return [] }
    var words = text
    if startingBlock, !lastWordsEndInSpace, let first = words.first, !first.isWhitespace {
      words = " " + words
    }
    spoke = true
    lastWordsEndInSpace = words.last?.isWhitespace ?? false
    return [words]
  }

  private mutating func readUsage(_ value: JSONValue?) {
    guard let value else { return }
    func count(_ key: String) -> Int? { value[key]?.number.map { Int($0) } }
    if let input = count("input_tokens") { usage.input = input }
    if let read = count("cache_read_input_tokens") { usage.cacheRead = read }
    if let write = count("cache_creation_input_tokens") { usage.cacheWrite = write }
    if let output = count("output_tokens") { usage.output = output }
  }

  private static func index(_ data: JSONValue) -> Int? {
    data["index"]?.number.map { Int($0) }
  }
}
