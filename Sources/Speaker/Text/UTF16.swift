// Spark's text rules index strings by .NET `char`, a UTF-16 code unit. The ports work on the same units, so every
// index, length and limit (300 characters, 1,500 spoken) means what it meant in Spark.

/// A UTF-16 code unit, as .NET's `char`.
typealias Unit = UInt16

/// .NET's `char` tests, on one code unit. A surrogate half is none of them, as in .NET.
enum Chars {
  static let newline: Unit = 0x0A
  static let tab: Unit = 0x09
  static let space: Unit = 0x20
  static let pipe: Unit = 0x7C
  static let backtick: Unit = 0x60
  static let tilde: Unit = 0x7E
  static let dash: Unit = 0x2D
  static let colon: Unit = 0x3A
  static let fullStop: Unit = 0x2E
  static let comma: Unit = 0x2C
  static let ellipsis: Unit = 0x2026
  static let emDash: Unit = 0x2014
  static let enDash: Unit = 0x2013
  static let pound: Unit = 0xA3
  static let dollar: Unit = 0x24
  static let euro: Unit = 0x20AC

  /// The code unit of an ASCII or BMP character literal.
  static func of(_ character: Unicode.Scalar) -> Unit { Unit(truncatingIfNeeded: character.value) }

  /// `char.IsWhiteSpace`: the Unicode White_Space characters.
  static func isWhiteSpace(_ unit: Unit) -> Bool {
    Unicode.Scalar(unit)?.properties.isWhitespace ?? false
  }

  /// `char.IsLetterOrDigit`: a letter, or a decimal digit.
  static func isLetterOrDigit(_ unit: Unit) -> Bool {
    isLetter(unit) || isDigit(unit)
  }

  /// `char.IsLetter`: Lu, Ll, Lt, Lm or Lo.
  static func isLetter(_ unit: Unit) -> Bool {
    switch Unicode.Scalar(unit)?.properties.generalCategory {
    case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
    default: false
    }
  }

  /// `char.IsUpper`: Lu only.
  static func isUpper(_ unit: Unit) -> Bool {
    Unicode.Scalar(unit)?.properties.generalCategory == .uppercaseLetter
  }

  /// `char.IsDigit`: Nd, in any script.
  static func isDigit(_ unit: Unit) -> Bool {
    Unicode.Scalar(unit)?.properties.generalCategory == .decimalNumber
  }

  /// `char.IsAsciiDigit`: 0 to 9.
  static func isAsciiDigit(_ unit: Unit) -> Bool { unit >= 0x30 && unit <= 0x39 }
}

extension Array where Element == Unit {
  init(_ text: some StringProtocol) { self.init(text.utf16) }

  var string: String { String(decoding: self, as: UTF16.self) }

  /// `string.TrimStart()`.
  func trimmedStart() -> ArraySlice<Unit> { self[...].trimmedStart() }

  /// `string.Trim()`.
  func trimmed() -> ArraySlice<Unit> { self[...].trimmedStart().trimmedEnd() }

  /// `text.Split('\n')`: every piece, empty ones included.
  func lines() -> [[Unit]] {
    split(separator: Chars.newline, omittingEmptySubsequences: false).map { Array($0) }
  }
}

extension ArraySlice where Element == Unit {
  var string: String { String(decoding: self, as: UTF16.self) }

  func trimmedStart() -> ArraySlice<Unit> {
    var start = startIndex
    while start < endIndex && Chars.isWhiteSpace(self[start]) { start += 1 }
    return self[start...]
  }

  func trimmedEnd() -> ArraySlice<Unit> {
    var end = endIndex
    while end > startIndex && Chars.isWhiteSpace(self[end - 1]) { end -= 1 }
    return self[..<end]
  }
}

extension String {
  /// `string.IsNullOrWhiteSpace`.
  var isBlank: Bool { utf16.allSatisfy(Chars.isWhiteSpace) }
}
