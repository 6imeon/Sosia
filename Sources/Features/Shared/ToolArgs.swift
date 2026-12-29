import AXKit
import Brain
import CoreGraphics
import Overlay
import Safety

/// A tool call's arguments, read with the checks the schemas promise (ToolSchemas). A bad argument is the model's
/// mistake: it gets the error back in words, and nothing is done.
nonisolated struct ToolArgs {
  struct Bad: Error, Equatable {
    let words: String
    /// What the log keeps instead, when the words say what an argument held.
    var logged: String?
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
      throw Bad(words: "bad_args: unknown argument \(extra)", logged: "bad_args: unknown argument")
    }
  }

  /// The attributes of a note the model wrote in its reply (plan 54), as the note tool's arguments: `at` is its `id`.
  /// Attributes it doesn't know are left out.
  init(replyNote attributes: [String: String]) {
    var values: [String: JSONValue] = [:]
    for (key, text) in attributes {
      switch key {
      case "at", "id": values["id"] = .string(text)
      case "name", "size": values[key] = .string(text)
      case "display": values[key] = Double(text).map(JSONValue.number) ?? .string(text)
      case "sticky":
        values[key] = ["true": true, "false": false][text.lowercased()].map(JSONValue.bool) ?? .string(text)
      default: break
      }
    }
    self.values = values
    known = Set(values.keys)
  }

  /// What the model should hear about a tag's attributes that weren't followed.
  static func trouble(inReplyNote attributes: [String: String]) -> [String] {
    let known: Set<String> = ["at", "id", "name", "size", "display", "sticky"]
    var trouble: [String] = []
    let unknown = attributes.keys.filter { !known.contains($0) }.sorted()
    if !unknown.isEmpty {
      trouble.append(
        "the tag doesn't take \(unknown.joined(separator: ", ")): use change_marks on it, or the note tool")
    }
    if let size = attributes["size"], Writing.Size(rawValue: size.lowercased()) == nil {
      trouble.append("the tag's size is small, medium or large: for another, use change_marks on it")
    }
    if let sticky = attributes["sticky"], !["true", "false"].contains(sticky.lowercased()) {
      trouble.append("sticky must be true or false")
    }
    return trouble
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

  /// Whole numbers from 1. Nil when absent.
  func ids(_ key: String, limit: Int = 100) throws(Bad) -> [Int]? {
    guard let value = values[key], value != .null else { return nil }
    guard case .array(let items) = value, items.count <= limit else {
      throw Bad(words: "bad_args: \(key) is a list of numbers from 1")
    }
    var ids: [Int] = []
    for item in items {
      guard let number = item.number, let id = Int(exactly: number), id > 0 else {
        throw Bad(words: "bad_args: \(key) is a list of numbers from 1")
      }
      if !ids.contains(id) { ids.append(id) }
    }
    return ids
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

  /// The sentence that goes with a drawing (plan 99).
  func say() throws(Bad) -> String? {
    guard let words = try string("say")?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else {
      return nil
    }
    guard words.count <= Self.sayLimit else {
      throw Bad(words: "bad_args: say is one short sentence, at most \(Self.sayLimit) characters")
    }
    return words
  }

  /// About fifteen seconds of speech.
  static let sayLimit = 240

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

  /// A colour: a name Sosia knows, or any hex (plan 27). `auto` is the screen's choice, for a note: it gives nil
  /// with `auto` true.
  func colour(_ key: String, allowAuto: Bool = false) throws(Bad) -> (ink: Ink?, auto: Bool) {
    guard let text = try string(key) else { return (nil, false) }
    if allowAuto, text.trimmingCharacters(in: .whitespaces).lowercased() == "auto" { return (nil, true) }
    guard let ink = Ink(rawValue: text) else {
      let names = Ink.allCases.map(\.rawValue).joined(separator: ", ")
      throw Bad(
        words: "bad_args: \(key) is a name (\(names)\(allowAuto ? ", auto" : "")) or a hex such as #87CEEB")
    }
    return (ink, false)
  }

  /// `size`: small, medium or large, or a number of points, 6 or more (plan 27).
  func textSize() throws(Bad) -> (word: Writing.Size?, points: CGFloat?) {
    guard has("size") else { return (nil, nil) }
    if let text = try? string("size")?.trimmingCharacters(in: .whitespaces).lowercased() {
      if let word = Writing.Size(rawValue: text) { return (word, nil) }
      let number = text.hasSuffix("pt") ? text.dropLast(2).trimmingCharacters(in: .whitespaces) : text
      if let points = Double(number) { return (nil, try Self.points(points)) }
      throw Bad(words: "bad_args: size is small, medium, large or a number of points")
    }
    guard let points = try number("size") else { return (nil, nil) }
    return (nil, try Self.points(points))
  }

  /// A size in points: at least 6, to be read at all. Past 10,000 is taken as 10,000, as nothing bigger can be
  /// drawn; the note then steps down to fit its screen and says so.
  private static func points(_ value: Double) throws(Bad) -> CGFloat {
    guard value.isFinite else { throw Bad(words: "bad_args: size is a number of points") }
    guard value >= Double(FontChoice.smallest) else {
      throw Bad(words: "bad_args: size must be at least \(Int(FontChoice.smallest)) points to be read at all")
    }
    return min(CGFloat(value), FontChoice.largest)
  }

  /// `font`, `bold`, `italic` and a size in points (plan 27). A font that isn't installed fails, naming installed
  /// ones like it. "default" is the mark's own font: in a change it puts that back; on a new mark it is no choice.
  func textStyle(points: CGFloat?, change: Bool = false) throws(Bad) -> MarkTextStyle {
    var font: String?
    if let name = try string("font")?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
      if FontChoice.ownFontWords.contains(name.lowercased()) {
        return MarkTextStyle(
          font: change ? FontChoice.ownFont : nil, bold: try bool("bold"), italic: try bool("italic"), points: points)
      }
      guard let found = FontChoice.installed(name) else {
        let alike = FontChoice.alike(name)
        throw Bad(
          words: "not_installed: no font called \(name)"
            + (alike.isEmpty ? "" : "; installed ones like it: " + alike.joined(separator: ", ")),
          logged: "not_installed: font")
      }
      font = found
    }
    return MarkTextStyle(font: font, bold: try bool("bold"), italic: try bool("italic"), points: points)
  }

  /// What a style can't do in its font, for the result: "no italic in Impact".
  static func missingTraits(_ style: MarkTextStyle) -> String? {
    guard let font = style.font, font != FontChoice.ownFont else { return nil }
    var missing: [String] = []
    if style.bold == true, !FontChoice.has(.bold, in: font) { missing.append("no bold in \(font)") }
    if style.italic == true, !FontChoice.has(.italic, in: font) { missing.append("no italic in \(font)") }
    return missing.isEmpty ? nil : missing.joined(separator: "; ")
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
