import Foundation

/// An agent's own number for a conversation. Most are UUIDs, which one agent writes in capitals and another doesn't;
/// OpenCode's and Hermes's are words of their own (plan 94).
public struct ConversationNumber: Sendable, Hashable, Codable {
  public let text: String

  /// Nil for what can't be one. It goes to a program as a word of its command, so it never begins like an option.
  public init?(_ text: String) {
    guard text.count <= 100, text.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_-]*/) != nil else { return nil }
    self.text = UUID(uuidString: text)?.uuidString.lowercased() ?? text
  }

  public init(_ uuid: UUID = UUID()) { text = uuid.uuidString.lowercased() }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    guard let number = ConversationNumber(try container.decode(String.self)) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a conversation's number")
    }
    self = number
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(text)
  }

  public var uuid: UUID? { UUID(uuidString: text) }

  /// Whether `text` is this number.
  public func isWritten(_ text: String) -> Bool { ConversationNumber(text) == self }
}
