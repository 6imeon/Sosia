import Foundation

// Server-sent events, as the Messages API streams them (docs/research/claude-api-brain.md §3). Lines come in
// already split, blank ones kept (`URLSessionMessagesTransport.lines`); this turns them into events.

/// One event: its `event:` name, if any, and its `data:` lines joined with line ends.
struct ServerSentEvent: Sendable, Equatable {
  var name: String?
  var data: String
}

/// Builds events from lines, following the WHATWG rules the API uses: a blank line ends an event, `:` starts a
/// comment, a single space after the colon is dropped, and several `data:` lines join with `\n`.
struct ServerSentEventParser: Sendable {
  private var name: String?
  private var data: [String] = []

  /// The event this line completes, if it is the blank line after one.
  mutating func add(_ line: String) -> ServerSentEvent? {
    if line.isEmpty { return dispatch() }
    if line.hasPrefix(":") { return nil }
    let field: Substring
    var value: Substring
    if let colon = line.firstIndex(of: ":") {
      field = line[..<colon]
      value = line[line.index(after: colon)...]
      if value.hasPrefix(" ") { value = value.dropFirst() }
    } else {
      field = line[...]
      value = ""
    }
    switch field {
    case "event": name = String(value)
    case "data": data.append(String(value))
    default: break
    }
    return nil
  }

  /// The last event, when the stream ended without the blank line after it.
  mutating func finish() -> ServerSentEvent? { dispatch() }

  private mutating func dispatch() -> ServerSentEvent? {
    defer {
      name = nil
      data = []
    }
    guard !data.isEmpty else { return nil }
    return ServerSentEvent(name: name, data: data.joined(separator: "\n"))
  }
}
