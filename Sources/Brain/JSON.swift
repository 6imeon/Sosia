// `LineSplitter` below is ported from Lathe: shell/Sources/LatheCore/Relay.swift, unchanged. `JSONValue` is new.
import Foundation

/// Any JSON value. The stream-json protocol is loosely typed, so the brain reads it through this rather than
/// through a `Codable` struct per message.
public enum JSONValue: Sendable, Equatable, Codable, ExpressibleByStringLiteral, ExpressibleByBooleanLiteral,
  ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
  ExpressibleByNilLiteral
{
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([JSONValue])
  case object([String: JSONValue])

  public init(stringLiteral value: String) { self = .string(value) }
  public init(booleanLiteral value: Bool) { self = .bool(value) }
  public init(integerLiteral value: Int) { self = .number(Double(value)) }
  public init(floatLiteral value: Double) { self = .number(value) }
  public init(nilLiteral: ()) { self = .null }
  public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
  public init(dictionaryLiteral elements: (String, JSONValue)...) {
    self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let value = try? container.decode(Bool.self) {
      self = .bool(value)
    } else if let value = try? container.decode(Double.self) {
      self = .number(value)
    } else if let value = try? container.decode(String.self) {
      self = .string(value)
    } else if let value = try? container.decode([JSONValue].self) {
      self = .array(value)
    } else {
      self = .object(try container.decode([String: JSONValue].self))
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .null: try container.encodeNil()
    case .bool(let value): try container.encode(value)
    case .number(let value): try container.encode(value)
    case .string(let value): try container.encode(value)
    case .array(let value): try container.encode(value)
    case .object(let value): try container.encode(value)
    }
  }

  public subscript(key: String) -> JSONValue? {
    if case .object(let object) = self { return object[key] }
    return nil
  }

  public var string: String? {
    if case .string(let value) = self { return value }
    return nil
  }

  public var bool: Bool? {
    if case .bool(let value) = self { return value }
    return nil
  }

  public var number: Double? {
    if case .number(let value) = self { return value }
    return nil
  }

  /// Nil for a number that isn't whole, or is too large to hold.
  public var whole: Int? { number.flatMap { Int(exactly: $0) } }

  public var array: [JSONValue]? {
    if case .array(let value) = self { return value }
    return nil
  }

  public var object: [String: JSONValue]? {
    if case .object(let value) = self { return value }
    return nil
  }

  /// Parses one line of JSON. Nil for anything that isn't JSON.
  public static func parse(_ text: String) -> JSONValue? {
    try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
  }

  /// Compact JSON on one line, as stream-json frames need.
  public var line: String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
    // Encoding a JSONValue can't fail: every case is a plain JSON type. A non-finite number is the one
    // exception, and becomes null.
    guard let data = try? encoder.encode(self) else { return "null" }
    return String(decoding: data, as: UTF8.self)
  }
}

/// Splits a byte stream into lines. Ported from Lathe's `LineSplitter` (`shell/Sources/LatheCore/Relay.swift`).
public struct LineSplitter: Sendable {
  private var pending = Data()

  public init() {}

  /// The lines completed by these bytes, without their line ends.
  public mutating func add(_ data: Data) -> [String] {
    pending.append(data)
    var lines: [String] = []
    while let end = pending.firstIndex(of: 0x0A) {
      var line = pending[pending.startIndex..<end]
      if line.last == 0x0D { line = line.dropLast() }
      lines.append(String(decoding: line, as: UTF8.self))
      pending = Data(pending[pending.index(after: end)...])
    }
    return lines
  }

  /// What is left when the stream ends without a final line end.
  public mutating func finish() -> String? {
    defer { pending = Data() }
    return pending.isEmpty ? nil : String(decoding: pending, as: UTF8.self)
  }
}
