// Ported from Spark: backend/src/Spark.App/Voice/NumberWords.cs. Same words and rules.

/// Numbers as a British voice says them: "one thousand two hundred and fifty", with no commas between the groups (a
/// voice reads a comma as a pause, speechy's num2words pitfall), and "and" before the last part under a hundred.
///
/// Spark refused a negative number with an exception; here the type does: `cardinal` takes a `UInt64`.
enum NumberWords {
  private static let small = [
    "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
    "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
  ]

  private static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

  private static let scales = ["", "thousand", "million", "billion", "trillion", "quadrillion", "quintillion"]

  /// "two thousand and five", "one million three hundred thousand".
  static func cardinal(_ n: UInt64) -> String {
    if n == 0 { return "zero" }
    var parts: [String] = []
    var scale = 0
    var rest = n
    while rest > 0 {
      let group = Int(rest % 1000)
      if group != 0 {
        parts.append(scale == 0 ? hundreds(group) : "\(hundreds(group)) \(scales[scale])")
      }
      rest /= 1000
      scale += 1
    }
    parts.reverse()
    // The British "and": "two thousand and five", "one million and twenty".
    if n >= 1000, (1..<100).contains(n % 1000), let last = parts.indices.last {
      parts[last] = "and " + parts[last]
    }
    return parts.joined(separator: " ")
  }

  /// Digits as written ("1,250" or "1250") in words; past a long's range, digit by digit.
  static func cardinal(_ whole: String) -> String {
    let plain = whole.replacing(",", with: "")
    if let n = parseLong(plain) { return cardinal(n) }
    return digits(plain)
  }

  /// "three point one four": the decimals are read digit by digit, as people read them.
  static func number(_ whole: String, _ fraction: String?) -> String {
    guard let fraction, !fraction.isEmpty else { return cardinal(whole) }
    return "\(cardinal(whole)) point \(digits(fraction))"
  }

  /// "first", "twenty-second", "one hundred and third".
  static func ordinal(_ n: UInt64) -> String {
    let words = [Character](cardinal(n))
    let last = (words.lastIndex { $0 == " " || $0 == "-" } ?? -1) + 1
    let word = String(words[last...])
    let ordinal =
      switch word {
      case "one": "first"
      case "two": "second"
      case "three": "third"
      case "five": "fifth"
      case "eight": "eighth"
      case "nine": "ninth"
      case "twelve": "twelfth"
      case _ where word.hasSuffix("y"): String(word.dropLast()) + "ieth"
      default: word + "th"
      }
    return String(words[..<last]) + ordinal
  }

  /// "twenty twenty-six", "two thousand and five", "nineteen oh five", "nineteen hundred". A year is never negative.
  static func year(_ year: Int) -> String {
    let year = UInt64(max(0, year))
    if (2000..<2010).contains(year) { return cardinal(year) }
    let (century, rest) = (year / 100, Int(year % 100))
    return switch rest {
    case 0: "\(cardinal(century)) hundred"
    case ..<10: "\(cardinal(century)) oh \(small[rest])"
    default: "\(cardinal(century)) \(cardinal(UInt64(rest)))"
    }
  }

  /// "zero seven seven": each digit on its own; anything else in `text` is skipped.
  static func digits(_ text: String) -> String {
    text.utf16.filter(Chars.isAsciiDigit).map { small[Int($0 - 0x30)] }.joined(separator: " ")
  }

  /// `long.TryParse(text, NumberStyles.None, …)`: ASCII digits only, no sign or spaces, within a long's range.
  static func parseLong(_ text: String) -> UInt64? {
    guard !text.isEmpty, text.utf16.allSatisfy(Chars.isAsciiDigit), let n = Int64(text) else { return nil }
    return UInt64(n)
  }

  /// `int.Parse` on digits a pattern matched: nil if they aren't ASCII or don't fit.
  static func parseInt(_ text: String) -> Int? {
    guard !text.isEmpty, text.utf16.allSatisfy(Chars.isAsciiDigit) else { return nil }
    return Int32(text).map(Int.init)
  }

  private static func hundreds(_ n: Int) -> String {
    let (hundreds, rest) = (n / 100, n % 100)
    if hundreds == 0 { return belowHundred(rest) }
    return rest == 0 ? "\(small[hundreds]) hundred" : "\(small[hundreds]) hundred and \(belowHundred(rest))"
  }

  private static func belowHundred(_ n: Int) -> String {
    n < 20 ? small[n] : n % 10 == 0 ? tens[n / 10] : "\(tens[n / 10])-\(small[n % 10])"
  }
}
