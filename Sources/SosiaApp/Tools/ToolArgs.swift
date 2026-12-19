import AXKit
import Brain
import CoreGraphics
import Safety

/// A tool call's arguments, read with the checks the schemas promise (ToolSchemas). A bad argument is the model's
/// mistake: it gets the error back in words, and nothing is done.
nonisolated struct ToolArgs {
  struct Bad: Error, Equatable {
    let words: String
  }

  private let values: [String: JSONValue]
  private let known: Set<String>

  init(_ arguments: JSONValue, known: Set<String>) throws(Bad) {
    switch arguments {
    case .object(let object): values = object
    case .null: values = [:]
    default: throw Bad(words: "bad_args: the arguments must be an object")
    }
    self.known = known
    if let extra = values.keys.sorted().first(where: { !known.contains($0) }) {
      throw Bad(words: "bad_args: unknown argument \(extra)")
    }
  }

  func has(_ key: String) -> Bool { values[key].map { $0 != .null } ?? false }

  func string(_ key: String) throws(Bad) -> String? {
    guard let value = values[key], value != .null else { return nil }
    guard let string = value.string else { throw Bad(words: "bad_args: \(key) must be a string") }
    return string
  }

  func requiredString(_ key: String) throws(Bad) -> String {
    guard let string = try string(key) else { throw Bad(words: "bad_args: \(key) is required") }
    return string
  }

  func number(_ key: String) throws(Bad) -> Double? {
    guard let value = values[key], value != .null else { return nil }
    guard let number = value.number, number.isFinite else { throw Bad(words: "bad_args: \(key) must be a number") }
    return number
  }

  func int(_ key: String, in range: ClosedRange<Int>, default fallback: Int) throws(Bad) -> Int {
    guard let number = try number(key) else { return fallback }
    // Checked as a `Double` first: `Int(_:)` traps on a number too large for it.
    guard number.rounded() == number, number >= Double(range.lowerBound), number <= Double(range.upperBound) else {
      throw Bad(words: "bad_args: \(key) must be a whole number from \(range.lowerBound) to \(range.upperBound)")
    }
    return Int(number)
  }

  /// The `display` argument: 1 is the main display; 0 (or none) means the one last looked at.
  func display() throws(Bad) -> Int {
    try int("display", in: 1...16, default: 0)
  }

  func bool(_ key: String) throws(Bad) -> Bool? {
    guard let value = values[key], value != .null else { return nil }
    guard let bool = value.bool else { throw Bad(words: "bad_args: \(key) must be true or false") }
    return bool
  }

  func strings(_ key: String) throws(Bad) -> [String]? {
    guard let value = values[key], value != .null else { return nil }
    guard let array = value.array else { throw Bad(words: "bad_args: \(key) must be a list of strings") }
    var out: [String] = []
    for item in array {
      guard let string = item.string else { throw Bad(words: "bad_args: \(key) must be a list of strings") }
      out.append(string)
    }
    return out
  }

  func numbers(_ key: String, count: Int) throws(Bad) -> [Double]? {
    guard let value = values[key], value != .null else { return nil }
    let numbers = value.array?.compactMap { $0.number }.filter(\.isFinite) ?? []
    guard numbers.count == count, value.array?.count == count else {
      throw Bad(words: "bad_args: \(key) must be \(count) numbers")
    }
    return numbers
  }

  /// A list of up to `limit` objects, each to be read with its own `ToolArgs`.
  func objects(_ key: String, limit: Int) throws(Bad) -> [JSONValue]? {
    guard let value = values[key], value != .null else { return nil }
    guard let items = value.array, items.allSatisfy({ if case .object = $0 { true } else { false } }) else {
      throw Bad(words: "bad_args: \(key) must be a list of objects")
    }
    guard items.count <= limit else { throw Bad(words: "bad_args: \(key) takes at most \(limit) at once") }
    return items
  }

  func object(_ key: String) throws(Bad) -> JSONValue? {
    guard let value = values[key], value != .null else { return nil }
    guard case .object = value else { throw Bad(words: "bad_args: \(key) must be an object") }
    return value
  }

  func id(_ key: String = "id") throws(Bad) -> ElementID? {
    guard let text = try string(key) else { return nil }
    guard let id = ElementID(parsing: text) else { throw Bad(words: "bad_args: \(key) must look like e12") }
    return id
  }

  func because() throws(Bad) -> Provenance {
    let text = try requiredString("because")
    guard let provenance = Provenance(rawValue: text) else {
      throw Bad(words: "bad_args: because must be user or screen")
    }
    return provenance
  }

  func choice(_ key: String, from options: Set<String>, default fallback: String? = nil) throws(Bad) -> String? {
    guard let text = try string(key) else { return fallback }
    guard options.contains(text) else {
      throw Bad(words: "bad_args: \(key) must be one of \(options.sorted().joined(separator: ", "))")
    }
    return text
  }

  /// An optional choice from an enum's raw values, such as a box's colour.
  func choice<Value: RawRepresentable & CaseIterable>(_ key: String, of _: Value.Type) throws(Bad) -> Value?
  where Value.RawValue == String {
    try choice(key, from: Set(Value.allCases.map(\.rawValue))).flatMap(Value.init(rawValue:))
  }

  /// A required choice from an enum's raw values, such as a pace or a reply mode.
  func required<Value: RawRepresentable & CaseIterable>(_ key: String, of type: Value.Type) throws(Bad) -> Value
  where Value.RawValue == String {
    guard let value = try choice(key, of: type) else { throw Bad(words: "bad_args: \(key) is required") }
    return value
  }

  /// No screen is this far from the origin, in model space: a coordinate past it is a mistake, and too big for the
  /// geometry that follows.
  static let coordinateLimit: Double = 100_000

  private func onScreen(_ key: String, _ numbers: [Double]) throws(Bad) {
    guard numbers.allSatisfy({ abs($0) <= Self.coordinateLimit }) else {
      throw Bad(words: "bad_args: \(key) is far off every screen")
    }
  }

  /// A point in model space: x and y together, or neither.
  func point() throws(Bad) -> CGPoint? {
    let (x, y) = (try number("x"), try number("y"))
    switch (x, y) {
    case (let x?, let y?):
      try onScreen("x,y", [x, y])
      return CGPoint(x: x, y: y)
    case (nil, nil): return nil
    default: throw Bad(words: "bad_args: give both x and y")
    }
  }

  /// An [x, y] pair, as `from` gives it.
  func pair(_ key: String) throws(Bad) -> CGPoint? {
    guard let n = try numbers(key, count: 2) else { return nil }
    try onScreen(key, n)
    return CGPoint(x: n[0], y: n[1])
  }

  /// A list of [x, y] pairs, between `range` long.
  func pairs(_ key: String, count range: ClosedRange<Int>) throws(Bad) -> [CGPoint]? {
    guard let value = values[key], value != .null else { return nil }
    let bad = Bad(words: "bad_args: \(key) must be \(range.lowerBound) to \(range.upperBound) [x,y] pairs")
    guard let items = value.array, range.contains(items.count) else { throw bad }
    var points: [CGPoint] = []
    for item in items {
      let n = item.array?.compactMap { $0.number }.filter(\.isFinite) ?? []
      guard n.count == 2, item.array?.count == 2 else { throw bad }
      try onScreen(key, n)
      points.append(CGPoint(x: n[0], y: n[1]))
    }
    return points
  }

  func rect(_ key: String) throws(Bad) -> CGRect? {
    guard let n = try numbers(key, count: 4) else { return nil }
    guard n[2] > 0, n[3] > 0 else { throw Bad(words: "bad_args: \(key) needs a width and height above 0") }
    try onScreen(key, n)
    return CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
  }
}

extension ToolSchemas {
  /// Each tool's argument names, from its schema.
  nonisolated static let argumentNames: [String: Set<String>] = Dictionary(
    uniqueKeysWithValues: all.map { spec in
      (spec.name, Set(spec.inputSchema["properties"]?.objectKeys ?? []))
    })
}

extension JSONValue {
  nonisolated fileprivate var objectKeys: [String]? {
    if case .object(let object) = self { return Array(object.keys) }
    return nil
  }
}
