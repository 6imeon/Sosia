import Foundation

// The conversation on Path B (docs/research/claude-api-brain.md §5). Sosia owns it, and it lasts one wake: it isn't
// trimmed, so the brain starts over at every sleep, and a conversation kept across sleep reaches the new one through
// the recap (plan 36).
// Append-only: on Opus 5.5 thinking blocks are bound to what came before them, so no message is ever edited or
// removed, and every block goes back exactly as it came.

struct History: Sendable {
  /// The messages, ready for the request body.
  private(set) var messages: [JSONValue] = []

  /// Appends user content. If the last message is already the user's (after a refusal, or an interruption that
  /// kept no reply), the content joins it: no thinking block comes after it, so extending it is safe.
  mutating func appendUser(_ content: [JSONValue]) {
    guard !content.isEmpty else { return }
    if let last = messages.last, last["role"]?.string == "user", let blocks = last["content"]?.array {
      messages[messages.count - 1] = ["role": "user", "content": .array(blocks + content)]
    } else {
      messages.append(["role": "user", "content": .array(content)])
    }
  }

  /// Appends a finished response, as `echoed` keeps it.
  mutating func appendAssistant(_ content: [JSONValue]) {
    messages.append(["role": "assistant", "content": .array(Self.echoed(content))])
  }

  /// The blocks of a response as they go back to the API. After a fallback mid-response, only `text` blocks (and
  /// the `fallback` block itself, in place) are kept from before the last `fallback` block: the thinking and tool
  /// calls there belonged to the declined attempt (research §7).
  static func echoed(_ content: [JSONValue]) -> [JSONValue] {
    guard let boundary = content.lastIndex(where: { $0["type"]?.string == "fallback" }) else { return content }
    // A filter, not compactMap: `JSONValue` takes a nil literal, so a nil there would become JSON null.
    return content.enumerated().filter { offset, block in
      let type = block["type"]?.string
      return offset >= boundary || type == "text" || type == "fallback"
    }.map(\.element)
  }

  // MARK: - Content

  /// A user turn: owed tool results first, then the note, the images, and what the user said.
  static func userTurn(_ input: TurnInput, owed: [JSONValue]) -> [JSONValue] {
    var content = owed
    if let note = input.note, !note.isEmpty { content.append(text("[\(note)]")) }
    content += input.images.map { image(data: $0.data, mimeType: $0.mimeType) }
    content.append(text(input.text))
    return content
  }

  static func text(_ text: String) -> JSONValue {
    ["type": "text", "text": .string(text)]
  }

  static func image(data: Data, mimeType: String) -> JSONValue {
    [
      "type": "image",
      "source": ["type": "base64", "media_type": .string(mimeType), "data": .string(data.base64EncodedString())],
    ]
  }

  /// A tool's result. A computer toolset result echoes `toolset_name`; without it the API rejects the result.
  static func toolResult(id: String, toolset: String?, content: [ToolContent], isError: Bool) -> JSONValue {
    var result: [String: JSONValue] = [
      "type": "tool_result", "tool_use_id": .string(id), "content": .array(content.map(contentBlock)),
    ]
    if isError { result["is_error"] = true }
    if let toolset { result["toolset_name"] = .string(toolset) }
    return .object(result)
  }

  /// The result for a computer action after one that failed in the same batch, in exactly the documented words
  /// (research §4.2).
  static func notExecuted(id: String, toolset: String?) -> JSONValue {
    var result: [String: JSONValue] = [
      "type": "tool_result", "tool_use_id": .string(id), "is_error": true,
      "content": "Not executed: an earlier computer action in this turn failed.",
    ]
    if let toolset { result["toolset_name"] = .string(toolset) }
    return .object(result)
  }

  static func contentBlock(_ item: ToolContent) -> JSONValue {
    switch item {
    case .text(let words): text(words)
    case .image(let data, let mimeType): image(data: data, mimeType: mimeType)
    }
  }
}
