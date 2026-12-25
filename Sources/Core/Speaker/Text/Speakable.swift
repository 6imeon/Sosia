// Ported from Spark: backend/src/Spark.App/Voice/Speakable.cs. Same rules, patterns and words, in the same order.
// Differences, each forced by ICU or Swift (docs/research/speaking-and-audio.md §2):
// - `Weekday`'s lookbehind is bounded (`\p{Ll}{0,40}`), as ICU needs.
// - No regex timeout: chunks are at most 300 characters, and code blocks and tables are replaced before any rule runs.
// - Digits a pattern matched that aren't ASCII are left as written, where Spark's `int.Parse` would throw.
// - HTML entities: numeric ones and the common named ones, not .NET's full table.
// Sosia's own (plan 53): `Shorthand` runs after the addresses, for keys, menus, initials and more units and
// abbreviations, which Spark has no rules for; and ".zshrc" keeps the space before it.
import Foundation

/// A reply's text as a voice should say it, in British English. Only the voice hears this; the screen shows the reply
/// as written.
///
/// The readings: "half past three" for 15:30 and "five to eleven" for 10:55, the clock's way for a 24-hour time
/// (minutes in fives are past or to, others "ten thirty-seven"; 00:00 is midnight and 12:00 midday); a time the writer
/// gave in 12-hour form keeps it ("three thirty P M"); "the twenty-third of October" in day-month order, so 03/04/2026
/// is the third of April; a four-digit number from 1100 to 2099 is a year ("twenty twenty-six"), so a quantity needs
/// its comma ("1,500"); decimals digit by digit; acronyms ("NHS", "OK") left as written, as a voice spells them itself.
public enum Speakable {
  public static let codeBlockOnScreen = "There's a code block on screen."
  public static let tableOnScreen = "There's a table on screen."

  // Spark's gateway put this where an address was; there's nothing to say for it.
  private static let linkRemoved = "[link removed]"

  public static func from(_ text: String) -> String {
    if text.isBlank { return "" }
    var spoken = lines(prepare(text))
    spoken = Shorthand.expand(addresses(spoken))
    spoken = datesAndTimes(spoken)
    spoken = symbols(spoken)
    spoken = amounts(spoken)
    spoken = numbers(spoken)
    return tidy(spoken)
  }

  // Entities decoded, one kind of line ending, no emoji, and the odd spaces as plain ones.
  private static func prepare(_ text: String) -> String {
    let text = replaceLineEndings(htmlDecode(text)).replacing(linkRemoved, with: "")
    var clean = String.UnicodeScalarView()
    for scalar in text.unicodeScalars {
      if isEmoji(scalar.value) { continue }
      if [0xA0, 0x2007, 0x2009, 0x202F].contains(scalar.value) {
        clean.append(" ")
        continue
      }
      clean.append(scalar)
    }
    return String(clean)
  }

  // Pictographs, dingbats and the joiners and selectors that build emoji sequences.
  private static func isEmoji(_ c: UInt32) -> Bool {
    (0x1F000...0x1FAFF).contains(c) || (0x2600...0x27BF).contains(c) || (0x2B00...0x2BFF).contains(c)
      || (0x23E9...0x23FA).contains(c) || [0x231A, 0x231B, 0x200D, 0x20E3, 0xFE0F].contains(c)
      || (0xE0020...0xE007F).contains(c)
  }

  // `string.ReplaceLineEndings("\n")`: CR LF, CR, NEL, LS, FF and PS each become LF.
  private static func replaceLineEndings(_ text: String) -> String {
    let units = [Unit](text)
    var out: [Unit] = []
    out.reserveCapacity(units.count)
    var i = 0
    while i < units.count {
      let c = units[i]
      if c == 0x0D && i + 1 < units.count && units[i + 1] == 0x0A {
        out.append(Chars.newline)
        i += 2
        continue
      }
      out.append([0x0D, 0x85, 0x2028, 0x0C, 0x2029].contains(c) ? Chars.newline : c)
      i += 1
    }
    return out.string
  }

  // Line by line: a code block or table becomes one sentence, the rest loses its Markdown, and a line break ends a
  // sentence unless punctuation already does.
  private static func lines(_ text: String) -> String {
    let lines = [Unit](text).lines()
    var spoken: [Unit] = []
    var i = 0
    while i < lines.count {
      defer { i += 1 }
      if let fence = MarkdownBlocks.fence(lines[i]) {
        // An unclosed fence runs to the end, as Markdown shows it.
        let end = MarkdownBlocks.fenceEnd(lines, i, lines.count, fence)
        i = end < 0 ? lines.count : end
        join(&spoken, codeBlockOnScreen)
        continue
      }
      let last = MarkdownBlocks.tableEnd(lines, i, lines.count)
      if last >= 0 {
        i = last
        join(&spoken, tableOnScreen)
        continue
      }
      let line = inline(lines[i].string)
      if !line.isEmpty { join(&spoken, line) }
    }
    return spoken.string
  }

  private static func join(_ spoken: inout [Unit], _ sentence: String) {
    if !spoken.isEmpty { spoken.append(contentsOf: (endsInPunctuation(spoken) ? " " : ". ").utf16) }
    spoken.append(contentsOf: sentence.utf16)
  }

  // Looking past closing quotes and brackets: "(see below)" still needs its full stop, "Done." doesn't.
  private static func endsInPunctuation(_ text: [Unit]) -> Bool {
    let closers: Set<Unit> = [Chars.of(")"), Chars.of("]"), Chars.of("\""), Chars.of("'"), 0x201D, 0x2019]
    var i = text.count - 1
    while i > 0 && closers.contains(text[i]) { i -= 1 }
    let ends: Set<Unit> = [
      Chars.fullStop, Chars.of("!"), Chars.of("?"), Chars.colon, Chars.of(";"), Chars.comma, Chars.ellipsis,
    ]
    return ends.contains(text[i])
  }

  private static func inline(_ line: String) -> String {
    if rule.isMatch(line) { return "" }
    var line = heading.replace(line, "$1")
    line = quote.replace(line, "")
    line = listMarker.replace(line, "")
    line = delimited.replace(line, "$2")
    line = emphasis.replace(line, "$1$2")
    line = inlineCode.replace(line, "$2")
    line = leftoverMarks.replace(line, "")
    line = tableEdge.replace(line, "")
    line = tableCell.replace(line, ", ")
    line = escape.replace(line, "$1")
    return [Unit](line).trimmed().string
  }

  // MARK: - Addresses: emails spelt out, web addresses by their domain

  private static func addresses(_ text: String) -> String {
    var text = email.replace(text) { m in "\(spelt(m.group(1))) at \(spelt(m.group(2)))" }
    text = url.replace(text, domain)
    return bareDomain.replace(text, domain)
  }

  private static func spelt(_ address: String) -> String {
    address.replacing(".", with: " dot ").replacing("_", with: " underscore ")
      .replacing("-", with: " dash ").replacing("+", with: " plus ")
  }

  // "https://www.bbc.co.uk/news." is "bbc dot co dot uk.": the scheme, www., path and query go; sentence punctuation
  // stays.
  private static func domain(_ m: Match) -> String {
    let address = [Unit](m.value)
    let stops: Set<Unit> = [Chars.fullStop, Chars.comma, Chars.of(";"), Chars.colon, Chars.of("!"), Chars.of("?")]
    var tail = address.count
    while tail > 0 && stops.contains(address[tail - 1]) { tail -= 1 }
    var host = [Unit](scheme.replace(Array(address[..<tail]).string, ""))
    let ends: Set<Unit> = [Chars.of("/"), Chars.of("?"), Chars.of("#"), Chars.colon]
    if let end = host.firstIndex(where: ends.contains) { host = Array(host[..<end]) }
    return host.string.replacing(".", with: " dot ") + address[tail...].string
  }

  // MARK: - Phone numbers, dates and times, before any rule that reads a plain number

  private static func datesAndTimes(_ text: String) -> String {
    var text = phone.replace(text, sayPhone)
    text = isoDate.replace(text) { m in
      guard let year = NumberWords.parseInt(m.group(1)), let month = NumberWords.parseInt(m.group(2)),
        let day = NumberWords.parseInt(m.group(3)), let date = date(day, month, year)
      else { return m.value }
      return date + (m.took(4) ? " at " : "")
    }
    // Ranges and minus signs after the dates whose hyphens they'd take, before the times and amounts they join.
    text = range.replace(text, " to ")
    text = minus.replace(text, "minus ")
    text = dayMonthYear.replace(text) { m in
      guard let day = NumberWords.parseInt(m.group(1)), let month = NumberWords.parseInt(m.group(2)),
        let year = NumberWords.parseInt(m.group(3))
      else { return m.value }
      return date(day, month, year < 100 ? 2000 + year : year) ?? m.value
    }
    text = time24.replace(text, sayHourAndMinute)
    text = timeDotted.replace(text, sayHourAndMinute)
    text = hour.replace(text) { m in
      guard let hour = NumberWords.parseInt(m.group(1)) else { return m.value }
      return clock(hour, 0, m.group(2)) + keptStop(m)
    }
    text = weekday.replace(text) { m in weekdays[m.group(1)] ?? m.value }
    text = dayMonth.replace(text) { m in
      guard let day = NumberWords.parseInt(m.group(1)), (1...31).contains(day) else { return m.value }
      let said = "the \(NumberWords.ordinal(UInt64(day))) of \(month(m.group(2)))"
      if m.took(4), let year = NumberWords.parseInt(m.group(4)) { return "\(said) \(NumberWords.year(year))" }
      return m.took(3) ? said + keptStop(m) : said
    }
    return monthDay.replace(text) { m in
      guard let day = NumberWords.parseInt(m.group(2)), (1...31).contains(day) else { return m.value }
      return "\(month(m.group(1))) the \(NumberWords.ordinal(UInt64(day)))"
    }
  }

  // Digit by digit in the groups as written, a pause between them; an unspaced mobile in its usual 5 and 6.
  private static func sayPhone(_ m: Match) -> String {
    var groups = m.value.replacing("(0)", with: " ").split { $0 == " " || $0 == "-" }.map(String.init)
    if groups.count == 1, groups[0].utf16.count == 11, groups[0].hasPrefix("07") {
      let only = groups[0]
      groups = [String(only.prefix(5)), String(only.dropFirst(5))]
    }
    return groups.map { ($0.hasPrefix("+") ? "plus " : "") + NumberWords.digits($0) }.joined(separator: ", ")
  }

  private static func date(_ day: Int, _ month: Int, _ year: Int) -> String? {
    guard (1...31).contains(day), (1...12).contains(month) else { return nil }
    return "the \(NumberWords.ordinal(UInt64(day))) of \(months[month - 1]) \(NumberWords.year(year))"
  }

  /// A clock time as said in the UK: `meridiem` is "a" or "p" when the writer gave one, else empty.
  /// A time matched as hour, minute and an optional "am" or "pm", in groups 1 to 3.
  private static func sayHourAndMinute(_ m: Match) -> String {
    guard let hour = NumberWords.parseInt(m.group(1)), let minute = NumberWords.parseInt(m.group(2)) else {
      return m.value
    }
    return clock(hour, minute, m.group(3)) + keptStop(m)
  }

  static func clock(_ hour: Int, _ minute: Int, _ meridiem: String) -> String {
    if let first = meridiem.first, (1...12).contains(hour) {
      let said =
        switch minute {
        case 0: cardinal(hour)
        case ..<10: "\(cardinal(hour)) oh \(cardinal(minute))"
        default: "\(cardinal(hour)) \(cardinal(minute))"
        }
      return "\(said) \(first.uppercased()) M"
    }
    if minute == 0 {
      return switch hour {
      case 0: "midnight"
      case 12: "midday"
      default: "\(onTheClock(hour)) o'clock"
      }
    }
    return switch minute {
    case 15: "quarter past \(onTheClock(hour))"
    case 30: "half past \(onTheClock(hour))"
    case 45: "quarter to \(onTheClock(hour + 1))"
    case ..<30 where minute % 5 == 0: "\(cardinal(minute)) past \(onTheClock(hour))"
    case 31... where minute % 5 == 0: "\(cardinal(60 - minute)) to \(onTheClock(hour + 1))"
    case ..<10: "\(onTheClock(hour)) oh \(cardinal(minute))"
    default: "\(onTheClock(hour)) \(cardinal(minute))"
    }
  }

  private static func cardinal(_ n: Int) -> String { NumberWords.cardinal(UInt64(max(0, n))) }

  private static func onTheClock(_ hour: Int) -> String { cardinal(hour % 12 == 0 ? 12 : hour % 12) }

  // A rule took a full stop that may also have ended the sentence ("at 3 p.m."): it's put back at the end of the text
  // or before a capital.
  private static func keptStop(_ m: Match) -> String {
    if !m.value.hasSuffix(".") { return "" }
    var next = m.index + m.length
    while next < m.source.length && m.unit(at: next) == Chars.space { next += 1 }
    return next == m.source.length || Chars.isUpper(m.unit(at: next)) ? "." : ""
  }

  // MARK: - Abbreviations and symbols

  private static func symbols(_ text: String) -> String {
    var text = abbreviation.replace(text) { m in
      guard var words = abbreviations[m.value.lowercased()] else { return m.value }
      if let first = m.value.utf16.first, Chars.isUpper(first) {
        words = words.prefix(1).uppercased() + words.dropFirst()
      }
      // Only "etc." ends sentences; "e.g." and the rest never do.
      return m.value.lowercased() == "etc." ? words + keptStop(m) : words
    }
    text = title.replace(text) { m in titles[m.group(1)] ?? m.value }
    text = numberSign.replace(text, "number ")
    text = about.replace(text, "about ")
    text = andOr.replace(text, "and or")
    text = ampersand.replace(text, " and ")
    text = equalsSign.replace(text, " equals ")
    text = signedPlus.replace(text, "plus ")
    text = plus.replace(text, " plus ")
    text = celsius.replace(text, " degrees Celsius")
    text = fahrenheit.replace(text, " degrees Fahrenheit")
    return degrees.replace(text, " degrees")
  }

  // MARK: - Money, percentages and units, before plain numbers

  private static func amounts(_ text: String) -> String {
    var text = money.replace(text, sayMoney)
    text = pence.replace(text) { m in
      guard let n = NumberWords.parseLong(m.group(1)) else { return m.value }
      return count(n, "penny", "pence")
    }
    text = percent.replace(text) { m in "\(NumberWords.number(m.group(1), m.group(2))) per cent" }
    text = letterAfterNumber.replace(text, "$1 ")
    return unit.replace(text) { m in
      guard let names = units[m.group(2)] else { return m.value }
      let (one, many) = names
      return "\(m.group(1)) \(m.group(1) == "1" ? one : many)"
    }
  }

  // "£1,250.50" is "one thousand two hundred and fifty pounds and fifty pence"; "£5m" is "five million pounds".
  private static func sayMoney(_ m: Match) -> String {
    let (whole, fraction, magnitude) = (m.group(2), m.group(3), m.group(4))
    guard let symbol = m.group(1).first, let names = currencies[symbol] else { return m.value }
    let (one, many, subOne, subMany) = names
    if !magnitude.isEmpty {
      return "\(NumberWords.number(whole, fraction)) \(magnitudes[magnitude.lowercased()] ?? magnitude) \(many)"
    }
    var subunits: UInt64 = 0
    if !fraction.isEmpty {
      let two = String(fraction.prefix(2))
      guard let parsed = NumberWords.parseLong(two.padding(toLength: 2, withPad: "0", startingAt: 0)) else {
        return m.value
      }
      subunits = parsed
    }
    guard let units = NumberWords.parseLong(whole.replacing(",", with: "")) else {
      return "\(NumberWords.cardinal(whole)) \(many)"
    }
    if units == 0 && subunits > 0 { return count(subunits, subOne, subMany) }
    let said = count(units, one, many)
    return subunits > 0 ? "\(said) and \(count(subunits, subOne, subMany))" : said
  }

  private static func count(_ n: UInt64, _ one: String, _ many: String) -> String {
    "\(NumberWords.cardinal(n)) \(n == 1 ? one : many)"
  }

  // MARK: - Plain numbers, last

  private static func numbers(_ text: String) -> String {
    var text = version.replace(text) { m in
      m.value.split(separator: ".", omittingEmptySubsequences: false).map { NumberWords.cardinal(String($0)) }
        .joined(separator: " point ")
    }
    text = decade.replace(text) { m in
      guard let n = NumberWords.parseInt(m.group(1)) else { return m.value }
      let words = n >= 1000 ? NumberWords.year(n) : cardinal(n)
      return words.hasSuffix("y") ? String(words.dropLast()) + "ies" : words + "s"
    }
    text = ordinalNumber.replace(text) { m in
      guard let n = NumberWords.parseLong(m.group(1).replacing(",", with: "")) else { return m.value }
      return NumberWords.ordinal(n)
    }
    text = fraction.replace(text, sayFraction)
    text = year.replace(text) { m in NumberWords.parseInt(m.value).map(NumberWords.year) ?? m.value }
    text = leadingZero.replace(text) { m in NumberWords.digits(m.value) }
    return number.replace(text) { m in
      let words = NumberWords.number(m.group(1), m.group(2))
      // "10k" is "ten k", not "tenk".
      let next = m.index + m.length
      return next < m.source.length && Chars.isLetter(m.unit(at: next)) ? words + " " : words
    }
  }

  // "three quarters", "two thirds"; anything else ("24/7", "50/50") as two numbers.
  private static func sayFraction(_ m: Match) -> String {
    guard let top = NumberWords.parseInt(m.group(1)), let bottom = NumberWords.parseInt(m.group(2)) else {
      return m.value
    }
    if top <= 0 || top >= bottom || bottom > 10 { return "\(m.group(1)) \(m.group(2))" }
    let (one, many) =
      switch bottom {
      case 2: ("half", "halves")
      case 4: ("quarter", "quarters")
      default: (NumberWords.ordinal(UInt64(bottom)), NumberWords.ordinal(UInt64(bottom)) + "s")
      }
    return "\(cardinal(top)) \(top == 1 ? one : many)"
  }

  private static func tidy(_ text: String) -> String {
    var text = spaces.replace(text, " ")
    text = spaceBeforePunctuation.replace(text, "$1")
    text = repeatedCommas.replace(text, ",")
    text = pauseBeforeStop.replace(text, "$1")
    text = repeatedStops.replace(text, "$1")
    return [Unit](text).trimmed().string
  }

  // MARK: - HTML entities

  // `WebUtility.HtmlDecode` for what a reply may hold: numeric entities and the common named ones.
  private static func htmlDecode(_ text: String) -> String {
    if !text.contains("&") { return text }
    return entity.replace(text) { m in
      let name = m.group(1)
      if name.hasPrefix("#x") || name.hasPrefix("#X") {
        return UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) } ?? m.value
      }
      if name.hasPrefix("#") {
        return UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String($0) } ?? m.value
      }
      return namedEntities[name] ?? m.value
    }
  }

  private static let entity = Pattern(#"&(#[0-9]{1,7}|#[xX][0-9A-Fa-f]{1,6}|[A-Za-z][A-Za-z0-9]{1,31});"#)

  private static let namedEntities: [String: String] = [
    "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "ndash": "–", "mdash": "—",
    "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "pound": "£", "euro": "€", "cent": "¢",
    "yen": "¥", "copy": "©", "reg": "®", "trade": "™", "deg": "°", "times": "×", "divide": "÷", "middot": "·",
    "bull": "•", "laquo": "«", "raquo": "»", "sect": "§", "para": "¶", "plusmn": "±", "micro": "µ", "frac12": "½",
    "frac14": "¼", "frac34": "¾", "thinsp": "\u{2009}", "ensp": "\u{2002}", "emsp": "\u{2003}",
  ]

  // MARK: - Words

  private static let months = [
    "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November",
    "December",
  ]

  private static func month(_ written: String) -> String {
    let start = String(written.prefix(3))
    return months.first { $0.hasPrefix(start) } ?? written
  }

  private static let weekdays: [String: String] = [
    "Mon": "Monday", "Tue": "Tuesday", "Tues": "Tuesday", "Wed": "Wednesday", "Thu": "Thursday",
    "Thur": "Thursday", "Thurs": "Thursday", "Fri": "Friday", "Sat": "Saturday", "Sun": "Sunday",
  ]

  private static let abbreviations: [String: String] = [
    "e.g.": "for example", "i.e.": "that is", "etc.": "et cetera", "approx.": "approximately",
    "incl.": "including", "vs.": "versus", "vs": "versus", "w/o": "without", "w/": "with",
  ]

  private static let titles: [String: String] = [
    "Dr": "Doctor", "Mr": "Mister", "Mrs": "Missus", "Ms": "Miz", "Prof": "Professor",
  ]

  private static let currencies: [Character: (String, String, String, String)] = [
    "£": ("pound", "pounds", "penny", "pence"),
    "$": ("dollar", "dollars", "cent", "cents"),
    "€": ("euro", "euros", "cent", "cents"),
  ]

  private static let magnitudes: [String: String] = [
    "k": "thousand", "thousand": "thousand", "m": "million", "mn": "million", "million": "million",
    "bn": "billion", "billion": "billion", "tn": "trillion", "trillion": "trillion",
  ]

  private static let units: [String: (String, String)] = [
    "km": ("kilometre", "kilometres"), "kg": ("kilogram", "kilograms"), "mph": ("mile per hour", "miles per hour"),
    "GB": ("gigabyte", "gigabytes"), "MB": ("megabyte", "megabytes"), "TB": ("terabyte", "terabytes"),
    "min": ("minute", "minutes"), "mins": ("minute", "minutes"), "hr": ("hour", "hours"), "hrs": ("hour", "hours"),
    "sec": ("second", "seconds"), "secs": ("second", "seconds"),
  ]

  // MARK: - Patterns

  private static let monthNames =
    "January|February|March|April|May|June|July|August|September|October|November|December|Sept|Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sep|Oct|Nov|Dec"

  private static let integer = #"\d{1,3}(?:,\d{3})+|\d+"#

  private static let rule = Pattern(#"^\s*([-*_])(?:\s*\1){2,}\s*$"#)
  private static let heading = Pattern(#"^\s{0,3}#{1,6}\s+(.*?)(?:\s+#+)?\s*$"#)
  private static let quote = Pattern(#"^\s*(?:>\s?)+"#)
  // A bullet (with a task box) or a number: "- ", "* [x] ", "2. ", "3) ".
  private static let listMarker = Pattern(#"^\s*(?:[-*+•]|\d{1,3}[.)])\s+(?:\[[ xX]\]\s+)?"#)
  private static let delimited = Pattern(#"(\*\*\*|\*\*|__|~~)(?=\S)(.+?)(?<=\S)\1"#)
  // Single * or _ around words; snake_case and 2*3 are left alone.
  private static let emphasis = Pattern(
    #"(?<![\w*])\*(?=\S)(.+?)(?<=\S)\*(?![\w*])|(?<![\w_])_(?=\S)(.+?)(?<=\S)_(?![\w_])"#)
  private static let inlineCode = Pattern(#"(`+)(.+?)\1"#)
  // Marks left unpaired when a chunk ends mid-emphasis; "2*3" keeps its star.
  private static let leftoverMarks = Pattern(#"(?<!\d)\*+|\*+(?!\d)|`+|~~"#)
  private static let tableEdge = Pattern(#"^\s*\|\s*|\s*\|\s*$"#)
  private static let tableCell = Pattern(#"\s*\|\s*"#)
  private static let escape = Pattern(#"\\([\\`*_{}\[\]()#+\-.!|>~])"#)

  private static let email = Pattern(
    #"(?<![\w.%+-])([A-Za-z0-9][A-Za-z0-9._%+-]{0,63})@([A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+)"#
  )
  private static let url = Pattern(#"\b(?:https?://|www\.)[^\s<>"'()\[\]]+"#, ignoreCase: true)
  // A name ending in a common domain, the domain in lower case: "bbc.co.uk", "gov.uk/guidance", not "Fee model.xlsx"
  // or "Sosia.App".
  private static let bareDomain = Pattern(
    #"(?<![\w@.-])(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+(?:com|org|net|uk|io|ai|gov|edu|eu|dev|app|info|co|ie|fr|de|nl|es|sg|ca|au|nz|biz|tv|me|us)(?![\w-]|\.[A-Za-z0-9])(?:/[^\s<>"'()\[\]]*)?"#
  )
  private static let scheme = Pattern(#"^(?:https?://)?(?:www\.)?"#, ignoreCase: true)

  // UK numbers as written: "07700 900123", "020 7946 0958", "+44 (0)20 7946 0958", "07700900123".
  private static let phone = Pattern(
    #"(?<![\w+£$€.,])(?:\+\d{1,3}[ -]?(?:\(0\)[ -]?)?|0)\d{1,4}(?:[ -]?\d{3,6}){1,2}(?!\w|[.,]\d)"#)
  private static let isoDate = Pattern(#"(?<![\d-])(\d{4})-(\d{2})-(\d{2})(?!\d|-\d)(T(?=\d{2}:\d{2}))?"#)
  // "2-3", "15:30–16:00", "£5 - £10", "10am-12pm".
  private static let range = Pattern(#"(?<=\d|\d\s?[AaPp]\.?[Mm]\.?)(?:\s?[–—]\s?|\s-\s|-)(?=[£$€]?\d)"#)
  private static let minus = Pattern(#"(?<![\w.)\]-])[-−](?=[£$€]?\d)"#)
  private static let dayMonthYear = Pattern(#"(?<![\d/.])(\d{1,2})/(\d{1,2})/(\d{4}|\d{2})(?![\d/])"#)
  // "15:30", "09:15:00", "3:30pm", "9:05 p.m."; seconds aren't said.
  private static let time24 = Pattern(
    #"(?<![\d:.£$€])([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?(?:\s?([AaPp])\.?[Mm]\b\.?)?(?![\d:])"#)
  // "3.30pm": the British dot, only with a.m. or p.m. (otherwise it's a decimal).
  private static let timeDotted = Pattern(#"(?<![\d.:£$€])(1[0-2]|0?[1-9])\.([0-5]\d)\s?([AaPp])\.?[Mm]\b\.?"#)
  private static let hour = Pattern(#"(?<![\d.:,£$€])(1[0-2]|0?[1-9])\s?([AaPp])\.?[Mm]\b\.?"#)
  // "Thu 23 Oct": a short day name only before a date and not after a capitalised word, so "Rising Sun 23 Oct" stays
  // Rising Sun. ICU needs the lookbehind bounded: Spark's `\p{Ll}*` is `\p{Ll}{0,40}` here.
  private static let weekday = Pattern(
    #"(?<!\p{Lu}\p{Ll}{0,40}\s)\b(Mon|Tues|Tue|Wed|Thurs|Thur|Thu|Fri|Sat|Sun)\b\.?(?=,?\s+\d{1,2}(?:st|nd|rd|th)?\s+(?:of\s+)?(?:"#
      + monthNames + #")\b)"#)
  // "23 October", "23rd of Oct.", "23 October 2026".
  private static let dayMonth = Pattern(
    #"(?<![\d.,:£$€/])(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?("# + monthNames
      + #")\b(\.)?(?:,?\s+(\d{4})(?!\d))?"#)
  // "October 23"; not "May 5,000 people" or "May 2026".
  private static let monthDay = Pattern(#"\b("# + monthNames + #")\b\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b(?![\d:]|[.,]\d)"#)

  private static let abbreviation = Pattern(
    #"(?<![\w.])(?:e\.g\.|i\.e\.|etc\.|approx\.|incl\.|vs\.?|w/o|w/)(?!\w)"#, ignoreCase: true)
  // Exact case and before a name only: "MS" and "DR" aren't titles.
  private static let title = Pattern(#"(?<![\w.])(Dr|Mr|Mrs|Ms|Prof)\b\.?(?=\s+\p{Lu})"#)
  private static let numberSign = Pattern(#"\bNo\.\s?(?=\d)|#\s?(?=\d)"#)
  private static let about = Pattern(#"~\s?(?=\d)"#)
  private static let andOr = Pattern(#"\band/or\b"#)
  private static let ampersand = Pattern(#"\s*&\s*"#)
  private static let equalsSign = Pattern(#"\s*=\s*"#)
  // "+5%"; "C++" stays.
  private static let signedPlus = Pattern(#"(?<![\w+])\+\s?(?=\d)"#)
  private static let plus = Pattern(#"(?<=[\w)])\s*\+\s*(?=[\w(])"#)
  private static let celsius = Pattern(#"\s?°\s?C\b"#)
  private static let fahrenheit = Pattern(#"\s?°\s?F\b"#)
  private static let degrees = Pattern(#"\s?°"#)

  private static let money = Pattern(
    #"([£$€])\s?("# + integer + #")(?:\.(\d+))?(?!\d)(?:\s?(k|mn|m|bn|tn|thousand|million|billion|trillion)\b)?"#,
    ignoreCase: true)
  private static let pence = Pattern(#"(?<![\w.,£$€])(\d{1,6})p\b"#)
  private static let percent = Pattern(#"(?<![\w.,])("# + integer + #")(?:\.(\d+))?\s?%"#)
  // "5G", "3D": a capital after a number is a letter, not a unit.
  private static let letterAfterNumber = Pattern(#"(?<![\w.])(\d+)(?=[A-Z]\b)"#)
  private static let unit = Pattern(#"(?<![\w.])(\d+(?:\.\d+)?)\s?(km|kg|mph|GB|MB|TB|mins|min|hrs|hr|secs|sec)\b"#)

  private static let version = Pattern(#"(?<![\w.])\d+(?:\.\d+){2,}(?![\w.]?\d)"#)
  private static let decade = Pattern(#"(?<![\w.,])((?:1[1-9]|20)\d0|[1-9]0)s\b"#)
  private static let ordinalNumber = Pattern(#"(?<![\w.,])("# + integer + #")(?:st|nd|rd|th)\b"#)
  private static let fraction = Pattern(#"(?<![\w./])(\d{1,4})/(\d{1,4})(?![\w/]|\.\d)"#)
  private static let year = Pattern(#"(?<![\w.,])(?:1[1-9]\d\d|20\d\d)(?![\w%]|[.,]\d)"#)
  // "007": a number written with a leading zero is read as its digits.
  private static let leadingZero = Pattern(#"(?<![\w.,])0\d+(?!\w|[.,]\d)"#)
  private static let number = Pattern(#"(?<![\w.,])("# + integer + #")(?:\.(\d+))?(?!\d)"#)

  private static let spaces = Pattern(#"[ \t]{2,}"#)
  // Sosia's own: not before a stop that starts a name (".zshrc", ".ie").
  private static let spaceBeforePunctuation = Pattern(#"\s+([,;:!?]|\.(?!\p{Ll}))"#)
  private static let repeatedCommas = Pattern(#",(?:\s*,)+"#)
  private static let pauseBeforeStop = Pattern(#"[,;:]\s*([.!?])"#)
  private static let repeatedStops = Pattern(#"([.!?])(?:\s*\.)+"#)
}
